import AppKit
import SwiftUI

/// Native page (`nous://video-downloader`) for analyzing and downloading videos from X/Twitter,
/// YouTube, Bilibili, TikTok, Instagram, Xiaohongshu, HLS streams, and direct media links.
struct VideoDownloaderView: View {
    let controller: BrowserController
    @State private var manager = VideoDownloadManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isURLFieldFocused: Bool

    private static let columnWidth: CGFloat = 1000

    private static func padding(for width: CGFloat) -> CGFloat {
        width < 640 ? 20 : width < 900 ? 28 : 40
    }

    private static func innerWidth(for available: CGFloat) -> CGFloat {
        max(0, min(columnWidth, available) - padding(for: available) * 2)
    }

    var body: some View {
        GeometryReader { geometry in
            let inner = Self.innerWidth(for: geometry.size.width)
            VStack(spacing: 0) {
                header
                    .frame(width: inner)
                    .frame(maxWidth: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if (!manager.toolchain.isReady && !manager.isCheckingToolchain) || manager.isInstallingToolchain || manager.toolchainError != nil {
                            engineSetupCard
                        } else if manager.toolchain.isReady && !manager.toolchain.hasRemuxer {
                            ffmpegHintBanner
                        }

                        composerCard

                        switch manager.probeState {
                        case .idle:
                            EmptyView()
                        case .probing(let urlString):
                            probingCard(urlString: urlString)
                        case .loaded(let info):
                            probeResultCard(info: info)
                        case .failed(let error, let url):
                            if !(error.code == .missingTool && !manager.toolchain.isReady) {
                                probeErrorCard(error: error, url: url)
                            }
                        }

                        downloadsSection
                    }
                    .frame(width: inner, alignment: .topLeading)
                    .padding(.top, 8)
                    .padding(.bottom, 48)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(LibraryStyle.page)
        .animation(reduceMotion ? nil : BrowserMotion.spring, value: manager.probeState)
        .animation(reduceMotion ? nil : BrowserMotion.spring, value: manager.tasks.map(\.id))
        .onAppear {
            manager.refreshToolchain()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Text(L10n.string("Video Downloader"))
                .font(.custom("InstrumentSerif-Regular", size: 40))
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                engineStatusPill
                folderPill
            }
        }
        .padding(.top, 44)
        .padding(.bottom, 18)
    }

    private var engineStatusPill: some View {
        HStack(spacing: 7) {
            if manager.isCheckingToolchain || manager.isInstallingToolchain {
                ProgressView().controlSize(.mini)
            } else {
                Circle()
                    .fill(manager.toolchain.isReady ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
            }
            if let ytDlp = manager.toolchain.ytDlp {
                Text("yt-dlp \(ytDlp.version ?? "")")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Button {
                    manager.installOrUpdateEngine()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(manager.isInstallingToolchain)
                .help(L10n.string("Update Download Engine"))
            } else {
                Text(L10n.string("Engine Not Installed"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .glassEffect(.regular, in: Capsule())
        .help(toolchainTooltip)
    }

    private var toolchainTooltip: String {
        var lines: [String] = []
        if let yt = manager.toolchain.ytDlp {
            lines.append("yt-dlp: \(yt.version ?? yt.url.lastPathComponent)")
        } else {
            lines.append("yt-dlp: \(L10n.string("Not Installed"))")
        }
        if let ff = manager.toolchain.ffmpeg {
            lines.append("ffmpeg: \(ff.url.path)")
        } else {
            lines.append("ffmpeg: \(L10n.string("Not Found"))")
        }
        if let js = manager.toolchain.jsRuntime {
            lines.append("JS: \(js.kind.rawValue) (\(js.url.path))")
        } else {
            lines.append("JS: \(L10n.string("Not Found"))")
        }
        return lines.joined(separator: "\n")
    }

    private var folderPill: some View {
        Button {
            manager.chooseOutputDirectory()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(manager.outputDirectory.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .glassEffect(.regular, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(L10n.format("Save to: %@", manager.outputDirectory.path))
    }

    // MARK: - Engine Setup Banner

    private var engineSetupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("Install Local Download Engine"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(L10n.string("Downloads official yt-dlp (SHA-256 verified) locally so Nous Browser can save videos from X, YouTube, Bilibili, TikTok, Instagram, and 1,000+ sites."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if !manager.isInstallingToolchain {
                    Button(L10n.string("Install Engine")) {
                        manager.installOrUpdateEngine()
                    }
                    .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 36, horizontalPadding: 16))
                }
            }
            if manager.isInstallingToolchain {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: manager.toolchainInstallProgress)
                    if !manager.toolchainStatusText.isEmpty {
                        Text(manager.toolchainStatusText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let error = manager.toolchainError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 12))
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(18)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var ffmpegHintBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(L10n.string("Install ffmpeg for 1080p/4K merging, MP3/FLAC extraction, and frame-accurate clips."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button(L10n.string("Copy brew command")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("brew install ffmpeg", forType: .string)
                controller.showToast(L10n.string("Command Copied"))
            }
            .buttonStyle(VideoCapsuleButtonStyle(height: 28, horizontalPadding: 12))
            .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06), lineWidth: 0.5)
        }
    }

    // MARK: - Link Composer Card

    private var composerCard: some View {
        let isProbing: Bool = {
            if case .probing = manager.probeState { return true }
            return false
        }()
        let trimmedInput = manager.inputURL.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(
                        L10n.string("Paste a video link from X, YouTube, Bilibili, TikTok…"),
                        text: $manager.inputURL
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($isURLFieldFocused)
                    .onSubmit {
                        manager.analyzeInput()
                    }
                    if !manager.inputURL.isEmpty {
                        Button {
                            manager.clearComposer()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help(L10n.string("Clear"))
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045),
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06), lineWidth: 0.5)
                }

                Button(L10n.string("Paste")) {
                    manager.pasteFromClipboard()
                }
                .buttonStyle(VideoCapsuleButtonStyle(height: 40, horizontalPadding: 18))

                Button {
                    manager.analyzeInput()
                } label: {
                    if isProbing {
                        ProgressView().controlSize(.small)
                            .tint(.white)
                    } else {
                        Text(L10n.string("Analyze"))
                    }
                }
                .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 40, horizontalPadding: 20))
                .disabled(trimmedInput.isEmpty || isProbing)
            }

            HStack(spacing: 8) {
                if let tabURL = manager.suggestedTabURL,
                   tabURL.absoluteString != trimmedInput {
                    Button {
                        manager.useSuggestedTabURL()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.system(size: 11))
                            Text(L10n.format("Use Current Tab · %@", tabURL.host ?? tabURL.absoluteString))
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }

                Text("X / Twitter · YouTube · Bilibili · TikTok · Instagram · Xiaohongshu · Vimeo · HLS")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.04), radius: 10, y: 3)
    }

    // MARK: - Probing / Error / Loaded Preview Cards

    private func probingCard(urlString: String) -> some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("Analyzing video link…"))
                    .font(.system(size: 14, weight: .semibold))
                Text(urlString)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(18)
        .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06), lineWidth: 0.5)
        }
    }

    private func probeErrorCard(error: VideoDownloadError, url: URL?) -> some View {
        VideoDownloadErrorCard(
            error: error,
            sourceURL: url,
            onOpenInBrowser: { target in
                controller.model.newTab(url: target)
            },
            onRetryWithNousCookies: {
                manager.analyzeInput(overrideCookies: .nousBrowser)
            },
            onRetry: {
                manager.analyzeInput()
            },
            onInstallEngine: {
                manager.installOrUpdateEngine()
            },
            onChooseFolder: {
                manager.chooseOutputDirectory()
            },
            onCopied: {
                controller.showToast(L10n.string("Copied"))
            }
        )
    }

    private func probeResultCard(info: VideoProbeInfo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Top preview row: thumbnail + metadata
            HStack(alignment: .top, spacing: 16) {
                VideoThumbnailPreview(
                    url: info.thumbnailURL,
                    platform: info.canonical.platform,
                    duration: info.durationSeconds,
                    isLive: info.isLive
                )
                .frame(width: 192, height: 108)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Label(info.canonical.platform.displayName, systemImage: info.canonical.platform.symbol)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.06), in: Capsule())
                            .foregroundStyle(.secondary)

                        if let w = info.width, let h = info.height, w > 0, h > 0 {
                            Text(info.isVertical ? "\(w)×\(h) · \(L10n.string("Vertical"))" : "\(w)×\(h)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }

                        if info.isPlaylist {
                            Text(L10n.format("%d items", info.playlistEntries.count))
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }

                    Text(info.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(2)
                        .textSelection(.enabled)

                    if let uploader = info.uploader {
                        Text(uploader)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if info.isUpcomingLive {
                        Label(L10n.string("This premiere or live stream has not started yet."), systemImage: "clock")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }

            Divider()

            // Format, quality, and cookies controls
            HStack(spacing: 12) {
                optionColumn(title: L10n.string("Format")) {
                    Picker("", selection: $manager.selectedFormat) {
                        ForEach(VideoOutputFormat.allCases) { format in
                            Text(format.displayName).tag(format)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }

                if !manager.selectedFormat.isAudioOnly {
                    optionColumn(title: L10n.string("Quality")) {
                        Picker("", selection: $manager.selectedQuality) {
                            Text(VideoQualityOption.best.displayName).tag(VideoQualityOption.best)
                            if info.availableQualities.isEmpty {
                                ForEach(VideoQualityOption.tieredCases) { q in
                                    Text(q.displayName).tag(q)
                                }
                            } else {
                                ForEach(info.availableQualities) { tier in
                                    Text(qualityTierLabel(tier)).tag(tier.quality)
                                }
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }
                }

                optionColumn(title: L10n.string("Cookies")) {
                    Menu {
                        ForEach(VideoCookieSource.selectablePresets, id: \.self) { preset in
                            Button {
                                manager.cookieSource = preset
                            } label: {
                                if manager.cookieSource == preset {
                                    Label(preset.displayName, systemImage: "checkmark")
                                } else {
                                    Text(preset.displayName)
                                }
                            }
                        }
                        Divider()
                        Button(L10n.string("Choose cookies.txt…")) {
                            manager.chooseCookiesFile()
                        }
                    } label: {
                        HStack {
                            Text(manager.cookieSource.displayName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                            in: Capsule()
                        )
                    }
                    .menuStyle(.borderlessButton)
                }
            }

            // Advanced toggles: Subtitles & Clip Section
            if !info.isLive {
                HStack(spacing: 18) {
                    if !manager.selectedFormat.isAudioOnly {
                        Toggle(L10n.string("Embed Subtitles"), isOn: $manager.includeSubtitles)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))

                        if manager.includeSubtitles && !info.availableSubtitles.isEmpty {
                            Picker("", selection: $manager.selectedSubtitleLanguage) {
                                Text(L10n.string("Auto")).tag("auto")
                                ForEach(info.availableSubtitles.prefix(20), id: \.self) { lang in
                                    Text(lang).tag(lang)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 100)
                        }
                    }

                    if !info.isPlaylist {
                        Toggle(L10n.string("Clip Segment"), isOn: $manager.clipEnabled)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                    }
                    Spacer()
                }

                if manager.clipEnabled && !info.isPlaylist {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text(L10n.string("From"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            TextField("0:00", text: $manager.clipStartText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 90)
                            Text(L10n.string("To"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            TextField(info.durationSeconds.map(VideoDownloadURL.formatDuration) ?? "1:30", text: $manager.clipEndText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 90)
                            Toggle(L10n.string("Frame-Accurate Cut"), isOn: $manager.preciseCut)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                            Spacer()
                        }
                        if let validationError = manager.clipValidationError {
                            Text(validationError)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(10)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
            }

            // Playlist / Multi-Video Selector
            if info.isPlaylist {
                playlistSelectionView(entries: info.playlistEntries)
            }

            // Action footer
            HStack(spacing: 12) {
                Button {
                    manager.chooseOutputDirectory()
                } label: {
                    Label(manager.outputDirectory.path.replacingOccurrences(
                        of: FileManager.default.homeDirectoryForCurrentUser.path,
                        with: "~"
                    ), systemImage: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    manager.startProbedDownload()
                } label: {
                    Label(primaryActionTitle(for: info), systemImage: primaryActionSymbol(for: info))
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 38, horizontalPadding: 20))
                .disabled(
                    info.isUpcomingLive
                    || (info.isPlaylist && manager.selectedPlaylistEntryIDs.isEmpty)
                    || (!manager.toolchain.isReady && info.canonical.kind != .directMedia)
                )
            }
        }
        .padding(18)
        .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.04), radius: 10, y: 3)
    }

    private func optionColumn<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playlistSelectionView(entries: [VideoPlaylistEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.format("Select videos (%d of %d)", manager.selectedPlaylistEntryIDs.count, entries.count))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(L10n.string("Select All")) {
                    manager.selectedPlaylistEntryIDs = Set(entries.map(\.id))
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)

                Button(L10n.string("Select None")) {
                    manager.selectedPlaylistEntryIDs.removeAll()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(entries) { entry in
                        let isSelected = manager.selectedPlaylistEntryIDs.contains(entry.id)
                        Button {
                            if isSelected {
                                manager.selectedPlaylistEntryIDs.remove(entry.id)
                            } else {
                                manager.selectedPlaylistEntryIDs.insert(entry.id)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                    .font(.system(size: 14))
                                Text("\(entry.index).")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 26, alignment: .trailing)
                                Text(entry.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 8)
                                if let dur = entry.durationSeconds {
                                    Text(VideoDownloadURL.formatDuration(dur))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.08) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 200)
            .padding(6)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
    }

    private func qualityTierLabel(_ tier: VideoQualityTier) -> String {
        var parts = [tier.quality.displayName]
        if let fps = tier.fps, fps >= 50 {
            parts.append("\(Int(fps.rounded()))fps")
        }
        if let bytes = tier.estimatedBytes, bytes > 0 {
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            parts.append("~\(formatted)")
        }
        return parts.joined(separator: " · ")
    }

    private func primaryActionTitle(for info: VideoProbeInfo) -> String {
        if info.isLive { return L10n.string("Record Live Stream") }
        if info.isPlaylist {
            return L10n.format("Download %d Items", manager.selectedPlaylistEntryIDs.count)
        }
        if manager.selectedFormat.isAudioOnly {
            return L10n.string("Download Audio")
        }
        return L10n.string("Download Video")
    }

    private func primaryActionSymbol(for info: VideoProbeInfo) -> String {
        if info.isLive { return "record.circle" }
        return "arrow.down.circle.fill"
    }

    // MARK: - Downloads Queue & History Section

    private var downloadsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.string("Downloads"))
                    .font(.system(size: 20, weight: .bold))
                if manager.activeDownloadCount > 0 {
                    Text("\(manager.activeDownloadCount)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                if manager.hasFinishedTasks {
                    Button(L10n.string("Clear Finished")) {
                        manager.clearFinished()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                }
            }

            if manager.tasks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.square")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(L10n.string("No video downloads yet"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(L10n.string("Paste a link above to preview formats and download videos directly to your Mac."))
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
                .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), lineWidth: 0.5)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(manager.tasks.enumerated()), id: \.element.id) { idx, record in
                        VideoDownloadTaskRow(
                            record: record,
                            onStopLive: { manager.stopLiveRecording(record.id) },
                            onCancel: { manager.cancelTask(record.id) },
                            onRetry: { manager.retryTask(record.id) },
                            onRetryWithNousCookies: { manager.retryTask(record.id, overrideCookies: .nousBrowser) },
                            onOpenInBrowser: {
                                if let url = record.sourceURL { controller.model.newTab(url: url) }
                            },
                            onOpenFile: { manager.openFile(record.id) },
                            onRevealInFinder: { manager.revealInFinder(record.id) },
                            onCopyLink: {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(record.urlString, forType: .string)
                                controller.showToast(L10n.string("Link Copied"))
                            },
                            onCopyError: { detail in
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(detail, forType: .string)
                                controller.showToast(L10n.string("Copied"))
                            },
                            onRemove: { manager.removeTask(record.id) }
                        )
                        if idx < manager.tasks.count - 1 {
                            Divider().padding(.leading, 84)
                        }
                    }
                }
                .padding(8)
                .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.04), radius: 10, y: 3)
            }
        }
    }
}

// MARK: - Subviews

private struct VideoThumbnailPreview: View {
    let url: URL?
    let platform: VideoPlatform
    let duration: Double?
    let isLive: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.06))

            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fill)
                    default:
                        Image(systemName: platform.symbol)
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: platform.symbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.secondary)
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    if isLive {
                        Text("LIVE")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .padding(6)
                    } else if let duration, duration > 0 {
                        Text(VideoDownloadURL.formatDuration(duration))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .padding(6)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct VideoDownloadErrorCard: View {
    let error: VideoDownloadError
    let sourceURL: URL?
    let onOpenInBrowser: (URL) -> Void
    let onRetryWithNousCookies: () -> Void
    let onRetry: () -> Void
    let onInstallEngine: () -> Void
    let onChooseFolder: () -> Void
    let onCopied: () -> Void

    @State private var showDetails = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.orange)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(error.title)
                        .font(.system(size: 14, weight: .semibold))
                    Text(error.message)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                switch error.recoveryAction {
                case .retryWithNousCookies:
                    Button(L10n.string("Retry with Nous Cookies"), action: onRetryWithNousCookies)
                        .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                        .font(.system(size: 12, weight: .medium))
                    if let sourceURL {
                        Button(L10n.string("Open Page to Sign In")) { onOpenInBrowser(sourceURL) }
                            .buttonStyle(VideoCapsuleButtonStyle(height: 30, horizontalPadding: 14))
                            .font(.system(size: 12, weight: .medium))
                    }
                case .openInBrowser:
                    if let sourceURL {
                        Button(L10n.string("Open Page to Verify")) { onOpenInBrowser(sourceURL) }
                            .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                            .font(.system(size: 12, weight: .medium))
                    }
                    Button(L10n.string("Retry with Nous Cookies"), action: onRetryWithNousCookies)
                        .buttonStyle(VideoCapsuleButtonStyle(height: 30, horizontalPadding: 14))
                        .font(.system(size: 12, weight: .medium))
                case .installEngine:
                    Button(L10n.string("Install Engine"), action: onInstallEngine)
                        .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                        .font(.system(size: 12, weight: .medium))
                case .chooseFolder:
                    Button(L10n.string("Choose Download Folder"), action: onChooseFolder)
                        .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                        .font(.system(size: 12, weight: .medium))
                case .retry:
                    Button(L10n.string("Try Again"), action: onRetry)
                        .buttonStyle(VideoCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                        .font(.system(size: 12, weight: .medium))
                case .recordLive, .none:
                    EmptyView()
                }

                Spacer()

                if let detail = error.rawDetail, !detail.isEmpty {
                    Button(showDetails ? L10n.string("Hide Details") : L10n.string("Show Details")) {
                        showDetails.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
            }

            if showDetails, let detail = error.rawDetail {
                VStack(alignment: .trailing, spacing: 6) {
                    ScrollView {
                        Text(detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                    .padding(10)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    Button(L10n.string("Copy Error")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(detail, forType: .string)
                        onCopied()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(16)
        .background(LibraryStyle.card, in: RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LibraryStyle.radius, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.75)
        }
    }
}

private struct VideoDownloadTaskRow: View {
    let record: VideoDownloadRecord
    let onStopLive: () -> Void
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onRetryWithNousCookies: () -> Void
    let onOpenInBrowser: () -> Void
    let onOpenFile: () -> Void
    let onRevealInFinder: () -> Void
    let onCopyLink: () -> Void
    let onCopyError: (String) -> Void
    let onRemove: () -> Void

    @State private var showErrorDetail = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                thumbnail
                    .frame(width: 64, height: 40)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        badge(record.format.shortBadge)
                        if !record.format.isAudioOnly && record.quality != .best {
                            badge(record.quality.shortLabel)
                        }
                        if let clipSuffix = record.clipRange?.filenameSuffix {
                            badge(clipSuffix)
                        }
                    }

                    if record.phase.isActive {
                        if let fraction = record.progressFraction, record.phase == .downloading {
                            ProgressView(value: fraction)
                                .controlSize(.small)
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .controlSize(.small)
                        }
                    }

                    Text(subtitleLine)
                        .font(.system(size: 11))
                        .foregroundStyle(record.phase == .failed ? Color.orange : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 8)

                actionButtons
            }

            if record.phase == .failed, let err = record.error {
                HStack(spacing: 8) {
                    if err.code == .needLogin || err.code == .needVerify {
                        Button(L10n.string("Retry with Nous Cookies"), action: onRetryWithNousCookies)
                            .buttonStyle(VideoCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                            .font(.system(size: 11.5, weight: .medium))
                        Button(L10n.string("Open Page"), action: onOpenInBrowser)
                            .buttonStyle(VideoCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    if let raw = err.rawDetail, !raw.isEmpty {
                        Button(showErrorDetail ? L10n.string("Hide Details") : L10n.string("Show Details")) {
                            showErrorDetail.toggle()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.leading, 76)

                if showErrorDetail, let raw = err.rawDetail {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(raw)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        Button(L10n.string("Copy Error")) { onCopyError(raw) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.leading, 76)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
    }

    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.06))
            if let url = record.thumbnailURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: record.platform.symbol)
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: record.platform.symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), in: Capsule())
            .foregroundStyle(.secondary)
    }

    private var subtitleLine: String {
        switch record.phase {
        case .queued, .preparing, .processing:
            return record.statusText ?? record.phase.label
        case .recordingLive:
            var parts = [L10n.string("Recording Live…")]
            if let dl = record.downloadedBytes, dl > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: dl, countStyle: .file))
            }
            if let speed = record.speedBytesPerSecond, speed > 0 {
                parts.append("\(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file))/s")
            }
            return parts.joined(separator: " · ")
        case .downloading:
            var parts: [String] = []
            if let fraction = record.progressFraction {
                parts.append("\(Int((fraction * 100).rounded()))%")
            }
            if let dl = record.downloadedBytes, let total = record.totalBytes, total > 0 {
                let dlStr = ByteCountFormatter.string(fromByteCount: dl, countStyle: .file)
                let totStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                parts.append("\(dlStr) / \(totStr)")
            } else if let dl = record.downloadedBytes, dl > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: dl, countStyle: .file))
            }
            if let speed = record.speedBytesPerSecond, speed > 0 {
                parts.append("\(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file))/s")
            }
            if let eta = record.etaSeconds, eta > 0 {
                parts.append(L10n.format("%@ left", VideoDownloadURL.formatDuration(eta)))
            }
            return parts.isEmpty ? record.phase.label : parts.joined(separator: " · ")
        case .completed:
            var parts = [record.platform.displayName]
            if let total = record.totalBytes, total > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
            }
            if let path = record.savedFilePath {
                parts.append((path as NSString).lastPathComponent)
            }
            return parts.joined(separator: " · ")
        case .failed:
            return record.error?.title ?? record.phase.label
        case .cancelled:
            return L10n.string("Cancelled")
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        HStack(spacing: 8) {
            switch record.phase {
            case .recordingLive:
                Button(L10n.string("Stop & Save"), action: onStopLive)
                    .buttonStyle(VideoCapsuleButtonStyle(prominent: true, tint: .red, height: 32, horizontalPadding: 14))
                    .font(.system(size: 12, weight: .semibold))
            case .queued, .preparing, .downloading, .processing:
                rowIconButton("xmark", help: L10n.string("Cancel"), action: onCancel)
            case .completed:
                if record.savedFileExists {
                    rowIconButton("play.fill", help: L10n.string("Open File"), action: onOpenFile)
                    rowIconButton("folder", help: L10n.string("Show in Finder"), action: onRevealInFinder)
                }
                rowIconButton("link", help: L10n.string("Copy Link"), action: onCopyLink)
                rowIconButton("trash", help: L10n.string("Remove"), action: onRemove)
            case .failed, .cancelled:
                rowIconButton("arrow.clockwise", help: L10n.string("Retry"), action: onRetry)
                rowIconButton("link", help: L10n.string("Copy Link"), action: onCopyLink)
                rowIconButton("trash", help: L10n.string("Remove"), action: onRemove)
            }
        }
    }

    private func rowIconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(VideoCircleIconButtonStyle())
        .help(help)
    }
}

private struct VideoCapsuleButtonStyle: ButtonStyle {
    var prominent = false
    var tint: Color? = nil
    var height: CGFloat = 40
    var horizontalPadding: CGFloat = 18

    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: prominent ? .semibold : .medium))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .contentShape(Capsule())
            .glassEffect(
                prominent
                    ? .regular.tint(tint ?? .accentColor).interactive(enabled)
                    : .regular.interactive(enabled),
                in: Capsule()
            )
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : BrowserMotion.interaction, value: configuration.isPressed)
    }
}

private struct VideoCircleIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .glassEffect(.regular.interactive(enabled), in: Circle())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(reduceMotion ? nil : BrowserMotion.interaction, value: configuration.isPressed)
    }
}
