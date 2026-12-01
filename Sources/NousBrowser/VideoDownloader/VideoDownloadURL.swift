import Foundation

/// Platform classification for video/audio links, used for UI badges, format defaults,
/// and domain-scoped cookie export.
nonisolated enum VideoPlatform: String, CaseIterable, Codable, Sendable, Identifiable {
    case youtube
    case twitter
    case bilibili
    case tiktok
    case douyin
    case instagram
    case xiaohongshu
    case vimeo
    case twitch
    case reddit
    case facebook
    case hls
    case directMedia
    case generic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .youtube: "YouTube"
        case .twitter: "X / Twitter"
        case .bilibili: "Bilibili"
        case .tiktok: "TikTok"
        case .douyin: "Douyin"
        case .instagram: "Instagram"
        case .xiaohongshu: "Xiaohongshu"
        case .vimeo: "Vimeo"
        case .twitch: "Twitch"
        case .reddit: "Reddit"
        case .facebook: "Facebook"
        case .hls: "HLS Stream"
        case .directMedia: L10n.string("Direct Media")
        case .generic: L10n.string("Web Video")
        }
    }

    var symbol: String {
        switch self {
        case .youtube: "play.rectangle.fill"
        case .twitter: "bubble.left.and.text.bubble.right"
        case .bilibili: "tv"
        case .tiktok, .douyin: "music.note"
        case .instagram, .xiaohongshu: "camera"
        case .vimeo: "film"
        case .twitch: "antenna.radiowaves.left.and.right"
        case .reddit: "text.bubble"
        case .facebook: "globe"
        case .hls: "dot.radiowaves.left.and.right"
        case .directMedia: "doc.fill"
        case .generic: "video"
        }
    }

    /// Short-form sites where non-watermarked streams should be preferred when available.
    var prefersNoWatermark: Bool {
        self == .tiktok || self == .douyin
    }

    /// Domain suffixes used when exporting browser cookies scoped to this site.
    func cookieDomainSuffixes(fallbackHost: String?) -> [String] {
        switch self {
        case .youtube:
            return ["youtube.com", "youtu.be", "googlevideo.com", "google.com"]
        case .twitter:
            return ["x.com", "twitter.com", "twimg.com"]
        case .bilibili:
            return ["bilibili.com", "bilivideo.com", "b23.tv"]
        case .tiktok:
            return ["tiktok.com", "tiktokv.com"]
        case .douyin:
            return ["douyin.com", "iesdouyin.com"]
        case .instagram:
            return ["instagram.com", "cdninstagram.com", "facebook.com"]
        case .xiaohongshu:
            return ["xiaohongshu.com", "xhscdn.com"]
        case .vimeo:
            return ["vimeo.com", "vimeocdn.com"]
        case .twitch:
            return ["twitch.tv", "jtvnw.net"]
        case .reddit:
            return ["reddit.com", "redd.it"]
        case .facebook:
            return ["facebook.com", "fb.watch", "fbcdn.net"]
        case .hls, .directMedia, .generic:
            guard let host = fallbackHost?.lowercased(), !host.isEmpty else { return [] }
            return [VideoDownloadURL.registrableDomain(for: host)]
        }
    }
}

nonisolated enum VideoURLKind: String, Codable, Sendable {
    case webpage
    case hls
    case directMedia
}

nonisolated struct CanonicalVideoURL: Equatable, Sendable {
    let originalInput: String
    let url: URL
    let platform: VideoPlatform
    let kind: VideoURLKind
    let isPlaylistHint: Bool

    var host: String { url.host?.lowercased() ?? "" }
}

