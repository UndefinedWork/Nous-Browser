import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Persisted snapshot of a video download task (never stores cookies, auth headers, or proxy details).
nonisolated struct VideoDownloadRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let urlString: String
    let platform: VideoPlatform
    var title: String
    var uploader: String?
    var thumbnailURLString: String?
    var format: VideoOutputFormat
    var quality: VideoQualityOption
    var isVertical: Bool
    var isLive: Bool
    var includeSubtitles: Bool
    var subtitleLanguage: String?
    var clipRange: VideoClipRange?
    var preciseCut: Bool
    var outputDirectoryPath: String
    var phase: VideoTaskPhase
    var statusText: String?
    var progressFraction: Double?
    var downloadedBytes: Int64?
    var totalBytes: Int64?
    var speedBytesPerSecond: Double?
    var etaSeconds: Double?
    var savedFilePath: String?
    var error: VideoDownloadError?
    let createdAt: Date
    var finishedAt: Date?

    var savedFileURL: URL? {
        guard let savedFilePath, !savedFilePath.isEmpty else { return nil }
        return URL(fileURLWithPath: savedFilePath)
    }

    var savedFileExists: Bool {
        guard let savedFilePath, !savedFilePath.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: savedFilePath)
    }

    var thumbnailURL: URL? {
        thumbnailURLString.flatMap(URL.init(string:))
    }

    var sourceURL: URL? {
        URL(string: urlString)
    }
}

nonisolated enum VideoProbeState: Equatable, Sendable {
    case idle
    case probing(String)
    case loaded(VideoProbeInfo)
    case failed(VideoDownloadError, URL?)
}

@MainActor
@Observable
final class VideoDownloadManager {
    static let shared = VideoDownloadManager()

    private static let outputDirDefaultsKey = "nous.videoDownloader.outputDirectory"
    private static let maxConcurrentDownloads = 2
    private static let maxHistoryItems = 100

    // MARK: - Toolchain State
    var toolchain: VideoToolchainStatus = .empty
    var isCheckingToolchain = false
    var isInstallingToolchain = false
    var toolchainInstallProgress: Double = 0
    var toolchainStatusText = ""
    var toolchainError: String?

    // MARK: - Composer & Probe State
    var inputURL = ""
    var suggestedTabURL: URL?
    var probeState: VideoProbeState = .idle
    var selectedPlaylistEntryIDs: Set<String> = []

    // MARK: - Download Preferences
    var selectedFormat: VideoOutputFormat = .mp4
    var selectedQuality: VideoQualityOption = .best
    var cookieSource: VideoCookieSource = .none
    var includeSubtitles = false
    var selectedSubtitleLanguage: String = "auto"
    var clipEnabled = false
    var clipStartText = ""
    var clipEndText = ""
    var preciseCut = false
    var clipValidationError: String?
    var outputDirectory: URL

    // MARK: - Queue & History
    var tasks: [VideoDownloadRecord] = []

    // MARK: - App Hooks
    @ObservationIgnored var openInRegularWindow: (() -> Void)?
    @ObservationIgnored var openURLInNewTab: ((URL) -> Void)?

    @ObservationIgnored private let engine: VideoDownloadEngine
    @ObservationIgnored private let historyFileURL: URL
    @ObservationIgnored private var runningSwiftTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var taskCookieOverrides: [UUID: VideoCookieSource] = [:]
    @ObservationIgnored private var taskInfoJSONPaths: [UUID: URL] = [:]
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var installTask: Task<Void, Never>?
    @ObservationIgnored private var hasRefreshedToolchain = false

    init(
        engine: VideoDownloadEngine = VideoDownloadEngine(),
        historyFileURL: URL? = nil,
        defaultOutputDirectory: URL? = nil
    ) {
        self.engine = engine
        self.historyFileURL = historyFileURL
            ?? BrowserRuntimePaths.current.directory.appendingPathComponent("video-downloads.json")

        if let defaultOutputDirectory {
            self.outputDirectory = defaultOutputDirectory
        } else if let saved = UserDefaults.standard.string(forKey: Self.outputDirDefaultsKey),
                  !saved.isEmpty,
                  FileManager.default.fileExists(atPath: saved) {
            self.outputDirectory = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            self.outputDirectory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        }

        self.toolchain = VideoDownloadToolchain.discoverQuickPresence()
        self.tasks = Self.loadHistory(from: self.historyFileURL)
    }

    // MARK: - Derived State

    var activeDownloadCount: Int {
        tasks.filter { $0.phase.isActive }.count
    }

