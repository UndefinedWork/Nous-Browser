import Darwin
import Foundation

// MARK: - User-Facing Options

nonisolated enum VideoOutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4
    case original
    case audioM4A
    case audioMP3
    case audioFLAC

    var id: String { rawValue }

    var isAudioOnly: Bool {
        switch self {
        case .audioM4A, .audioMP3, .audioFLAC: true
        case .mp4, .original: false
        }
    }

    var displayName: String {
        switch self {
        case .mp4: L10n.string("MP4 (Compatible)")
        case .original: L10n.string("Original (Best)")
        case .audioM4A: L10n.string("Audio (M4A)")
        case .audioMP3: L10n.string("Audio (MP3)")
        case .audioFLAC: L10n.string("Audio (FLAC)")
        }
    }

    var shortBadge: String {
        switch self {
        case .mp4: "MP4"
        case .original: L10n.string("Best")
        case .audioM4A: "M4A"
        case .audioMP3: "MP3"
        case .audioFLAC: "FLAC"
        }
    }

    var ytDlpAudioFormat: String? {
        switch self {
        case .audioM4A: "m4a"
        case .audioMP3: "mp3"
        case .audioFLAC: "flac"
        case .mp4, .original: nil
        }
    }
}

nonisolated enum VideoQualityOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case best
    case p2160
    case p1440
    case p1080
    case p720
    case p480
    case p360

    var id: String { rawValue }

    var maxDimension: Int? {
        switch self {
        case .best: nil
        case .p2160: 2160
        case .p1440: 1440
        case .p1080: 1080
        case .p720: 720
        case .p480: 480
        case .p360: 360
        }
    }

    var displayName: String {
        switch self {
        case .best: L10n.string("Best Available")
        case .p2160: "4K (2160p)"
        case .p1440: "2K (1440p)"
        case .p1080: "1080p HD"
        case .p720: "720p HD"
        case .p480: "480p"
        case .p360: "360p"
        }
    }

    var shortLabel: String {
        switch self {
        case .best: L10n.string("Best")
        case .p2160: "4K"
        case .p1440: "1440p"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        case .p360: "360p"
        }
    }

    static let tieredCases: [VideoQualityOption] = [.p2160, .p1440, .p1080, .p720, .p480, .p360]
}

nonisolated enum VideoCookieSource: Hashable, Codable, Sendable {
    case none
    case nousBrowser
    case chrome
    case safari
    case firefox
    case edge
    case brave
    case cookiesFile(String)

    static let selectablePresets: [VideoCookieSource] = [
        .none, .nousBrowser, .chrome, .safari, .firefox, .edge, .brave
    ]

    var displayName: String {
        switch self {
        case .none: L10n.string("Public (No Cookies)")
        case .nousBrowser: L10n.string("Nous Browser")
        case .chrome: "Google Chrome"
        case .safari: "Safari"
        case .firefox: "Firefox"
        case .edge: "Microsoft Edge"
        case .brave: "Brave"
        case .cookiesFile(let path): (path as NSString).lastPathComponent
        }
    }

    var ytDlpBrowserName: String? {
        switch self {
        case .chrome: "chrome"
        case .safari: "safari"
        case .firefox: "firefox"
        case .edge: "edge"
        case .brave: "brave"
        case .none, .nousBrowser, .cookiesFile: nil
        }
    }

    var usesAuthentication: Bool {
        if case .none = self { return false }
        return true
    }
}

// MARK: - Probe Metadata

nonisolated struct VideoQualityTier: Equatable, Sendable, Identifiable {
    let quality: VideoQualityOption
    let estimatedBytes: Int64?
    let fps: Double?

    var id: String { quality.id }
}

nonisolated struct VideoPlaylistEntry: Equatable, Sendable, Identifiable {
    let id: String
    let index: Int
    let title: String
    let url: URL
    let durationSeconds: Double?
    let thumbnailURL: URL?
}

nonisolated struct VideoProbeInfo: Equatable, Sendable {
    let url: URL
    let canonical: CanonicalVideoURL
    let title: String
    let uploader: String?
    let durationSeconds: Double?
    let thumbnailURL: URL?
    let width: Int?
    let height: Int?
    let isLive: Bool
    let isUpcomingLive: Bool
    let availableQualities: [VideoQualityTier]
    let availableSubtitles: [String]
    let playlistEntries: [VideoPlaylistEntry]
    let sanitizedInfoJSONPath: URL?

    var isVertical: Bool {
        guard let width, let height, width > 0, height > 0 else { return false }
        return height > width
    }

    var isPlaylist: Bool { !playlistEntries.isEmpty }
}

// MARK: - Structured Error Classification

nonisolated enum VideoDownloadErrorCode: String, Codable, Equatable, Sendable {
    case needLogin
    case needVerify
    case drmProtected
    case geoRestricted
    case blocked
    case unavailable
    case unsupported
    case noMedia
    case liveUpcoming
    case liveStream
    case rateLimited
    case network
    case diskFull
    case missingTool
    case cancelled
    case unknown
}

nonisolated enum VideoErrorRecoveryAction: Equatable, Sendable {
    case openInBrowser
    case retryWithNousCookies
    case recordLive
    case installEngine
    case chooseFolder
    case retry
}

nonisolated struct VideoDownloadError: Error, Equatable, Codable, Sendable {
    let code: VideoDownloadErrorCode
    let title: String
    let message: String
    let rawDetail: String?

    var recoveryAction: VideoErrorRecoveryAction? {
        switch code {
        case .needLogin: .retryWithNousCookies
        case .needVerify: .openInBrowser
        case .liveStream: .recordLive
        case .missingTool: .installEngine
        case .diskFull: .chooseFolder
        case .rateLimited, .network, .blocked, .unknown: .retry
        case .drmProtected, .geoRestricted, .unavailable, .unsupported, .noMedia, .liveUpcoming, .cancelled: nil
        }
    }

    var secondaryBrowserAction: Bool {
        code == .needLogin || code == .needVerify
    }

    static func missingEngine() -> VideoDownloadError {
        VideoDownloadError(
            code: .missingTool,
            title: L10n.string("Download Engine Required"),
            message: L10n.string("Install the local yt-dlp engine to analyze and download web videos."),
            rawDetail: nil
        )
    }

    static func cancelled() -> VideoDownloadError {
        VideoDownloadError(
            code: .cancelled,
            title: L10n.string("Download Cancelled"),
            message: L10n.string("The download was cancelled."),
            rawDetail: nil
        )
    }
}