/// Optional clip section ("download only a segment") parsed from user input like `1:23` to `4:56`.
nonisolated struct VideoClipRange: Equatable, Codable, Sendable {
    let startSeconds: Double?
    let endSeconds: Double?

    var isEmpty: Bool { startSeconds == nil && endSeconds == nil }

    /// Formats the range for `yt-dlp --download-sections`.
    var ytDlpSectionArgument: String? {
        guard !isEmpty else { return nil }
        let start = startSeconds.map(Self.formatSecondsForArg) ?? "0"
        let end = endSeconds.map(Self.formatSecondsForArg) ?? "inf"
        return "*\(start)-\(end)"
    }

    /// Filename-safe compact suffix, e.g. `1.23-4.56`.
    var filenameSuffix: String? {
        guard !isEmpty else { return nil }
        let start = startSeconds.map(Self.formatSecondsForFilename) ?? "0.00"
        let end = endSeconds.map(Self.formatSecondsForFilename) ?? "end"
        return "\(start)-\(end)"
    }

    static func parse(startRaw: String, endRaw: String) -> Result<VideoClipRange?, VideoClipParseError> {
        let trimmedStart = startRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEnd = endRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedStart.isEmpty && trimmedEnd.isEmpty {
            return .success(nil)
        }
        let start: Double?
        if trimmedStart.isEmpty {
            start = nil
        } else {
            guard let parsed = parseTimestamp(trimmedStart) else { return .failure(.invalidStart) }
            start = parsed
        }
        let end: Double?
        if trimmedEnd.isEmpty {
            end = nil
        } else {
            guard let parsed = parseTimestamp(trimmedEnd) else { return .failure(.invalidEnd) }
            end = parsed
        }
        if let s = start, let e = end, e <= s {
            return .failure(.endBeforeStart)
        }
        return .success(VideoClipRange(startSeconds: start, endSeconds: end))
    }

    /// Parses `SS`, `MM:SS`, `HH:MM:SS` (with optional decimal seconds) into seconds.
    static func parseTimestamp(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ":", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var values: [Double] = []
        values.reserveCapacity(parts.count)
        for (index, part) in parts.enumerated() {
            let segment = String(part)
            guard !segment.isEmpty, let number = Double(segment), number.isFinite, number >= 0 else { return nil }
            if index > 0 && number >= 60 { return nil }
            values.append(number)
        }
        switch values.count {
        case 1: return values[0]
        case 2: return values[0] * 60 + values[1]
        case 3: return values[0] * 3600 + values[1] * 60 + values[2]
        default: return nil
        }
    }

    private static func formatSecondsForArg(_ seconds: Double) -> String {
        let rounded = (seconds * 1000).rounded() / 1000
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(rounded))
        }
        return String(format: "%.3f", rounded)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }

    private static func formatSecondsForFilename(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d.%02d.%02d", hours, minutes, secs)
        }
        return String(format: "%d.%02d", minutes, secs)
    }
}

nonisolated enum VideoClipParseError: Error, Equatable, Sendable {
    case invalidStart
    case invalidEnd
    case endBeforeStart

    var localizedMessage: String {
        switch self {
        case .invalidStart: L10n.string("Invalid start time. Use seconds or MM:SS (e.g. 0:45).")
        case .invalidEnd: L10n.string("Invalid end time. Use seconds or MM:SS (e.g. 2:30).")
        case .endBeforeStart: L10n.string("End time must be after start time.")
        }
    }
}