    var hasFinishedTasks: Bool {
        tasks.contains { !$0.phase.isActive }
    }

    var currentProbedInfo: VideoProbeInfo? {
        if case .loaded(let info) = probeState { return info }
        return nil
    }

    // MARK: - Entry Handoff & Toolchain

    /// Called when opening Video Downloader from the sidebar `+` menu or File menu.
    func prepareFromActiveTab(_ tab: BrowserTab?) {
        if let tab, tab.hasWebContent, let url = tab.url,
           let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            suggestedTabURL = url
            if inputURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               VideoDownloadURL.looksLikeMediaURL(url) {
                inputURL = url.absoluteString
            }
        }
        if !hasRefreshedToolchain {
            refreshToolchain()
        }
    }

    func refreshToolchain() {
        guard !isCheckingToolchain else { return }
        hasRefreshedToolchain = true
        isCheckingToolchain = true
        Task {
            let discovered = await VideoDownloadToolchain.discover()
            toolchain = discovered
            isCheckingToolchain = false
        }
    }

    func installOrUpdateEngine() {
        guard !isInstallingToolchain else { return }
        isInstallingToolchain = true
        toolchainInstallProgress = 0.02
        toolchainStatusText = L10n.string("Preparing download engine installation…")
        toolchainError = nil

        installTask = Task { [weak self] in
            guard let self else { return }
            do {
                let updated = try await VideoDownloadToolchain.installOrUpdateEngine { [weak self] fraction, status in
                    Task { @MainActor [weak self] in
                        self?.toolchainInstallProgress = fraction
                        self?.toolchainStatusText = status
                    }
                }
                self.toolchain = updated
                self.isInstallingToolchain = false
                self.toolchainStatusText = ""
            } catch {
                self.isInstallingToolchain = false
                self.toolchainError = error.localizedDescription
                self.toolchainStatusText = ""
            }
        }
    }

    func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        inputURL = text
        analyzeInput()
    }

    func useSuggestedTabURL() {
        guard let url = suggestedTabURL else { return }
        inputURL = url.absoluteString
        analyzeInput()
    }

    func clearComposer() {
        probeTask?.cancel()
        probeTask = nil
        inputURL = ""
        probeState = .idle
        selectedPlaylistEntryIDs = []
        clipValidationError = nil
    }

    // MARK: - Phase 1: Analyze / Probe

    func analyzeInput(overrideCookies: VideoCookieSource? = nil) {
        let raw = inputURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let canonical = VideoDownloadURL.canonicalize(raw) else {
            probeState = .failed(
                VideoDownloadError(
                    code: .unsupported,
                    title: L10n.string("Invalid Link"),
                    message: L10n.string("Paste a valid http:// or https:// video link (for example from X, YouTube, or Bilibili)."),
                    rawDetail: nil
                ),
                nil
            )
            return
        }

        if let overrideCookies {
            cookieSource = overrideCookies
        }

        // Normalize input field to the cleaned URL if share text was pasted.
        inputURL = canonical.url.absoluteString
        probeTask?.cancel()
        probeState = .probing(canonical.url.absoluteString)
        selectedPlaylistEntryIDs = []

        // YouTube policy: default to no cookies on first probe unless user explicitly picked a cookie source.
        let effectiveCookies = overrideCookies ?? cookieSource

        probeTask = Task {
            // Ensure toolchain is discovered before probing.
            if !hasRefreshedToolchain || toolchain == .empty {
                let discovered = await VideoDownloadToolchain.discover()
                toolchain = discovered
                hasRefreshedToolchain = true
            }

            do {
                let info = try await engine.probe(
                    canonical: canonical,
                    toolchain: toolchain,
                    cookieSource: effectiveCookies
                )
                guard !Task.isCancelled else { return }
                probeState = .loaded(info)
                if info.isPlaylist {
                    selectedPlaylistEntryIDs = Set(info.playlistEntries.map(\.id))
                }
                if let firstSub = info.availableSubtitles.first, selectedSubtitleLanguage == "auto" {
                    selectedSubtitleLanguage = firstSub
                }
                // Reset selected quality to `.best` if previously chosen tier doesn't exist.
                if selectedQuality != .best,
                   !info.availableQualities.isEmpty,
                   !info.availableQualities.contains(where: { $0.quality == selectedQuality }) {
                    selectedQuality = .best
                }
            } catch let error as VideoDownloadError {
                guard !Task.isCancelled else { return }
                probeState = .failed(error, canonical.url)
            } catch {
                guard !Task.isCancelled else { return }
                probeState = .failed(
                    VideoDownloadError(
                        code: .unknown,
                        title: L10n.string("Analysis Failed"),
                        message: error.localizedDescription,
                        rawDetail: nil
                    ),
                    canonical.url
                )
            }
        }
    }

    // MARK: - Phase 2: Enqueue & Execute Downloads

    func startProbedDownload() {
        guard case .loaded(let info) = probeState else { return }

        let clipRange: VideoClipRange?
        if clipEnabled && !info.isLive && !info.isPlaylist {
            switch VideoClipRange.parse(startRaw: clipStartText, endRaw: clipEndText) {
            case .success(let range):
                clipValidationError = nil
                clipRange = range
            case .failure(let err):
                clipValidationError = err.localizedMessage
                return
            }
        } else {
            clipValidationError = nil
            clipRange = nil
        }

        let subLang: String? = includeSubtitles
            ? (selectedSubtitleLanguage == "auto" ? nil : selectedSubtitleLanguage)
            : nil

        if info.isPlaylist {
            let chosen = info.playlistEntries.filter { selectedPlaylistEntryIDs.contains($0.id) }
            guard !chosen.isEmpty else { return }
            for entry in chosen {
                let entryCanonical = VideoDownloadURL.canonicalize(entry.url.absoluteString) ?? info.canonical
                enqueueTask(
                    canonical: entryCanonical,
                    title: entry.title,
                    uploader: info.uploader,
                    thumbnailURL: entry.thumbnailURL ?? info.thumbnailURL,
                    isVertical: info.isVertical,
                    isLive: false,
                    clipRange: nil,
                    subtitleLanguage: subLang,
                    cookieOverride: cookieSource,
                    infoJSONPath: nil
                )
            }
        } else {
            enqueueTask(
                canonical: info.canonical,
                title: info.title,
                uploader: info.uploader,
                thumbnailURL: info.thumbnailURL,
                isVertical: info.isVertical,
                isLive: info.isLive,
                clipRange: clipRange,
                subtitleLanguage: subLang,
                cookieOverride: cookieSource,
                infoJSONPath: info.sanitizedInfoJSONPath
            )
        }
        pumpQueue()
    }

    private func enqueueTask(
        canonical: CanonicalVideoURL,
        title: String,
        uploader: String?,
        thumbnailURL: URL?,
        isVertical: Bool,
        isLive: Bool,
        clipRange: VideoClipRange?,
        subtitleLanguage: String?,
        cookieOverride: VideoCookieSource,
        infoJSONPath: URL?
    ) {
        let record = VideoDownloadRecord(
            id: UUID(),
            urlString: canonical.url.absoluteString,
            platform: canonical.platform,
            title: title,
            uploader: uploader,
            thumbnailURLString: thumbnailURL?.absoluteString,
            format: selectedFormat,
            quality: selectedQuality,
            isVertical: isVertical,
            isLive: isLive,
            includeSubtitles: includeSubtitles,
            subtitleLanguage: subtitleLanguage,
            clipRange: clipRange,
            preciseCut: preciseCut,
            outputDirectoryPath: outputDirectory.path,
            phase: .queued,
            statusText: nil,
            progressFraction: nil,
            downloadedBytes: nil,
            totalBytes: nil,
            speedBytesPerSecond: nil,
            etaSeconds: nil,
            savedFilePath: nil,
            error: nil,
            createdAt: Date(),
            finishedAt: nil
        )
        tasks.insert(record, at: 0)
        taskCookieOverrides[record.id] = cookieOverride
        if let infoJSONPath {
            taskInfoJSONPaths[record.id] = infoJSONPath
        }
        trimAndPersistHistory()
    }

    private func pumpQueue() {
        let runningCount = runningSwiftTasks.count
        guard runningCount < Self.maxConcurrentDownloads else { return }

        // Start oldest queued items first (FIFO).
        let queued = tasks.reversed().filter { $0.phase == .queued }
        var slots = Self.maxConcurrentDownloads - runningCount
        for record in queued where slots > 0 {
            startTask(id: record.id)
            slots -= 1
        }
    }

    private func startTask(id: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let record = tasks[index]
        guard let canonical = VideoDownloadURL.canonicalize(record.urlString) else {
            tasks[index].phase = .failed
            tasks[index].error = VideoDownloadError(
                code: .unsupported,
                title: L10n.string("Invalid Link"),
                message: L10n.string("The saved URL is no longer valid."),
                rawDetail: nil
            )
            trimAndPersistHistory()
            return
        }

        tasks[index].phase = record.isLive ? .recordingLive : .preparing
        tasks[index].statusText = record.isLive ? L10n.string("Connecting to live stream…") : L10n.string("Preparing…")
        tasks[index].error = nil
        tasks[index].progressFraction = nil

        let chosenCookies = taskCookieOverrides[id] ?? .none
        let infoJSON = taskInfoJSONPaths[id]
        let outDir = URL(fileURLWithPath: record.outputDirectoryPath, isDirectory: true)

        let swiftTask = Task { [weak self] in
            guard let self else { return }
            if !self.hasRefreshedToolchain || self.toolchain == .empty {
                let discovered = await VideoDownloadToolchain.discover()
                self.toolchain = discovered
                self.hasRefreshedToolchain = true
            }

            do {
                let result = try await self.engine.download(
                    taskID: id,
                    canonical: canonical,
                    toolchain: self.toolchain,
                    outputDirectory: outDir,
                    format: record.format,
                    quality: record.quality,
                    isVertical: record.isVertical,
                    isLive: record.isLive,
                    cookieSource: chosenCookies,
                    includeSubtitles: record.includeSubtitles,
                    subtitleLanguage: record.subtitleLanguage,
                    clipRange: record.clipRange,
                    preciseCut: record.preciseCut,
                    infoJSONPath: infoJSON
                ) { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.applyEvent(event, to: id)
                    }
                }

                if let idx = self.tasks.firstIndex(where: { $0.id == id }) {
                    self.tasks[idx].phase = .completed
                    self.tasks[idx].progressFraction = 1.0
                    self.tasks[idx].statusText = nil
                    self.tasks[idx].speedBytesPerSecond = nil
                    self.tasks[idx].etaSeconds = nil
                    self.tasks[idx].savedFilePath = result.savedFileURL.path
                    self.tasks[idx].finishedAt = Date()
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: result.savedFileURL.path),
                       let size = attrs[.size] as? Int64 {
                        self.tasks[idx].totalBytes = size
                        self.tasks[idx].downloadedBytes = size
                    }
                    // Improve placeholder title from saved filename when quick-downloaded without probe.
                    if self.tasks[idx].title.hasPrefix("http://") || self.tasks[idx].title.hasPrefix("https://") {
                        self.tasks[idx].title = result.savedFileURL.deletingPathExtension().lastPathComponent
                    }
                }
            } catch let error as VideoDownloadError {
                if let idx = self.tasks.firstIndex(where: { $0.id == id }) {
                    if error.code == .cancelled {
                        self.tasks[idx].phase = .cancelled
                        self.tasks[idx].error = nil
                    } else {
                        self.tasks[idx].phase = .failed
                        self.tasks[idx].error = error
                    }
                    self.tasks[idx].speedBytesPerSecond = nil
                    self.tasks[idx].etaSeconds = nil
                    self.tasks[idx].finishedAt = Date()
                }
            } catch {
                if let idx = self.tasks.firstIndex(where: { $0.id == id }) {
                    self.tasks[idx].phase = .failed
                    self.tasks[idx].error = VideoDownloadError(
                        code: .unknown,
                        title: L10n.string("Download Failed"),
                        message: error.localizedDescription,
                        rawDetail: nil
                    )
                    self.tasks[idx].speedBytesPerSecond = nil
                    self.tasks[idx].etaSeconds = nil
                    self.tasks[idx].finishedAt = Date()
                }
            }

            self.runningSwiftTasks.removeValue(forKey: id)
            if let path = self.taskInfoJSONPaths.removeValue(forKey: id) {
                try? FileManager.default.removeItem(at: path)
            }
            self.trimAndPersistHistory()
            self.pumpQueue()
        }

        runningSwiftTasks[id] = swiftTask
    }

    private func applyEvent(_ event: VideoOutputLineEvent, to taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        switch event {
        case .progress(let progress):
            if !tasks[idx].isLive {
                tasks[idx].phase = progress.status == "finished" ? .processing : .downloading
            } else {
                tasks[idx].phase = .recordingLive
            }
            tasks[idx].downloadedBytes = progress.downloadedBytes
            tasks[idx].totalBytes = progress.totalBytes
            tasks[idx].speedBytesPerSecond = progress.speedBytesPerSecond
            tasks[idx].etaSeconds = progress.etaSeconds
            if let fraction = progress.fraction {
                tasks[idx].progressFraction = fraction
            }
            tasks[idx].statusText = nil
        case .postProcessing(let label):
            tasks[idx].phase = .processing
            tasks[idx].statusText = label
            tasks[idx].speedBytesPerSecond = nil
            tasks[idx].etaSeconds = nil
        case .finalFilePath(let path):
            tasks[idx].savedFilePath = path
        }
    }

    // MARK: - Task Controls

    func stopLiveRecording(_ id: UUID) {
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            tasks[idx].phase = .processing
            tasks[idx].statusText = L10n.string("Finalizing live recording…")
        }
        engine.processRegistry.stopLiveGracefully(id)
    }

    func cancelTask(_ id: UUID) {
        if let idx = tasks.firstIndex(where: { $0.id == id }), tasks[idx].phase == .queued {
            tasks[idx].phase = .cancelled
            tasks[idx].finishedAt = Date()
            trimAndPersistHistory()
            return
        }
        engine.processRegistry.cancel(id)
        runningSwiftTasks[id]?.cancel()
    }

    func retryTask(_ id: UUID, overrideCookies: VideoCookieSource? = nil) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }), !tasks[idx].phase.isActive else { return }
        if let overrideCookies {
            taskCookieOverrides[id] = overrideCookies
        }
        tasks[idx].phase = .queued
        tasks[idx].error = nil
        tasks[idx].statusText = nil
        tasks[idx].progressFraction = nil
        tasks[idx].downloadedBytes = nil
        tasks[idx].speedBytesPerSecond = nil
        tasks[idx].etaSeconds = nil
        tasks[idx].finishedAt = nil
        trimAndPersistHistory()
        pumpQueue()
    }

    func removeTask(_ id: UUID) {
        cancelTask(id)
        tasks.removeAll { $0.id == id }
        taskCookieOverrides.removeValue(forKey: id)
        trimAndPersistHistory()
    }

    func clearFinished() {
        tasks.removeAll { !$0.phase.isActive }
        trimAndPersistHistory()
    }

    func revealInFinder(_ id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }),
              let fileURL = record.savedFileURL,
              FileManager.default.fileExists(atPath: fileURL.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func openFile(_ id: UUID) {
        guard let record = tasks.first(where: { $0.id == id }),
              let fileURL = record.savedFileURL,
              FileManager.default.fileExists(atPath: fileURL.path) else { return }
        NSWorkspace.shared.open(fileURL)
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.title = L10n.string("Choose Download Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputDirectory
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        outputDirectory = chosen
        UserDefaults.standard.set(chosen.path, forKey: Self.outputDirDefaultsKey)
    }

    func chooseCookiesFile() {
        let panel = NSOpenPanel()
        panel.title = L10n.string("Choose cookies.txt File")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        cookieSource = .cookiesFile(chosen.path)
    }

    func openSourceInNewTab(_ url: URL) {
        openURLInNewTab?(url)
    }

    /// Called when Nous Browser is shutting down so no `yt-dlp` or `ffmpeg` child processes remain.
    func shutdown() {
        probeTask?.cancel()
        installTask?.cancel()
        for (_, task) in runningSwiftTasks { task.cancel() }
        runningSwiftTasks.removeAll()
        engine.processRegistry.cancelAll()
        for idx in tasks.indices where tasks[idx].phase.isActive {
            tasks[idx].phase = .cancelled
            tasks[idx].finishedAt = Date()
        }
        trimAndPersistHistory()
    }

    // MARK: - Persistence

    private func trimAndPersistHistory() {
        if tasks.count > Self.maxHistoryItems {
            let active = tasks.filter { $0.phase.isActive }
            let finished = tasks.filter { !$0.phase.isActive }.prefix(max(0, Self.maxHistoryItems - active.count))
            tasks = active + finished
        }
        Self.saveHistory(tasks, to: historyFileURL)
    }

    nonisolated static func loadHistory(from url: URL) -> [VideoDownloadRecord] {
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode([VideoDownloadRecord].self, from: data) else {
            return []
        }
        // Any task that was active when the process exited cannot resume automatically; mark cancelled.
        for idx in decoded.indices where decoded[idx].phase.isActive {
            decoded[idx].phase = .cancelled
            decoded[idx].speedBytesPerSecond = nil
            decoded[idx].etaSeconds = nil
        }
        return decoded
    }

    nonisolated static func saveHistory(_ records: [VideoDownloadRecord], to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(records)
            try data.write(to: url, options: .atomic)
        } catch {}
    }
}