nonisolated enum VideoErrorClassifier {
    /// Strips ANSI terminal escape codes and keeps a concise, readable tail for diagnostics.
    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{001B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression)
    }

    static func cleanTail(_ raw: String, maxLines: Int = 24) -> String? {
        let stripped = stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return nil }
        let lines = stripped.split(whereSeparator: \.isNewline).map(String.init)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    static func classify(stderr: String, exitCode: Int32 = 1) -> VideoDownloadError {
        let cleaned = stripANSI(stderr)
        let lower = cleaned.lowercased()
        let detail = cleanTail(cleaned)

        func make(_ code: VideoDownloadErrorCode, _ title: String, _ message: String) -> VideoDownloadError {
            VideoDownloadError(code: code, title: title, message: message, rawDetail: detail)
        }

        // Order matters: more specific classifications first.
        if lower.contains("drm") || lower.contains("widevine") || lower.contains("fairplay")
            || lower.contains("playready") {
            return make(
                .drmProtected,
                L10n.string("DRM-Protected Content"),
                L10n.string("This video uses DRM copy protection and cannot be downloaded.")
            )
        }

        if lower.contains("confirm you're not a bot") || lower.contains("confirm you’re not a bot")
            || lower.contains("sign in to confirm") || lower.contains("captcha")
            || lower.contains("human verification") || lower.contains("are you a robot") {
            return make(
                .needVerify,
                L10n.string("Verification Required"),
                L10n.string("The site requested human verification. Open the link in Nous Browser, verify, then retry with Nous Browser cookies.")
            )
        }

        if lower.contains("live event will begin") || lower.contains("premieres in")
            || lower.contains("this live event will begin") || lower.contains("scheduled") {
            return make(
                .liveUpcoming,
                L10n.string("Scheduled Stream"),
                L10n.string("This premiere or live stream has not started yet.")
            )
        }

        if lower.contains("not available in your country") || lower.contains("geo-restricted")
            || lower.contains("geo restricted") || lower.contains("blocked it in your country")
            || lower.contains("not available in your region") {
            return make(
                .geoRestricted,
                L10n.string("Region Restricted"),
                L10n.string("This video is not available in your current region.")
            )
        }

        if lower.contains("sign in") || lower.contains("login required") || lower.contains("login_required")
            || lower.contains("members-only") || lower.contains("join this channel")
            || lower.contains("age-restricted") || lower.contains("nsfw")
            || lower.contains("use --cookies") || lower.contains("cookies-from-browser")
            || lower.contains("requires authentication") || lower.contains("private video")
            || lower.contains("protected tweets") || lower.contains("only available for registered users")
            || lower.contains("http error 401") {
            return make(
                .needLogin,
                L10n.string("Sign-In Required"),
                L10n.string("This media requires an authenticated session. Sign in to the site in Nous Browser, then retry using Nous Browser cookies.")
            )
        }

        if lower.contains("429") || lower.contains("too many requests") || lower.contains("rate limit")
            || lower.contains("rate-limit") {
            return make(
                .rateLimited,
                L10n.string("Rate Limited"),
                L10n.string("The site temporarily limited requests. Wait a moment and try again.")
            )
        }

        if lower.contains("no space left on device") || lower.contains("disk full")
            || lower.contains("permission denied") || lower.contains("read-only file system") {
            return make(
                .diskFull,
                L10n.string("Could Not Write File"),
                L10n.string("Check available disk space or choose a different download folder.")
            )
        }

        if lower.contains("unsupported url") {
            return make(
                .unsupported,
                L10n.string("Unsupported Link"),
                L10n.string("This URL is not recognized as a supported video or audio source.")
            )
        }

        if lower.contains("no video could be found") || lower.contains("no video formats found")
            || lower.contains("no formats found") || lower.contains("no media found") {
            return make(
                .noMedia,
                L10n.string("No Downloadable Video Found"),
                L10n.string("This page does not appear to contain a downloadable video stream.")
            )
        }

        if lower.contains("video unavailable") || lower.contains("this video has been removed")
            || lower.contains("no longer available") || lower.contains("http error 404")
            || lower.contains("post is unavailable") || lower.contains("does not exist")
            || lower.contains("account has been suspended") || lower.contains("deleted") {
            return make(
                .unavailable,
                L10n.string("Video Unavailable"),
                L10n.string("This video has been removed, made private, or is no longer available.")
            )
        }

        if lower.contains("http error 403") || lower.contains("403 forbidden")
            || lower.contains("access denied") || lower.contains("cloudflare") {
            return make(
                .blocked,
                L10n.string("Access Blocked (403)"),
                L10n.string("The server blocked this download request. Retrying or using browser cookies may help.")
            )
        }

        if lower.contains("timed out") || lower.contains("timeout") || lower.contains("connection refused")
            || lower.contains("connection reset") || lower.contains("unable to download webpage")
            || lower.contains("nodename nor servname") || lower.contains("name resolution")
            || lower.contains("network is unreachable") || lower.contains("ssl")
            || lower.contains("tls") || lower.contains("proxyerror") || lower.contains("eof occurred") {
            return make(
                .network,
                L10n.string("Network Error"),
                L10n.string("Could not connect to the media server. Check your network or system proxy settings.")
            )
        }

        return make(
            .unknown,
            L10n.string("Download Failed"),
            L10n.format("The download engine exited with an error (code %d).", Int(exitCode))
        )
    }
}

// MARK: - Progress & Output Parsing

nonisolated enum VideoTaskPhase: String, Codable, Equatable, Sendable {
    case queued
    case preparing
    case downloading
    case recordingLive
    case processing
    case completed
    case failed
    case cancelled

    var isActive: Bool {
        switch self {
        case .queued, .preparing, .downloading, .recordingLive, .processing: true
        case .completed, .failed, .cancelled: false
        }
    }

    var label: String {
        switch self {
        case .queued: L10n.string("Queued")
        case .preparing: L10n.string("Preparing…")
        case .downloading: L10n.string("Downloading…")
        case .recordingLive: L10n.string("Recording Live…")
        case .processing: L10n.string("Merging & Finalizing…")
        case .completed: L10n.string("Completed")
        case .failed: L10n.string("Failed")
        case .cancelled: L10n.string("Cancelled")
        }
    }
}

nonisolated struct VideoDownloadProgress: Equatable, Sendable {
    let status: String
    let downloadedBytes: Int64?
    let totalBytes: Int64?
    let speedBytesPerSecond: Double?
    let etaSeconds: Double?

    var fraction: Double? {
        guard let downloaded = downloadedBytes, let total = totalBytes, total > 0 else { return nil }
        return min(1.0, max(0.0, Double(downloaded) / Double(total)))
    }
}

nonisolated enum VideoOutputLineEvent: Equatable, Sendable {
    case progress(VideoDownloadProgress)
    case finalFilePath(String)
    case postProcessing(String)
}