/// Pure URL extraction, redirect unwrapping, canonicalization, and media detection.
nonisolated enum VideoDownloadURL {
    private static let directMediaExtensions: Set<String> = [
        "mp4", "m4v", "mov", "webm", "mkv", "avi", "flv", "ts", "ogv",
        "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus"
    ]

    private static let hlsExtensions: Set<String> = ["m3u8", "m3u"]

    /// Extracts an `http`/`https` URL from free-form pasted text (such as share sheets from X,
    /// Xiaohongshu, Bilibili, or Douyin), unwraps redirect wrappers, and normalizes known site forms.
    static func canonicalize(_ raw: String) -> CanonicalVideoURL? {
        guard let extracted = extractFirstHTTPURL(from: raw) else { return nil }
        var current = extracted

        // Unwrap up to 3 layers of redirect wrappers.
        for _ in 0..<3 {
            guard let unwrapped = unwrapRedirect(current) else { break }
            if unwrapped == current { break }
            current = unwrapped
        }

        // Normalize well-known site link variants.
        current = rewriteKnownSites(current)

        guard let scheme = current.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = current.host?.lowercased(), !host.isEmpty else {
            return nil
        }

        let kind = classifyKind(current)
        let platform = classifyPlatform(current, kind: kind)
        let isPlaylist = detectPlaylistHint(current, platform: platform)

        return CanonicalVideoURL(
            originalInput: raw,
            url: current,
            platform: platform,
            kind: kind,
            isPlaylistHint: isPlaylist
        )
    }

    /// Heuristic for whether a URL (e.g. from the active tab or clipboard) is likely a downloadable media page.
    static func looksLikeMediaURL(_ url: URL) -> Bool {
        guard let canonical = canonicalize(url.absoluteString) else { return false }
        return canonical.platform != .generic || canonical.kind != .webpage
    }

    static func extractFirstHTTPURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'"))
        guard !trimmed.isEmpty else { return nil }

        // Direct parse when input has no whitespace.
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil {
            if let direct = URL(string: trimmed),
               let scheme = direct.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               let host = direct.host, !host.isEmpty {
                return direct
            }
            // Allow bare domain links like "x.com/user/status/123" or "youtu.be/abc".
            if !trimmed.contains("://"), trimmed.contains("."), !trimmed.hasPrefix("/") {
                if let prefixed = URL(string: "https://" + trimmed),
                   let host = prefixed.host, host.contains(".") {
                    return prefixed
                }
            }
        }

        // Scan embedded http(s):// links from share copy-paste text.
        if let range = trimmed.range(of: #"https?://[^\s<>\"'）】\]，。；！]+"#, options: .regularExpression) {
            var token = String(trimmed[range])
            while let last = token.last, ".,);!?'\"".contains(last) {
                if last == ")" && token.filter({ $0 == "(" }).count >= token.filter({ $0 == ")" }).count {
                    break
                }
                token.removeLast()
            }
            if let url = URL(string: token), let host = url.host, !host.isEmpty {
                return url
            }
        }
        return nil
    }

    private static func unwrapRedirect(_ url: URL) -> URL? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased() else { return nil }
        let path = components.path.lowercased()
        let queryItems = components.queryItems ?? []

        func queryValue(_ names: [String]) -> URL? {
            for name in names {
                if let raw = queryItems.first(where: { $0.name.lowercased() == name })?.value,
                   let target = URL(string: raw),
                   let scheme = target.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    return target
                }
            }
            return nil
        }

        if (host == "youtube.com" || host.hasSuffix(".youtube.com")) && path == "/redirect" {
            return queryValue(["q"])
        }
        if (host.hasPrefix("google.") || host.contains(".google.")) && path == "/url" {
            return queryValue(["q", "url"])
        }
        if host == "l.facebook.com" || host == "lm.facebook.com", path == "/l.php" {
            return queryValue(["u"])
        }
        if host == "l.instagram.com" {
            return queryValue(["u"])
        }
        if host == "out.reddit.com" {
            return queryValue(["url"])
        }
        if host == "steamcommunity.com" && path.hasPrefix("/linkfilter") {
            return queryValue(["url", "u"])
        }
        if host == "t.umblr.com" && path == "/redirect" {
            return queryValue(["z"])
        }
        return nil
    }

    private static func rewriteKnownSites(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased() else { return url }

        // Bilibili locale prefix: /zh-Hans/video/BV... -> /video/BV...
        if host == "bilibili.com" || host.hasSuffix(".bilibili.com") {
            let pattern = #"^/[a-zA-Z]{2}(?:-[a-zA-Z0-9]+)?(/video/.*)$"#
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: components.path, range: NSRange(components.path.startIndex..., in: components.path)),
               let range = Range(match.range(at: 1), in: components.path) {
                components.path = String(components.path[range])
                return components.url ?? url
            }
        }

        // RedNote -> Xiaohongshu canonical host.
        if host == "rednote.com" || host.hasSuffix(".rednote.com") {
            if components.path.hasPrefix("/explore/") || components.path.hasPrefix("/discovery/item/") {
                components.host = "www.xiaohongshu.com"
                return components.url ?? url
            }
        }

        // fxtwitter / vxtwitter / fixupx / fixvx -> x.com so yt-dlp hits the canonical extractor cleanly.
        if ["fxtwitter.com", "www.fxtwitter.com", "vxtwitter.com", "www.vxtwitter.com",
            "fixupx.com", "www.fixupx.com", "fixvx.com", "www.fixvx.com"].contains(host) {
            components.host = "x.com"
            return components.url ?? url
        }

        // Dropbox share links: ?dl=0 -> ?dl=1.
        if host == "dropbox.com" || host.hasSuffix(".dropbox.com") {
            var items = components.queryItems ?? []
            if let index = items.firstIndex(where: { $0.name == "dl" && $0.value == "0" }) {
                items[index].value = "1"
                components.queryItems = items
                return components.url ?? url
            }
        }

        // Wikimedia Commons file page -> Special:FilePath direct download.
        if host == "commons.wikimedia.org", components.path.hasPrefix("/wiki/File:") {
            let fileName = String(components.path.dropFirst("/wiki/File:".count))
            components.path = "/wiki/Special:FilePath/" + fileName
            return components.url ?? url
        }

        return url
    }

    private static func classifyKind(_ url: URL) -> VideoURLKind {
        let ext = url.pathExtension.lowercased()
        if hlsExtensions.contains(ext) { return .hls }
        if directMediaExtensions.contains(ext) { return .directMedia }
        return .webpage
    }

    private static func classifyPlatform(_ url: URL, kind: VideoURLKind) -> VideoPlatform {
        if kind == .hls { return .hls }
        if kind == .directMedia { return .directMedia }
        let host = url.host?.lowercased() ?? ""
        func matches(_ domain: String) -> Bool {
            host == domain || host.hasSuffix("." + domain)
        }
        if matches("youtube.com") || matches("youtu.be") { return .youtube }
        if matches("x.com") || matches("twitter.com") || matches("t.co") { return .twitter }
        if matches("bilibili.com") || matches("b23.tv") { return .bilibili }
        if matches("tiktok.com") { return .tiktok }
        if matches("douyin.com") || matches("iesdouyin.com") { return .douyin }
        if matches("instagram.com") { return .instagram }
        if matches("xiaohongshu.com") || matches("xhslink.com") || matches("rednote.com") { return .xiaohongshu }
        if matches("vimeo.com") { return .vimeo }
        if matches("twitch.tv") { return .twitch }
        if matches("reddit.com") || matches("redd.it") { return .reddit }
        if matches("facebook.com") || matches("fb.watch") { return .facebook }
        return .generic
    }

    private static func detectPlaylistHint(_ url: URL, platform: VideoPlatform) -> Bool {
        let path = url.path.lowercased()
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch platform {
        case .youtube:
            if path.hasPrefix("/playlist") { return true }
            if let list = queryItems.first(where: { $0.name == "list" })?.value, !list.isEmpty {
                // Watch URLs with a playlist parameter can be probed as single video first unless explicit /playlist.
                return path == "/playlist"
            }
            return false
        case .bilibili:
            return path.contains("/medialist/") || path.contains("/lists/")
        default:
            return path.contains("/playlist/") || path.contains("/sets/")
        }
    }

    /// Best-effort registrable domain extraction for generic site cookie scoping.
    static func registrableDomain(for host: String) -> String {
        let cleaned = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let labels = cleaned.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return cleaned }
        let multiPartTLDs: Set<String> = ["co.uk", "org.uk", "ac.uk", "com.cn", "net.cn", "org.cn",
                                          "com.au", "co.jp", "ne.jp", "or.jp", "co.kr", "com.tw", "com.hk", "com.br"]
        let lastTwo = labels.suffix(2).joined(separator: ".")
        if labels.count >= 3 && multiPartTLDs.contains(lastTwo) {
            return labels.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    /// Clamps a string to at most `maxBytes` UTF-8 bytes without splitting multi-byte scalars.
    static func utf8Clamped(_ text: String, maxBytes: Int = 150) -> String {
        guard maxBytes > 0 else { return "" }
        if text.utf8.count <= maxBytes { return text }
        var result = ""
        var byteCount = 0
        for scalar in text.unicodeScalars {
            let scalarBytes = scalar.utf8.count
            if byteCount + scalarBytes > maxBytes { break }
            result.unicodeScalars.append(scalar)
            byteCount += scalarBytes
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Formats duration seconds cleanly as `M:SS` or `H:MM:SS`.
    static func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