nonisolated enum VideoOutputParser {
    static let progressPrefix = "NOUS_DL|P|"
    static let filePrefix = "NOUS_DL|F|"

    static let progressTemplate =
        "download:NOUS_DL|P|%(progress.status)s|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s"
    static let afterMoveTemplate = "after_move:NOUS_DL|F|%(filepath)s"

    static func parse(line rawLine: String) -> VideoOutputLineEvent? {
        let line = VideoErrorClassifier.stripANSI(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        if line.hasPrefix(progressPrefix) {
            let body = String(line.dropFirst(progressPrefix.count))
            let parts = body.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 6 else { return nil }
            let status = parts[0]
            let downloaded = parseInt64(parts[1])
            let exactTotal = parseInt64(parts[2])
            let estimatedTotal = parseInt64(parts[3])
            let speed = parseDouble(parts[4])
            let eta = parseDouble(parts[5])
            return .progress(VideoDownloadProgress(
                status: status,
                downloadedBytes: downloaded,
                totalBytes: exactTotal ?? estimatedTotal,
                speedBytesPerSecond: speed,
                etaSeconds: eta
            ))
        }

        if line.hasPrefix(filePrefix) {
            let path = String(line.dropFirst(filePrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty, path != "NA", path != "None" {
                return .finalFilePath(path)
            }
            return nil
        }

        if line.hasPrefix("[Merger]") || line.hasPrefix("[Fixup") || line.hasPrefix("[VideoRemuxer]") {
            return .postProcessing(L10n.string("Merging video and audio…"))
        }
        if line.hasPrefix("[ExtractAudio]") {
            return .postProcessing(L10n.string("Extracting audio…"))
        }
        if line.hasPrefix("[EmbedSubtitle]") {
            return .postProcessing(L10n.string("Embedding subtitles…"))
        }
        return nil
    }

    private static func parseInt64(_ raw: String) -> Int64? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty || cleaned == "NA" || cleaned == "None" { return nil }
        if let integer = Int64(cleaned) { return integer }
        if let doubleVal = Double(cleaned), doubleVal.isFinite { return Int64(doubleVal) }
        return nil
    }

    private static func parseDouble(_ raw: String) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty || cleaned == "NA" || cleaned == "None" { return nil }
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}

// MARK: - Probe JSON Parser & Sanitizer

nonisolated enum VideoProbeParser {
    private static let preferredSubtitleOrder = [
        "zh-Hans", "zh-CN", "zh", "zh-Hant", "zh-TW", "en", "en-US", "ja", "ko", "fr", "de", "es"
    ]

    /// Parses `yt-dlp -J` JSON data into `VideoProbeInfo` and optionally writes a sanitized info JSON
    /// (with cookies and auth headers stripped) so Phase 2 downloads can reuse metadata without re-scraping.
    static func parse(
        jsonData: Data,
        canonical: CanonicalVideoURL,
        cacheDirectory: URL? = nil
    ) throws -> VideoProbeInfo {
        guard let root = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw VideoDownloadError(
                code: .unknown,
                title: L10n.string("Invalid Metadata"),
                message: L10n.string("Could not parse video metadata returned by yt-dlp."),
                rawDetail: nil
            )
        }

        let type = (root["_type"] as? String)?.lowercased()
        let rawEntries = root["entries"] as? [[String: Any]] ?? []
        let isMultiEntry = (type == "playlist" || type == "multi_video") && !rawEntries.isEmpty

        if isMultiEntry {
            let entries: [VideoPlaylistEntry] = rawEntries.enumerated().compactMap { offset, entry in
                let rawURL = (entry["webpage_url"] as? String)
                    ?? (entry["original_url"] as? String)
                    ?? (entry["url"] as? String)
                guard let urlString = rawURL, let entryURL = resolveEntryURL(urlString, parent: canonical) else {
                    return nil
                }
                let entryID = (entry["id"] as? String) ?? "\(offset + 1)"
                let entryTitle = (entry["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (entryTitle?.isEmpty == false ? entryTitle! : L10n.format("Video %d", offset + 1))
                let duration = parseNumber(entry["duration"])
                let thumb = extractThumbnailURL(from: entry)
                return VideoPlaylistEntry(
                    id: "\(offset)-\(entryID)",
                    index: offset + 1,
                    title: title,
                    url: entryURL,
                    durationSeconds: duration,
                    thumbnailURL: thumb
                )
            }

            let title = nonEmpty(root["title"] as? String)
                ?? entries.first?.title
                ?? canonical.host
            let uploader = nonEmpty(root["uploader"] as? String)
                ?? nonEmpty(root["channel"] as? String)
            let thumb = extractThumbnailURL(from: root) ?? entries.first?.thumbnailURL

            // If a multi-video post (e.g. a tweet with 2 videos) has full format dicts on entry[0],
            // expose quality tiers from entry[0] too.
            let firstEntryFormats = rawEntries.first?["formats"] as? [[String: Any]] ?? []
            let firstW = parseInt(rawEntries.first?["width"])
            let firstH = parseInt(rawEntries.first?["height"])
            let vertical = (firstW ?? 0) > 0 && (firstH ?? 0) > (firstW ?? 0)
            let qualities = extractQualityTiers(formats: firstEntryFormats, isVertical: vertical, duration: parseNumber(rawEntries.first?["duration"]))

            return VideoProbeInfo(
                url: canonical.url,
                canonical: canonical,
                title: title,
                uploader: uploader,
                durationSeconds: nil,
                thumbnailURL: thumb,
                width: firstW,
                height: firstH,
                isLive: false,
                isUpcomingLive: false,
                availableQualities: qualities,
                availableSubtitles: [],
                playlistEntries: entries,
                sanitizedInfoJSONPath: nil
            )
        }

        let title = nonEmpty(root["title"] as? String) ?? nonEmpty(root["fulltitle"] as? String) ?? canonical.host
        let uploader = nonEmpty(root["uploader"] as? String)
            ?? nonEmpty(root["channel"] as? String)
            ?? nonEmpty(root["creator"] as? String)
        let duration = parseNumber(root["duration"])
        let thumbnailURL = extractThumbnailURL(from: root)
        let width = parseInt(root["width"])
        let height = parseInt(root["height"])
        let formats = root["formats"] as? [[String: Any]] ?? []

        // Infer orientation from root dimensions or largest video format.
        let inferredDims = inferDimensions(rootWidth: width, rootHeight: height, formats: formats)
        let isVertical = (inferredDims.width ?? 0) > 0 && (inferredDims.height ?? 0) > (inferredDims.width ?? 0)

        let liveStatus = (root["live_status"] as? String)?.lowercased()
        let isLive = (root["is_live"] as? Bool == true) || liveStatus == "is_live"
        let isUpcoming = liveStatus == "is_upcoming"

        let qualities = extractQualityTiers(formats: formats, isVertical: isVertical, duration: duration)
        let subtitles = extractSubtitleLanguages(from: root)

        var cachedPath: URL?
        if let cacheDirectory, !isLive, !isUpcoming {
            let sanitized = sanitizeInfoDictionary(root)
            if let sanitizedData = try? JSONSerialization.data(withJSONObject: sanitized) {
                try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
                let file = cacheDirectory.appendingPathComponent("probe-\(UUID().uuidString).info.json")
                if FileManager.default.createFile(atPath: file.path, contents: sanitizedData,
                                                  attributes: [.posixPermissions: 0o600]) {
                    cachedPath = file
                }
            }
        }

        return VideoProbeInfo(
            url: canonical.url,
            canonical: canonical,
            title: title,
            uploader: uploader,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL,
            width: inferredDims.width,
            height: inferredDims.height,
            isLive: isLive,
            isUpcomingLive: isUpcoming,
            availableQualities: qualities,
            availableSubtitles: subtitles,
            playlistEntries: [],
            sanitizedInfoJSONPath: cachedPath
        )
    }

    /// Removes cookies and sensitive HTTP headers before writing cached `.info.json` to disk.
    static func sanitizeInfoDictionary(_ dict: [String: Any]) -> [String: Any] {
        var copy = dict
        copy.removeValue(forKey: "cookies")
        if var headers = copy["http_headers"] as? [String: Any] {
            for key in Array(headers.keys) {
                let lower = key.lowercased()
                if lower == "cookie" || lower == "authorization" || lower == "proxy-authorization" {
                    headers.removeValue(forKey: key)
                }
            }
            copy["http_headers"] = headers
        }
        if let formats = copy["formats"] as? [[String: Any]] {
            copy["formats"] = formats.map { fmt -> [String: Any] in
                var fCopy = fmt
                fCopy.removeValue(forKey: "cookies")
                if var headers = fCopy["http_headers"] as? [String: Any] {
                    for key in Array(headers.keys) {
                        let lower = key.lowercased()
                        if lower == "cookie" || lower == "authorization" || lower == "proxy-authorization" {
                            headers.removeValue(forKey: key)
                        }
                    }
                    fCopy["http_headers"] = headers
                }
                return fCopy
            }
        }
        return copy
    }

    private static func resolveEntryURL(_ raw: String, parent: CanonicalVideoURL) -> URL? {
        if let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return url
        }
        // Flat YouTube playlist entries often provide a bare 11-char video ID.
        if parent.platform == .youtube, !raw.contains("/"), !raw.isEmpty {
            return URL(string: "https://www.youtube.com/watch?v=\(raw)")
        }
        return nil
    }

    private static func inferDimensions(
        rootWidth: Int?,
        rootHeight: Int?,
        formats: [[String: Any]]
    ) -> (width: Int?, height: Int?) {
        if let w = rootWidth, let h = rootHeight, w > 0, h > 0 {
            return (w, h)
        }
        var bestArea = 0
        var best: (Int?, Int?) = (rootWidth, rootHeight)
        for fmt in formats {
            guard let w = parseInt(fmt["width"]), let h = parseInt(fmt["height"]), w > 0, h > 0 else { continue }
            let area = w * h
            if area > bestArea {
                bestArea = area
                best = (w, h)
            }
        }
        return best
    }

    private static func extractQualityTiers(
        formats: [[String: Any]],
        isVertical: Bool,
        duration: Double?
    ) -> [VideoQualityTier] {
        guard !formats.isEmpty else { return [] }

        // Estimate best audio stream size to add when pairing separate video+audio streams.
        var bestAudioBytes: Int64 = 0
        for fmt in formats {
            let vcodec = (fmt["vcodec"] as? String)?.lowercased() ?? "none"
            let acodec = (fmt["acodec"] as? String)?.lowercased() ?? "none"
            if vcodec == "none" && acodec != "none" {
                let bytes = estimateBytes(for: fmt, duration: duration) ?? 0
                if bytes > bestAudioBytes { bestAudioBytes = bytes }
            }
        }

        // Group video streams by their short-side resolution bucket.
        var bestByTier: [VideoQualityOption: (bytes: Int64?, fps: Double?)] = [:]
        for fmt in formats {
            let vcodec = (fmt["vcodec"] as? String)?.lowercased() ?? ""
            guard vcodec != "none" else { continue }
            let w = parseInt(fmt["width"]) ?? 0
            let h = parseInt(fmt["height"]) ?? 0
            let shortSide = isVertical ? w : h
            let effectiveDim = shortSide > 0 ? shortSide : max(w, h)
            guard effectiveDim >= 200 else { continue }

            let tier = bucketQuality(for: effectiveDim)
            let acodec = (fmt["acodec"] as? String)?.lowercased() ?? "none"
            var bytes = estimateBytes(for: fmt, duration: duration)
            if let b = bytes, acodec == "none", bestAudioBytes > 0 {
                bytes = b + bestAudioBytes
            }
            let fps = parseNumber(fmt["fps"])

            if let existing = bestByTier[tier] {
                let chosenBytes = maxOptional(existing.bytes, bytes)
                let chosenFps = maxOptionalDouble(existing.fps, fps)
                bestByTier[tier] = (chosenBytes, chosenFps)
            } else {
                bestByTier[tier] = (bytes, fps)
            }
        }

        return VideoQualityOption.tieredCases.compactMap { tier in
            guard let info = bestByTier[tier] else { return nil }
            return VideoQualityTier(quality: tier, estimatedBytes: info.bytes, fps: info.fps)
        }
    }

    private static func bucketQuality(for dimension: Int) -> VideoQualityOption {
        if dimension >= 2000 { return .p2160 }
        if dimension >= 1300 { return .p1440 }
        if dimension >= 960 { return .p1080 }
        if dimension >= 640 { return .p720 }
        if dimension >= 420 { return .p480 }
        return .p360
    }

    private static func estimateBytes(for fmt: [String: Any], duration: Double?) -> Int64? {
        if let exact = parseInt64(fmt["filesize"]), exact > 0 { return exact }
        if let approx = parseInt64(fmt["filesize_approx"]), approx > 0 { return approx }
        if let duration, duration > 0 {
            let kbps = parseNumber(fmt["tbr"]) ?? parseNumber(fmt["vbr"]) ?? parseNumber(fmt["abr"])
            if let kbps, kbps > 0 {
                return Int64((kbps * 1000.0 / 8.0) * duration)
            }
        }
        return nil
    }

    private static func extractSubtitleLanguages(from root: [String: Any]) -> [String] {
        var langs = Set<String>()
        if let subs = root["subtitles"] as? [String: Any] {
            for key in subs.keys where key != "live_chat" { langs.insert(key) }
        }
        if let auto = root["automatic_captions"] as? [String: Any] {
            for key in auto.keys where key != "live_chat" { langs.insert(key) }
        }
        return langs.sorted { lhs, rhs in
            let li = preferredSubtitleOrder.firstIndex(of: lhs) ?? Int.max
            let ri = preferredSubtitleOrder.firstIndex(of: rhs) ?? Int.max
            if li != ri { return li < ri }
            return lhs < rhs
        }
    }

    private static func extractThumbnailURL(from dict: [String: Any]) -> URL? {
        if let raw = dict["thumbnail"] as? String, let url = URL(string: raw) {
            return url
        }
        if let thumbs = dict["thumbnails"] as? [[String: Any]],
           let last = thumbs.last?["url"] as? String,
           let url = URL(string: last) {
            return url
        }
        return nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func parseInt(_ raw: Any?) -> Int? {
        if let v = raw as? Int { return v }
        if let v = raw as? NSNumber { return v.intValue }
        return nil
    }

    private static func parseInt64(_ raw: Any?) -> Int64? {
        if let v = raw as? Int64 { return v }
        if let v = raw as? Int { return Int64(v) }
        if let v = raw as? NSNumber { return v.int64Value }
        return nil
    }

    private static func parseNumber(_ raw: Any?) -> Double? {
        if let v = raw as? Double, v.isFinite { return v }
        if let v = raw as? Int { return Double(v) }
        if let v = raw as? NSNumber {
            let d = v.doubleValue
            return d.isFinite ? d : nil
        }
        return nil
    }

    private static func maxOptional(_ a: Int64?, _ b: Int64?) -> Int64? {
        switch (a, b) {
        case (.some(let x), .some(let y)): max(x, y)
        case (.some(let x), .none): x
        case (.none, .some(let y)): y
        case (.none, .none): nil
        }
    }

    private static func maxOptionalDouble(_ a: Double?, _ b: Double?) -> Double? {
        switch (a, b) {
        case (.some(let x), .some(let y)): max(x, y)
        case (.some(let x), .none): x
        case (.none, .some(let y)): y
        case (.none, .none): nil
        }
    }
}

// MARK: - Command Builder

nonisolated struct VideoDownloadRequest: Sendable {
    let canonical: CanonicalVideoURL
    let outputDirectory: URL
    let taskTempDirectory: URL
    let format: VideoOutputFormat
    let quality: VideoQualityOption
    let isVertical: Bool
    let isLive: Bool
    let cookieSource: VideoCookieSource
    let temporaryCookieFileURL: URL?
    let includeSubtitles: Bool
    let subtitleLanguage: String?
    let clipRange: VideoClipRange?
    let preciseCut: Bool
    let infoJSONPath: URL?
    let useYouTubeFallbackClient: Bool
    let proxyURL: String?
}

nonisolated enum VideoYtDlpCommandBuilder {
    static func probeArguments(
        for canonical: CanonicalVideoURL,
        toolchain: VideoToolchainStatus,
        cookieSource: VideoCookieSource,
        temporaryCookieFileURL: URL?,
        useYouTubeFallbackClient: Bool,
        proxyURL: String?
    ) -> [String] {
        var args: [String] = [
            "--no-warnings",
            "--no-color",
            "--no-config",
            "--skip-download",
            "-J"
        ]
        if canonical.isPlaylistHint {
            args += ["--flat-playlist", "--playlist-end", "200"]
        } else {
            args += ["--no-playlist"]
        }

        appendCommonRuntimeArgs(
            to: &args,
            toolchain: toolchain,
            cookieSource: cookieSource,
            temporaryCookieFileURL: temporaryCookieFileURL,
            platform: canonical.platform,
            useYouTubeFallbackClient: useYouTubeFallbackClient,
            proxyURL: proxyURL
        )

        args.append(canonical.url.absoluteString)
        return args
    }

    static func downloadArguments(
        for request: VideoDownloadRequest,
        toolchain: VideoToolchainStatus
    ) -> [String] {
        var args: [String] = [
            "--no-warnings",
            "--no-color",
            "--no-config",
            "--no-playlist",
            "--no-mtime",
            "--newline",
            "--progress",
            "-c",
            "--progress-template", VideoOutputParser.progressTemplate,
            "--print", VideoOutputParser.afterMoveTemplate,
            "-P", "home:\(request.outputDirectory.path)",
            "-P", "temp:\(request.taskTempDirectory.path)"
        ]

        // APFS-safe byte-clamped output template (255-byte filename ceiling).
        if let suffix = request.clipRange?.filenameSuffix {
            args += ["-o", "%(title).130B \(suffix).%(ext)s"]
        } else {
            args += ["-o", "%(title).150B.%(ext)s"]
        }

        appendCommonRuntimeArgs(
            to: &args,
            toolchain: toolchain,
            cookieSource: request.cookieSource,
            temporaryCookieFileURL: request.temporaryCookieFileURL,
            platform: request.canonical.platform,
            useYouTubeFallbackClient: request.useYouTubeFallbackClient,
            proxyURL: request.proxyURL
        )

        // Format selector & container flags.
        let hasFFmpeg = toolchain.hasRemuxer
        if request.format.isAudioOnly {
            if hasFFmpeg, let audioFmt = request.format.ytDlpAudioFormat {
                args += ["-f", "bestaudio/best", "-x", "--audio-format", audioFmt, "--audio-quality", "0"]
            } else {
                args += ["-f", "bestaudio[ext=m4a]/bestaudio/best"]
            }
        } else {
            let selector = buildVideoFormatSelector(
                quality: request.quality,
                isVertical: request.isVertical,
                prefersNoWatermark: request.canonical.platform.prefersNoWatermark,
                hasFFmpeg: hasFFmpeg
            )
            args += ["-f", selector]

            if request.format == .mp4 {
                args += ["-S", "vcodec:h264,ext:mp4:m4a,res,acodec:m4a"]
                if hasFFmpeg {
                    args += ["--merge-output-format", "mp4", "--remux-video", "mp4"]
                }
            }
        }

        // Subtitles.
        if request.includeSubtitles && !request.format.isAudioOnly && !request.isLive {
            let subLang = request.subtitleLanguage ?? "zh-Hans,zh,en.*"
            args += ["--write-subs", "--write-auto-subs", "--sub-langs", subLang]
            if hasFFmpeg {
                args += ["--embed-subs"]
            }
        }

        // Clip / Section download.
        if let sectionArg = request.clipRange?.ytDlpSectionArgument, !request.isLive {
            args += ["--download-sections", sectionArg]
            if request.preciseCut && hasFFmpeg {
                args.append("--force-keyframes-at-cuts")
            }
        }

        // Reuse sanitized probe info JSON when valid (avoids double-scraping).
        if let infoPath = request.infoJSONPath,
           !request.useYouTubeFallbackClient,
           !request.isLive,
           FileManager.default.fileExists(atPath: infoPath.path) {
            args += ["--load-info-json", infoPath.path]
        } else {
            args.append(request.canonical.url.absoluteString)
        }

        return args
    }

    static func buildVideoFormatSelector(
        quality: VideoQualityOption,
        isVertical: Bool,
        prefersNoWatermark: Bool,
        hasFFmpeg: Bool
    ) -> String {
        let dimKey = isVertical ? "width" : "height"
        let dimFilter = quality.maxDimension.map { "[\(dimKey)<=\($0)]" } ?? ""

        let base: String
        if hasFFmpeg {
            if dimFilter.isEmpty {
                base = "bestvideo+bestaudio/best"
            } else {
                base = "bestvideo\(dimFilter)+bestaudio/best\(dimFilter)/best"
            }
        } else {
            if dimFilter.isEmpty {
                base = "best[ext=mp4]/best"
            } else {
                base = "best[ext=mp4]\(dimFilter)/best\(dimFilter)/best"
            }
        }

        guard prefersNoWatermark else { return base }
        let noWatermark = hasFFmpeg
            ? "bestvideo[format_note!*=watermark]\(dimFilter)+bestaudio/best[format_note!*=watermark]\(dimFilter)"
            : "best[format_note!*=watermark][ext=mp4]\(dimFilter)/best[format_note!*=watermark]\(dimFilter)"
        return "\(noWatermark)/\(base)"
    }

    private static func appendCommonRuntimeArgs(
        to args: inout [String],
        toolchain: VideoToolchainStatus,
        cookieSource: VideoCookieSource,
        temporaryCookieFileURL: URL?,
        platform: VideoPlatform,
        useYouTubeFallbackClient: Bool,
        proxyURL: String?
    ) {
        if let jsRuntime = toolchain.jsRuntime {
            args += ["--no-js-runtimes", "--js-runtimes", jsRuntime.ytDlpArgument]
        }
        if let ffmpegDir = toolchain.ffmpeg?.url.deletingLastPathComponent().path {
            args += ["--ffmpeg-location", ffmpegDir]
        }
        if let proxyURL, !proxyURL.isEmpty {
            args += ["--proxy", proxyURL]
        }
        if useYouTubeFallbackClient && platform == .youtube {
            args += ["--extractor-args", "youtube:player_client=tv_simply,web_embedded"]
        }

        // Cookie flags: never send cookies when cookieSource is `.none`.
        switch cookieSource {
        case .none:
            break
        case .nousBrowser:
            if let tempFile = temporaryCookieFileURL {
                args += ["--cookies", tempFile.path]
            }
        case .cookiesFile(let path):
            if !path.isEmpty {
                args += ["--cookies", path]
            }
        case .chrome, .safari, .firefox, .edge, .brave:
            if let browser = cookieSource.ytDlpBrowserName {
                args += ["--cookies-from-browser", browser]
            }
        }
    }
}

// MARK: - Process Tree Lifecycle Registry

/// Tracks active subprocesses so Cancel, Stop Live Recording, and App Quit terminate
/// both `yt-dlp` and any child `ffmpeg` processes cleanly with zero leaks.
nonisolated final class VideoProcessRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var processes: [UUID: Process] = [:]
    private var cancelledIDs: Set<UUID> = []
    private var gracefulStopIDs: Set<UUID> = []

    func register(_ process: Process, for id: UUID) {
        lock.lock()
        processes[id] = process
        cancelledIDs.remove(id)
        gracefulStopIDs.remove(id)
        lock.unlock()
    }

    func unregister(_ id: UUID) {
        lock.lock()
        processes.removeValue(forKey: id)
        lock.unlock()
    }

    func wasCancelled(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledIDs.contains(id)
    }

    func wasGracefullyStopped(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return gracefulStopIDs.contains(id)
    }

    /// Sends `SIGINT` to child processes and `yt-dlp` so live recordings finalize containers cleanly.
    func stopLiveGracefully(_ id: UUID) {
        lock.lock()
        gracefulStopIDs.insert(id)
        let process = processes[id]
        lock.unlock()
        guard let process, process.isRunning else { return }
        Self.signalProcessTree(rootPID: process.processIdentifier, signal: SIGINT)
    }

    func cancel(_ id: UUID) {
        lock.lock()
        cancelledIDs.insert(id)
        let process = processes[id]
        lock.unlock()
        guard let process, process.isRunning else { return }
        let pid = process.processIdentifier
        Self.signalProcessTree(rootPID: pid, signal: SIGTERM)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
            if process.isRunning {
                Self.signalProcessTree(rootPID: pid, signal: SIGKILL)
            }
        }
    }

    func cancelAll() {
        lock.lock()
        let active = Array(processes)
        for (id, _) in active { cancelledIDs.insert(id) }
        lock.unlock()
        for (_, process) in active where process.isRunning {
            Self.signalProcessTree(rootPID: process.processIdentifier, signal: SIGTERM)
        }
        // Brief synchronous grace before SIGKILL on app shutdown.
        let deadline = Date().addingTimeInterval(0.6)
        while Date() < deadline && active.contains(where: { $0.value.isRunning }) {
            usleep(30_000)
        }
        for (_, process) in active where process.isRunning {
            Self.signalProcessTree(rootPID: process.processIdentifier, signal: SIGKILL)
        }
    }

    private static func signalProcessTree(rootPID: pid_t, signal: Int32) {
        for child in childPIDs(of: rootPID) {
            signalProcessTree(rootPID: child, signal: signal)
        }
        _ = Darwin.kill(rootPID, signal)
    }

    private static func childPIDs(of pid: pid_t) -> [pid_t] {
        let count = proc_listchildpids(pid, nil, 0)
        guard count > 0 else { return [] }
        var buffer = [pid_t](repeating: 0, count: Int(count) + 8)
        let actualBytes = buffer.withUnsafeMutableBytes { raw -> Int32 in
            proc_listchildpids(pid, raw.baseAddress, Int32(raw.count))
        }
        guard actualBytes > 0 else { return [] }
        let n = Int(actualBytes) / MemoryLayout<pid_t>.stride
        return buffer.prefix(n).filter { $0 > 0 }
    }
}

// MARK: - Subprocess Execution Engine

nonisolated struct VideoDownloadExecutionResult: Sendable {
    let savedFileURL: URL
    let allSavedFiles: [URL]
}

nonisolated final class VideoDownloadEngine: Sendable {
    let processRegistry = VideoProcessRegistry()
    private let probeCacheDirectory: URL

    init(probeCacheDirectory: URL? = nil) {
        self.probeCacheDirectory = probeCacheDirectory
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("nous-video-probes", isDirectory: true)
    }

    /// Phase 1: Probes a URL via `yt-dlp -J`, automatically falling back on public YouTube failures
    /// to `youtube:player_client=tv_simply,web_embedded`.
    func probe(
        canonical: CanonicalVideoURL,
        toolchain: VideoToolchainStatus,
        cookieSource: VideoCookieSource
    ) async throws -> VideoProbeInfo {
        guard let ytDlpURL = toolchain.ytDlp?.url else {
            if canonical.kind == .directMedia {
                return VideoProbeInfo(
                    url: canonical.url,
                    canonical: canonical,
                    title: canonical.url.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? canonical.host,
                    uploader: canonical.host,
                    durationSeconds: nil,
                    thumbnailURL: nil,
                    width: nil,
                    height: nil,
                    isLive: false,
                    isUpcomingLive: false,
                    availableQualities: [],
                    availableSubtitles: [],
                    playlistEntries: [],
                    sanitizedInfoJSONPath: nil
                )
            }
            throw VideoDownloadError.missingEngine()
        }

        let tempCookies = try prepareTemporaryCookiesIfNeeded(canonical: canonical, cookieSource: cookieSource)
        defer { tempCookies?.cleanup() }

        // First attempt: standard extractor settings.
        do {
            return try await runProbeOnce(
                ytDlpURL: ytDlpURL,
                canonical: canonical,
                toolchain: toolchain,
                cookieSource: cookieSource,
                temporaryCookieFileURL: tempCookies?.fileURL,
                useYouTubeFallbackClient: false
            )
        } catch let firstError as VideoDownloadError {
            // Public YouTube resilience: retry once with tv_simply,web_embedded when no cookies are used.
            let shouldRetryYT = canonical.platform == .youtube
                && !cookieSource.usesAuthentication
                && firstError.code != .cancelled
                && firstError.code != .drmProtected
                && firstError.code != .unavailable
                && firstError.code != .liveUpcoming
            guard shouldRetryYT else { throw firstError }
            return try await runProbeOnce(
                ytDlpURL: ytDlpURL,
                canonical: canonical,
                toolchain: toolchain,
                cookieSource: cookieSource,
                temporaryCookieFileURL: nil,
                useYouTubeFallbackClient: true
            )
        }
    }

    private func runProbeOnce(
        ytDlpURL: URL,
        canonical: CanonicalVideoURL,
        toolchain: VideoToolchainStatus,
        cookieSource: VideoCookieSource,
        temporaryCookieFileURL: URL?,
        useYouTubeFallbackClient: Bool
    ) async throws -> VideoProbeInfo {
        let (env, proxy) = VideoDownloadToolchain.buildSubprocessEnvironment(
            for: canonical.url,
            toolchain: toolchain
        )
        let args = VideoYtDlpCommandBuilder.probeArguments(
            for: canonical,
            toolchain: toolchain,
            cookieSource: cookieSource,
            temporaryCookieFileURL: temporaryCookieFileURL,
            useYouTubeFallbackClient: useYouTubeFallbackClient,
            proxyURL: proxy.proxyURL
        )

        let probeID = UUID()
        let result = try await runBufferedProcess(
            id: probeID,
            executable: ytDlpURL,
            arguments: args,
            environment: env
        )

        if result.exitCode == 0, !result.stdout.isEmpty {
            return try VideoProbeParser.parse(
                jsonData: result.stdout,
                canonical: canonical,
                cacheDirectory: probeCacheDirectory
            )
        }
        let rawErr = String(data: result.stderr, encoding: .utf8) ?? ""
        throw VideoErrorClassifier.classify(stderr: proxy.redact(rawErr), exitCode: result.exitCode)
    }

    /// Phase 2: Downloads media to `outputDirectory` with live progress updates and clean temp-dir isolation.
    func download(
        taskID: UUID,
        canonical: CanonicalVideoURL,
        toolchain: VideoToolchainStatus,
        outputDirectory: URL,
        format: VideoOutputFormat,
        quality: VideoQualityOption,
        isVertical: Bool,
        isLive: Bool,
        cookieSource: VideoCookieSource,
        includeSubtitles: Bool,
        subtitleLanguage: String?,
        clipRange: VideoClipRange?,
        preciseCut: Bool,
        infoJSONPath: URL?,
        onEvent: @escaping @Sendable (VideoOutputLineEvent) -> Void
    ) async throws -> VideoDownloadExecutionResult {
        // Direct media download via URLSession when yt-dlp is unavailable.
        if toolchain.ytDlp == nil && canonical.kind == .directMedia {
            return try await downloadDirectMedia(
                url: canonical.url,
                outputDirectory: outputDirectory,
                onEvent: onEvent
            )
        }

        guard let ytDlpURL = toolchain.ytDlp?.url else {
            throw VideoDownloadError.missingEngine()
        }

        let fm = FileManager.default
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let tempParent = outputDirectory.appendingPathComponent(".nous-dl-tmp", isDirectory: true)
        let taskTempDir = tempParent.appendingPathComponent(String(taskID.uuidString.prefix(12)).lowercased(), isDirectory: true)
        try fm.createDirectory(at: taskTempDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: taskTempDir)
            if let remaining = try? fm.contentsOfDirectory(atPath: tempParent.path), remaining.isEmpty {
                try? fm.removeItem(at: tempParent)
            }
        }

        let tempCookies = try prepareTemporaryCookiesIfNeeded(canonical: canonical, cookieSource: cookieSource)
        defer { tempCookies?.cleanup() }

        let (env, proxy) = VideoDownloadToolchain.buildSubprocessEnvironment(
            for: canonical.url,
            toolchain: toolchain
        )

        let baseRequest = VideoDownloadRequest(
            canonical: canonical,
            outputDirectory: outputDirectory,
            taskTempDirectory: taskTempDir,
            format: format,
            quality: quality,
            isVertical: isVertical,
            isLive: isLive,
            cookieSource: cookieSource,
            temporaryCookieFileURL: tempCookies?.fileURL,
            includeSubtitles: includeSubtitles,
            subtitleLanguage: subtitleLanguage,
            clipRange: clipRange,
            preciseCut: preciseCut,
            infoJSONPath: infoJSONPath,
            useYouTubeFallbackClient: false,
            proxyURL: proxy.proxyURL
        )

        do {
            return try await runDownloadOnce(
                taskID: taskID,
                ytDlpURL: ytDlpURL,
                request: baseRequest,
                toolchain: toolchain,
                environment: env,
                proxy: proxy,
                onEvent: onEvent
            )
        } catch let firstError as VideoDownloadError {
            // If cached info JSON expired or public YouTube returned 403, retry fresh with URL (+ fallback client for YouTube).
            let canRetryFresh = firstError.code != .cancelled
                && firstError.code != .drmProtected
                && firstError.code != .diskFull
                && (infoJSONPath != nil || (canonical.platform == .youtube && !cookieSource.usesAuthentication && firstError.code == .blocked))
            guard canRetryFresh else { throw firstError }

            let fallbackRequest = VideoDownloadRequest(
                canonical: canonical,
                outputDirectory: outputDirectory,
                taskTempDirectory: taskTempDir,
                format: format,
                quality: quality,
                isVertical: isVertical,
                isLive: isLive,
                cookieSource: cookieSource,
                temporaryCookieFileURL: tempCookies?.fileURL,
                includeSubtitles: includeSubtitles,
                subtitleLanguage: subtitleLanguage,
                clipRange: clipRange,
                preciseCut: preciseCut,
                infoJSONPath: nil,
                useYouTubeFallbackClient: canonical.platform == .youtube && !cookieSource.usesAuthentication,
                proxyURL: proxy.proxyURL
            )
            return try await runDownloadOnce(
                taskID: taskID,
                ytDlpURL: ytDlpURL,
                request: fallbackRequest,
                toolchain: toolchain,
                environment: env,
                proxy: proxy,
                onEvent: onEvent
            )
        }
    }

    private final class StreamPipeCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let onEvent: @Sendable (VideoOutputLineEvent) -> Void
        private var savedFiles: [URL] = []
        private var stderrChunks: [String] = []
        private var stdoutBuffer = Data()
        private var stderrBuffer = Data()

        init(onEvent: @escaping @Sendable (VideoOutputLineEvent) -> Void) {
            self.onEvent = onEvent
        }

        func appendStdout(_ data: Data) {
            guard !data.isEmpty else { return }
            let events = lock.withLock { () -> [VideoOutputLineEvent] in
                stdoutBuffer.append(data)
                return drainLines(from: &stdoutBuffer, isStdErr: false)
            }
            for event in events { onEvent(event) }
        }

        func appendStderr(_ data: Data) {
            guard !data.isEmpty else { return }
            let events = lock.withLock { () -> [VideoOutputLineEvent] in
                stderrBuffer.append(data)
                return drainLines(from: &stderrBuffer, isStdErr: true)
            }
            for event in events { onEvent(event) }
        }

        func finish(remainingOut: Data, remainingErr: Data) -> (files: [URL], stderrText: String) {
            let (events, files, errText) = lock.withLock { () -> ([VideoOutputLineEvent], [URL], String) in
                stdoutBuffer.append(remainingOut)
                if !stdoutBuffer.isEmpty { stdoutBuffer.append(0x0A) }
                let outEvents = drainLines(from: &stdoutBuffer, isStdErr: false)
                stderrBuffer.append(remainingErr)
                if !stderrBuffer.isEmpty { stderrBuffer.append(0x0A) }
                let errEvents = drainLines(from: &stderrBuffer, isStdErr: true)
                return (outEvents + errEvents, savedFiles, stderrChunks.joined(separator: "\n"))
            }
            for event in events { onEvent(event) }
            return (files, errText)
        }

        private func drainLines(from buffer: inout Data, isStdErr: Bool) -> [VideoOutputLineEvent] {
            var events: [VideoOutputLineEvent] = []
            while let nlIndex = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer.subdata(in: buffer.startIndex..<nlIndex)
                buffer.removeSubrange(buffer.startIndex...nlIndex)
                let line = String(data: lineData, encoding: .utf8) ?? ""
                if let event = VideoOutputParser.parse(line: line) {
                    if case .finalFilePath(let path) = event {
                        savedFiles.append(URL(fileURLWithPath: path))
                    }
                    events.append(event)
                } else if isStdErr {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        stderrChunks.append(trimmed)
                        if stderrChunks.count > 80 { stderrChunks.removeFirst() }
                    }
                }
            }
            return events
        }
    }

    private final class BufferedPipeCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var stdoutData = Data()
        private var stderrData = Data()

        func setStdout(_ data: Data) { lock.withLock { stdoutData = data } }
        func setStderr(_ data: Data) { lock.withLock { stderrData = data } }
        func snapshot() -> (stdout: Data, stderr: Data) { lock.withLock { (stdoutData, stderrData) } }
    }

    private func runDownloadOnce(
        taskID: UUID,
        ytDlpURL: URL,
        request: VideoDownloadRequest,
        toolchain: VideoToolchainStatus,
        environment: [String: String],
        proxy: VideoProxyConfig,
        onEvent: @escaping @Sendable (VideoOutputLineEvent) -> Void
    ) async throws -> VideoDownloadExecutionResult {
        let args = VideoYtDlpCommandBuilder.downloadArguments(for: request, toolchain: toolchain)
        let startedAt = Date()

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = ytDlpURL
                process.arguments = args
                process.environment = environment

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let collector = StreamPipeCollector(onEvent: onEvent)

                stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                    collector.appendStdout(handle.availableData)
                }

                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    collector.appendStderr(handle.availableData)
                }

                do {
                    try process.run()
                    self.processRegistry.register(process, for: taskID)
                    process.waitUntilExit()
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    self.processRegistry.unregister(taskID)
                    continuation.resume(throwing: VideoDownloadError(
                        code: .unknown,
                        title: L10n.string("Could Not Start Engine"),
                        message: error.localizedDescription,
                        rawDetail: nil
                    ))
                    return
                }

                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                let (finalFiles, errOutput) = collector.finish(remainingOut: remainingOut, remainingErr: remainingErr)

                let cancelled = self.processRegistry.wasCancelled(taskID)
                let stoppedLive = self.processRegistry.wasGracefullyStopped(taskID)
                self.processRegistry.unregister(taskID)

                if cancelled {
                    continuation.resume(throwing: VideoDownloadError.cancelled())
                    return
                }

                // Locate final output file (explicit --print path, or newest media file created for stopped live streams).
                let existingFiles = finalFiles.filter { FileManager.default.fileExists(atPath: $0.path) }
                if let primary = existingFiles.last {
                    continuation.resume(returning: VideoDownloadExecutionResult(
                        savedFileURL: primary,
                        allSavedFiles: existingFiles
                    ))
                    return
                }

                if (process.terminationStatus == 0 || stoppedLive),
                   let discovered = Self.findNewestMediaFile(in: request.outputDirectory, modifiedAfter: startedAt.addingTimeInterval(-2)) {
                    continuation.resume(returning: VideoDownloadExecutionResult(
                        savedFileURL: discovered,
                        allSavedFiles: [discovered]
                    ))
                    return
                }

                let error = VideoErrorClassifier.classify(
                    stderr: proxy.redact(errOutput),
                    exitCode: process.terminationStatus
                )
                continuation.resume(throwing: error)
            }
        }
    }

    private func prepareTemporaryCookiesIfNeeded(
        canonical: CanonicalVideoURL,
        cookieSource: VideoCookieSource
    ) throws -> TemporaryCookieFile? {
        guard case .nousBrowser = cookieSource else { return nil }
        do {
            return try NousCookieExporter.exportForURL(canonical)
        } catch let err as NousCookieExporter.ExportError {
            throw VideoDownloadError(
                code: .needLogin,
                title: L10n.string("No Nous Browser Session Found"),
                message: err.localizedDescription,
                rawDetail: nil
            )
        }
    }

    private func runBufferedProcess(
        id: UUID,
        executable: URL,
        arguments: [String],
        environment: [String: String]
    ) async throws -> (exitCode: Int32, stdout: Data, stderr: Data) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.environment = environment

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let readGroup = DispatchGroup()
                let collector = BufferedPipeCollector()

                do {
                    try process.run()
                    self.processRegistry.register(process, for: id)
                } catch {
                    continuation.resume(throwing: VideoDownloadError(
                        code: .unknown,
                        title: L10n.string("Could Not Start Engine"),
                        message: error.localizedDescription,
                        rawDetail: nil
                    ))
                    return
                }

                readGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    collector.setStdout(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                    readGroup.leave()
                }
                readGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    collector.setStderr(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                    readGroup.leave()
                }

                process.waitUntilExit()
                readGroup.wait()
                self.processRegistry.unregister(id)
                let output = collector.snapshot()
                continuation.resume(returning: (process.terminationStatus, output.stdout, output.stderr))
            }
        }
    }

    private func downloadDirectMedia(
        url: URL,
        outputDirectory: URL,
        onEvent: @escaping @Sendable (VideoOutputLineEvent) -> Void
    ) async throws -> VideoDownloadExecutionResult {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoErrorClassifier.classify(stderr: "HTTP Error \(http.statusCode)", exitCode: 1)
        }

        let suggestedName = response.suggestedFilename ?? url.lastPathComponent
        let safeName = VideoDownloadURL.utf8Clamped(suggestedName.isEmpty ? "video.mp4" : suggestedName, maxBytes: 180)
        let destination = uniqueFileURL(in: outputDirectory, preferredName: safeName)

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        let expectedTotal = response.expectedContentLength > 0 ? response.expectedContentLength : nil
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var received: Int64 = 0
        var lastEmitTime = Date()
        var lastEmitBytes: Int64 = 0

        for try await byte in bytes {
            if Task.isCancelled {
                try? handle.close()
                try? FileManager.default.removeItem(at: destination)
                throw VideoDownloadError.cancelled()
            }
            buffer.append(byte)
            received += 1
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                let now = Date()
                let dt = now.timeIntervalSince(lastEmitTime)
                if dt >= 0.25 {
                    let speed = Double(received - lastEmitBytes) / dt
                    let eta = expectedTotal.flatMap { total -> Double? in
                        speed > 0 ? Double(max(0, total - received)) / speed : nil
                    }
                    onEvent(.progress(VideoDownloadProgress(
                        status: "downloading",
                        downloadedBytes: received,
                        totalBytes: expectedTotal,
                        speedBytesPerSecond: speed,
                        etaSeconds: eta
                    )))
                    lastEmitTime = now
                    lastEmitBytes = received
                }
            }
        }
        if !buffer.isEmpty { try handle.write(contentsOf: buffer) }
        onEvent(.finalFilePath(destination.path))
        return VideoDownloadExecutionResult(savedFileURL: destination, allSavedFiles: [destination])
    }

    private func uniqueFileURL(in directory: URL, preferredName: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(preferredName)
        if !fm.fileExists(atPath: candidate.path) { return candidate }
        let ext = candidate.pathExtension
        let stem = candidate.deletingPathExtension().lastPathComponent
        for i in 2...999 {
            let name = ext.isEmpty ? "\(stem) (\(i))" : "\(stem) (\(i)).\(ext)"
            candidate = directory.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory.appendingPathComponent("\(UUID().uuidString)-\(preferredName)")
    }

    private static func findNewestMediaFile(in directory: URL, modifiedAfter: Date) -> URL? {
        let mediaExts: Set<String> = ["mp4", "mkv", "webm", "mov", "m4v", "ts", "m4a", "mp3", "flac", "wav", "opus"]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        return urls
            .filter { url in
                guard mediaExts.contains(url.pathExtension.lowercased()),
                      let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true,
                      let mod = values.contentModificationDate else { return false }
                return mod >= modifiedAfter
            }
            .sorted { lhs, rhs in
                let lm = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rm = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lm > rm
            }
            .first
    }
}
