import CFNetwork
import CryptoKit
import Darwin
import Foundation

nonisolated struct VideoToolBinary: Equatable, Sendable {
    let url: URL
    let version: String?
    let isManaged: Bool
}

nonisolated enum VideoJSRuntimeKind: String, Equatable, Sendable {
    case deno
    case node
    case bun
}

nonisolated struct VideoJSRuntimeBinary: Equatable, Sendable {
    let kind: VideoJSRuntimeKind
    let url: URL
    let version: String?
    let isManaged: Bool

    /// Value passed to `yt-dlp --js-runtimes`.
    var ytDlpArgument: String { "\(kind.rawValue):\(url.path)" }
}

nonisolated struct VideoToolchainStatus: Equatable, Sendable {
    let ytDlp: VideoToolBinary?
    let ffmpeg: VideoToolBinary?
    let ffprobe: VideoToolBinary?
    let jsRuntime: VideoJSRuntimeBinary?

    static let empty = VideoToolchainStatus(ytDlp: nil, ffmpeg: nil, ffprobe: nil, jsRuntime: nil)

    var isReady: Bool { ytDlp != nil }
    var hasRemuxer: Bool { ffmpeg != nil }
    var hasJSRuntime: Bool { jsRuntime != nil }
}

nonisolated struct VideoProxyConfig: Equatable, Sendable {
    let proxyURL: String?
    let environment: [String: String]

    /// Masks any proxy URL before showing diagnostic logs in the UI.
    func redact(_ text: String) -> String {
        guard let proxyURL, !proxyURL.isEmpty else { return text }
        return text.replacingOccurrences(of: proxyURL, with: "<proxy>")
    }
}

/// Discovers local media tools, resolves macOS system proxies, and performs SHA-256 verified
/// one-click installation/updates of official `yt-dlp_macos` (directory bundle) + `deno` JS runtime.
nonisolated enum VideoDownloadToolchain {
    static var managedRootDirectory: URL {
        BrowserRuntimePaths.current.directory.appendingPathComponent("MediaTools", isDirectory: true)
    }

    /// Bundled standalone tools shipped inside `Nous Browser.app/Contents/Helpers/MediaTools/`.
    static var bundledRootDirectory: URL? {
        let helpersDir = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/MediaTools", isDirectory: true)
        if FileManager.default.fileExists(atPath: helpersDir.path) {
            return helpersDir
        }
        return nil
    }

    /// Bundled verified `yt-dlp_macos.zip` archive shipped in `Contents/Resources/MediaTools/`
    /// so `yt-dlp` activates offline in under a second while keeping strict macOS codesign valid.
    static var bundledResourcesDirectory: URL? {
        guard let resourceDir = Bundle.main.resourceURL?.appendingPathComponent("MediaTools", isDirectory: true),
              FileManager.default.fileExists(atPath: resourceDir.path) else {
            return nil
        }
        return resourceDir
    }

    static func hasBundledYtDlpArchive(in resourcesRoot: URL? = bundledResourcesDirectory) -> Bool {
        guard let zip = resourcesRoot?.appendingPathComponent("yt-dlp_macos.zip") else { return false }
        return FileManager.default.fileExists(atPath: zip.path)
    }

    static var managedYtDlpCurrentDirectory: URL {
        managedRootDirectory.appendingPathComponent("yt-dlp/current", isDirectory: true)
    }

    static var managedDenoCurrentDirectory: URL {
        managedRootDirectory.appendingPathComponent("deno/current", isDirectory: true)
    }

    static var managedFfmpegCurrentDirectory: URL {
        managedRootDirectory.appendingPathComponent("ffmpeg/current", isDirectory: true)
    }

    /// Fast synchronous existence check (no subprocess spawning) so the UI renders ready immediately
    /// on first frame when bundled or managed tools are already present.
    static func discoverQuickPresence(
        managedRoot: URL = managedRootDirectory,
        bundledRoot: URL? = bundledRootDirectory
    ) -> VideoToolchainStatus {
        let ytDlpURL = firstExistingExecutable([
            managedRoot.appendingPathComponent("yt-dlp/current/yt-dlp_macos"),
            managedRoot.appendingPathComponent("yt-dlp/current/yt-dlp"),
            bundledRoot?.appendingPathComponent("yt-dlp/yt-dlp_macos"),
            bundledRoot?.appendingPathComponent("yt-dlp/yt-dlp")
        ])
        let ffmpegURL = firstExistingExecutable([
            managedRoot.appendingPathComponent("ffmpeg/current/ffmpeg"),
            bundledRoot?.appendingPathComponent("ffmpeg/ffmpeg")
        ])
        let ffprobeURL = firstExistingExecutable([
            managedRoot.appendingPathComponent("ffmpeg/current/ffprobe"),
            bundledRoot?.appendingPathComponent("ffmpeg/ffprobe")
        ])
        let denoURL = firstExistingExecutable([
            managedRoot.appendingPathComponent("deno/current/deno"),
            bundledRoot?.appendingPathComponent("deno/deno")
        ])
        return VideoToolchainStatus(
            ytDlp: ytDlpURL.map { VideoToolBinary(url: $0, version: nil, isManaged: true) },
            ffmpeg: ffmpegURL.map { VideoToolBinary(url: $0, version: nil, isManaged: true) },
            ffprobe: ffprobeURL.map { VideoToolBinary(url: $0, version: nil, isManaged: true) },
            jsRuntime: denoURL.map { VideoJSRuntimeBinary(kind: .deno, url: $0, version: nil, isManaged: true) }
        )
    }

    /// Scans managed updates, app-bundled MediaTools (auto-extracting the bundled yt-dlp archive offline
    /// on first run), Homebrew, MacPorts, user local bins, and nvm/volta/fnm paths.
    static func discover(
        managedRoot: URL = managedRootDirectory,
        bundledRoot: URL? = bundledRootDirectory,
        bundledResourcesRoot: URL? = bundledResourcesDirectory
    ) async -> VideoToolchainStatus {
        await Task.detached(priority: .utility) {
            discoverSync(
                managedRoot: managedRoot,
                bundledRoot: bundledRoot,
                bundledResourcesRoot: bundledResourcesRoot
            )
        }.value
    }

    static func discoverSync(
        managedRoot: URL = managedRootDirectory,
        bundledRoot: URL? = bundledRootDirectory,
        bundledResourcesRoot: URL? = bundledResourcesDirectory
    ) -> VideoToolchainStatus {
        extractBundledArchivesIfNeeded(managedRoot: managedRoot, bundledResourcesRoot: bundledResourcesRoot)
        let ytDlp = findYtDlp(managedRoot: managedRoot, bundledRoot: bundledRoot)
        let bundledFFmpegDir = bundledRoot?.appendingPathComponent("ffmpeg", isDirectory: true)
        let ffmpeg = findBinary(
            names: ["ffmpeg"],
            managedDirectory: managedRoot.appendingPathComponent("ffmpeg/current", isDirectory: true),
            bundledDirectory: bundledFFmpegDir,
            extraDirectories: []
        )
        let ffprobe = findBinary(
            names: ["ffprobe"],
            managedDirectory: managedRoot.appendingPathComponent("ffmpeg/current", isDirectory: true),
            bundledDirectory: bundledFFmpegDir,
            extraDirectories: ffmpeg.map { [$0.url.deletingLastPathComponent()] } ?? []
        )
        let jsRuntime = findJSRuntime(managedRoot: managedRoot, bundledRoot: bundledRoot)
        return VideoToolchainStatus(ytDlp: ytDlp, ffmpeg: ffmpeg, ffprobe: ffprobe, jsRuntime: jsRuntime)
    }

    /// Unpacks app-bundled verified tool archives (`yt-dlp_macos.zip`, `deno.zip`, `ffmpeg.zip`,
    /// `ffprobe.zip`) offline into `managedRoot` on first use or when the app ships a newer `yt-dlp`.
    private static func extractBundledArchivesIfNeeded(managedRoot: URL, bundledResourcesRoot: URL?) {
        guard let resourcesRoot = bundledResourcesRoot else { return }
        extractBundledYtDlpIfNeeded(managedRoot: managedRoot, resourcesRoot: resourcesRoot)
        extractBundledSingleBinaryArchiveIfNeeded(
            archiveURL: resourcesRoot.appendingPathComponent("deno.zip"),
            executableName: "deno",
            targetCurrentDirectory: managedRoot.appendingPathComponent("deno/current", isDirectory: true)
        )
        extractBundledFFmpegArchivesIfNeeded(managedRoot: managedRoot, resourcesRoot: resourcesRoot)
    }

    private static func extractBundledYtDlpIfNeeded(managedRoot: URL, resourcesRoot: URL) {
        let archiveURL = resourcesRoot.appendingPathComponent("yt-dlp_macos.zip")
        let fm = FileManager.default
        guard fm.fileExists(atPath: archiveURL.path) else { return }

        let managedCurrent = managedRoot.appendingPathComponent("yt-dlp/current", isDirectory: true)
        let managedBinary = managedCurrent.appendingPathComponent("yt-dlp_macos")
        let bundledVersion = (try? String(contentsOf: resourcesRoot.appendingPathComponent("yt-dlp.version"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if isExecutable(managedBinary) {
            guard let bundledVersion, !bundledVersion.isEmpty,
                  let existingVersion = probeVersion(managedBinary, args: ["--version"]),
                  bundledVersion.compare(existingVersion, options: .numeric) == .orderedDescending else {
                return
            }
        }

        let stagingRoot = managedRoot.appendingPathComponent("yt-dlp/.bundled-staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: stagingRoot) }
            let unpackedDir = stagingRoot.appendingPathComponent("unpacked", isDirectory: true)
            try fm.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
            try extractZip(archiveURL, to: unpackedDir)
            let payloadDir = locatePayloadDirectory(in: unpackedDir, executableName: "yt-dlp_macos") ?? unpackedDir
            let binaryURL = payloadDir.appendingPathComponent("yt-dlp_macos")
            guard fm.fileExists(atPath: binaryURL.path) else { return }
            try makeExecutableAndClearQuarantine(directory: payloadDir, binary: binaryURL)
            try activateManagedTool(payloadDirectory: payloadDir, targetCurrentDirectory: managedCurrent)
        } catch {}
    }

    private static func extractBundledSingleBinaryArchiveIfNeeded(
        archiveURL: URL,
        executableName: String,
        targetCurrentDirectory: URL
    ) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: archiveURL.path) else { return }
        if isExecutable(targetCurrentDirectory.appendingPathComponent(executableName)) { return }

        let parent = targetCurrentDirectory.deletingLastPathComponent()
        let stagingRoot = parent.appendingPathComponent(".bundled-staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: stagingRoot) }
            let unpackedDir = stagingRoot.appendingPathComponent("unpacked", isDirectory: true)
            try fm.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
            try extractZip(archiveURL, to: unpackedDir)
            let payloadDir = locatePayloadDirectory(in: unpackedDir, executableName: executableName) ?? unpackedDir
            let binaryURL = payloadDir.appendingPathComponent(executableName)
            guard fm.fileExists(atPath: binaryURL.path) else { return }
            try makeExecutableAndClearQuarantine(directory: payloadDir, binary: binaryURL)
            try activateManagedTool(payloadDirectory: payloadDir, targetCurrentDirectory: targetCurrentDirectory)
        } catch {}
    }

    private static func extractBundledFFmpegArchivesIfNeeded(managedRoot: URL, resourcesRoot: URL) {
        let fm = FileManager.default
        let targetDir = managedRoot.appendingPathComponent("ffmpeg/current", isDirectory: true)
        let ffmpegZip = resourcesRoot.appendingPathComponent("ffmpeg.zip")
        let ffprobeZip = resourcesRoot.appendingPathComponent("ffprobe.zip")
        let needFFmpeg = fm.fileExists(atPath: ffmpegZip.path) && !isExecutable(targetDir.appendingPathComponent("ffmpeg"))
        let needFFprobe = fm.fileExists(atPath: ffprobeZip.path) && !isExecutable(targetDir.appendingPathComponent("ffprobe"))
        guard needFFmpeg || needFFprobe else { return }

        let stagingRoot = managedRoot.appendingPathComponent("ffmpeg/.bundled-staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: stagingRoot) }
            for (needed, zipURL, name) in [(needFFmpeg, ffmpegZip, "ffmpeg"), (needFFprobe, ffprobeZip, "ffprobe")] where needed {
                let unpacked = stagingRoot.appendingPathComponent(name, isDirectory: true)
                try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
                try extractZip(zipURL, to: unpacked)
                let payloadDir = locatePayloadDirectory(in: unpacked, executableName: name) ?? unpacked
                let src = payloadDir.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }
                try makeExecutableAndClearQuarantine(directory: payloadDir, binary: src)
                let dst = targetDir.appendingPathComponent(name)
                try? fm.removeItem(at: dst)
                try fm.moveItem(at: src, to: dst)
            }
        } catch {}
    }

    private static func firstExistingExecutable(_ candidates: [URL?]) -> URL? {
        for case let candidate? in candidates where isExecutable(candidate) {
            return candidate
        }
        return nil
    }

    private static func findYtDlp(managedRoot: URL, bundledRoot: URL?) -> VideoToolBinary? {
        let managedDir = managedRoot.appendingPathComponent("yt-dlp/current", isDirectory: true)
        let managedCandidate = firstExistingExecutable([
            managedDir.appendingPathComponent("yt-dlp_macos"),
            managedDir.appendingPathComponent("yt-dlp")
        ]).map { VideoToolBinary(url: $0, version: probeVersion($0, args: ["--version"]), isManaged: true) }

        let bundledCandidate = firstExistingExecutable([
            bundledRoot?.appendingPathComponent("yt-dlp/yt-dlp_macos"),
            bundledRoot?.appendingPathComponent("yt-dlp/yt-dlp")
        ]).map { VideoToolBinary(url: $0, version: probeVersion($0, args: ["--version"]), isManaged: true) }

        // Prefer whichever of managed update vs app-bundled yt-dlp has the newer version (YYYY.MM.DD).
        if let managed = managedCandidate, let bundled = bundledCandidate {
            if let bv = bundled.version, let mv = managed.version,
               bv.compare(mv, options: .numeric) == .orderedDescending {
                return bundled
            }
            return managed
        }
        if let managed = managedCandidate { return managed }
        if let bundled = bundledCandidate { return bundled }

        if let system = findBinary(names: ["yt-dlp", "yt-dlp_macos"], managedDirectory: nil, bundledDirectory: nil, extraDirectories: []) {
            return VideoToolBinary(
                url: system.url,
                version: probeVersion(system.url, args: ["--version"]),
                isManaged: false
            )
        }
        return nil
    }

    private static func findJSRuntime(managedRoot: URL, bundledRoot: URL?) -> VideoJSRuntimeBinary? {
        // Prefer deno (yt-dlp's first-class runtime), then node, then bun.
        let denoManaged = managedRoot.appendingPathComponent("deno/current", isDirectory: true)
        let denoBundled = bundledRoot?.appendingPathComponent("deno", isDirectory: true)
        if let deno = findBinary(names: ["deno"], managedDirectory: denoManaged, bundledDirectory: denoBundled, extraDirectories: denoExtraDirs()) {
            return VideoJSRuntimeBinary(
                kind: .deno,
                url: deno.url,
                version: probeVersion(deno.url, args: ["--version"]),
                isManaged: deno.isManaged
            )
        }
        if let node = findBinary(names: ["node"], managedDirectory: nil, bundledDirectory: nil, extraDirectories: nodeExtraDirs()) {
            return VideoJSRuntimeBinary(
                kind: .node,
                url: node.url,
                version: probeVersion(node.url, args: ["--version"]),
                isManaged: false
            )
        }
        if let bun = findBinary(names: ["bun"], managedDirectory: nil, bundledDirectory: nil, extraDirectories: bunExtraDirs()) {
            return VideoJSRuntimeBinary(
                kind: .bun,
                url: bun.url,
                version: probeVersion(bun.url, args: ["--version"]),
                isManaged: false
            )
        }
        return nil
    }

    private static func findBinary(
        names: [String],
        managedDirectory: URL?,
        bundledDirectory: URL?,
        extraDirectories: [URL]
    ) -> VideoToolBinary? {
        if let managedDirectory {
            for name in names {
                let candidate = managedDirectory.appendingPathComponent(name)
                if isExecutable(candidate) {
                    return VideoToolBinary(url: candidate, version: nil, isManaged: true)
                }
            }
        }
        if let bundledDirectory {
            for name in names {
                let candidate = bundledDirectory.appendingPathComponent(name)
                if isExecutable(candidate) {
                    return VideoToolBinary(url: candidate, version: nil, isManaged: true)
                }
            }
        }
        for directory in searchDirectories(extra: extraDirectories) {
            for name in names {
                let candidate = directory.appendingPathComponent(name)
                if isExecutable(candidate) {
                    return VideoToolBinary(url: candidate, version: nil, isManaged: false)
                }
            }
        }
        return nil
    }

    private static func searchDirectories(extra: [URL]) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var dirs: [URL] = extra
        dirs += [
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
            URL(fileURLWithPath: "/opt/local/bin", isDirectory: true),
            home.appendingPathComponent(".local/bin", isDirectory: true),
            home.appendingPathComponent(".deno/bin", isDirectory: true),
            home.appendingPathComponent(".bun/bin", isDirectory: true),
        ]
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for entry in pathEnv.split(separator: ":") where !entry.isEmpty {
                dirs.append(URL(fileURLWithPath: String(entry), isDirectory: true))
            }
        }
        var seen = Set<String>()
        return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func denoExtraDirs() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".deno/bin", isDirectory: true)]
    }

    private static func bunExtraDirs() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".bun/bin", isDirectory: true)]
    }

    private static func nodeExtraDirs() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var dirs: [URL] = [
            home.appendingPathComponent(".volta/bin", isDirectory: true),
            home.appendingPathComponent(".fnm/current/bin", isDirectory: true),
            home.appendingPathComponent(".asdf/shims", isDirectory: true),
            home.appendingPathComponent(".mise/shims", isDirectory: true)
        ]
        // Discover nvm node installations, newest version first.
        let nvmRoot = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: nvmRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            let sorted = entries.sorted { lhs, rhs in
                lhs.lastPathComponent.compare(rhs.lastPathComponent, options: .numeric) == .orderedDescending
            }
            for entry in sorted {
                dirs.append(entry.appendingPathComponent("bin", isDirectory: true))
            }
        }
        return dirs
    }

    static func isExecutable(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: url.path)
    }

    private static func probeVersion(_ binary: URL, args: [String]) -> String? {
        let process = Process()
        process.executableURL = binary
        process.arguments = args
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        var env = ProcessInfo.processInfo.environment
        env["SSL_CERT_FILE"] = "/etc/ssl/cert.pem"
        process.environment = env
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            let line = String(data: data, encoding: .utf8)?
                .split(whereSeparator: \.isNewline)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return line?.isEmpty == false ? line : nil
        } catch {
            return nil
        }
    }

    // MARK: - Subprocess Environment & macOS System Proxy

    static func buildSubprocessEnvironment(
        for targetURL: URL?,
        toolchain: VideoToolchainStatus
    ) -> (environment: [String: String], proxy: VideoProxyConfig) {
        var env = ProcessInfo.processInfo.environment
        env["SSL_CERT_FILE"] = "/etc/ssl/cert.pem"
        env["PYTHONUTF8"] = "1"
        env["LC_ALL"] = env["LC_ALL"] ?? "en_US.UTF-8"

        // Ensure ffmpeg, ffprobe, and JS runtime directories are visible in PATH even when launched from Finder.
        var pathParts: [String] = []
        for toolDir in [
            toolchain.ytDlp?.url.deletingLastPathComponent().path,
            toolchain.ffmpeg?.url.deletingLastPathComponent().path,
            toolchain.jsRuntime?.url.deletingLastPathComponent().path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ].compactMap({ $0 }) {
            if !pathParts.contains(toolDir) { pathParts.append(toolDir) }
        }
        if let existing = env["PATH"], !existing.isEmpty {
            for part in existing.split(separator: ":").map(String.init) where !part.isEmpty && !pathParts.contains(part) {
                pathParts.append(part)
            }
        }
        env["PATH"] = pathParts.joined(separator: ":")

        let proxy = resolveSystemProxy(for: targetURL)
        for (key, value) in proxy.environment {
            env[key] = value
        }
        return (env, proxy)
    }

    /// Reads active macOS system proxy settings and resolves the proxy URL for `targetURL`,
    /// honoring `ExceptionsList` bypass rules.
    static func resolveSystemProxy(
        for targetURL: URL?,
        systemSettings: [String: Any]? = nil
    ) -> VideoProxyConfig {
        let settings: [String: Any]
        if let systemSettings {
            settings = systemSettings
        } else if let copied = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
            settings = copied
        } else {
            return VideoProxyConfig(proxyURL: nil, environment: [:])
        }

        if let host = targetURL?.host?.lowercased(),
           let exceptions = settings[kCFNetworkProxiesExceptionsList as String] as? [String],
           matchesProxyException(host: host, exceptions: exceptions) {
            return VideoProxyConfig(proxyURL: nil, environment: [:])
        }

        func intFlag(_ key: String) -> Bool {
            (settings[key] as? NSNumber)?.intValue == 1
        }
        func endpoint(hostKey: String, portKey: String, scheme: String) -> String? {
            guard let host = (settings[hostKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !host.isEmpty else { return nil }
            let port = (settings[portKey] as? NSNumber)?.intValue ?? 0
            return port > 0 ? "\(scheme)://\(host):\(port)" : "\(scheme)://\(host)"
        }

        let isHTTPS = targetURL?.scheme?.lowercased() != "http"
        var chosen: String?
        if isHTTPS, intFlag(kCFNetworkProxiesHTTPSEnable as String) {
            chosen = endpoint(
                hostKey: kCFNetworkProxiesHTTPSProxy as String,
                portKey: kCFNetworkProxiesHTTPSPort as String,
                scheme: "http"
            )
        }
        if chosen == nil, intFlag(kCFNetworkProxiesHTTPEnable as String) {
            chosen = endpoint(
                hostKey: kCFNetworkProxiesHTTPProxy as String,
                portKey: kCFNetworkProxiesHTTPPort as String,
                scheme: "http"
            )
        }
        if chosen == nil, intFlag(kCFNetworkProxiesSOCKSEnable as String) {
            chosen = endpoint(
                hostKey: kCFNetworkProxiesSOCKSProxy as String,
                portKey: kCFNetworkProxiesSOCKSPort as String,
                scheme: "socks5h"
            )
        }

        guard let proxyURL = chosen else {
            return VideoProxyConfig(proxyURL: nil, environment: [:])
        }

        var proxyEnv: [String: String] = [
            "HTTP_PROXY": proxyURL,
            "HTTPS_PROXY": proxyURL,
            "http_proxy": proxyURL,
            "https_proxy": proxyURL,
            "ALL_PROXY": proxyURL,
            "all_proxy": proxyURL
        ]
        if let exceptions = settings[kCFNetworkProxiesExceptionsList as String] as? [String], !exceptions.isEmpty {
            let cleaned = exceptions.map { $0.replacingOccurrences(of: "*.", with: ".") }
            proxyEnv["NO_PROXY"] = cleaned.joined(separator: ",")
            proxyEnv["no_proxy"] = cleaned.joined(separator: ",")
        }
        return VideoProxyConfig(proxyURL: proxyURL, environment: proxyEnv)
    }

    static func matchesProxyException(host: String, exceptions: [String]) -> Bool {
        let lowerHost = host.lowercased()
        for raw in exceptions {
            let pattern = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !pattern.isEmpty else { continue }
            if pattern == lowerHost { return true }
            if pattern.hasPrefix("*.") {
                let suffix = String(pattern.dropFirst(1)) // ".local"
                if lowerHost.hasSuffix(suffix) { return true }
            } else if pattern.hasPrefix(".") {
                if lowerHost.hasSuffix(pattern) { return true }
            }
        }
        return false
    }

    // MARK: - SHA-256 Verified One-Click Engine Install / Update

    enum InstallError: Error, LocalizedError, Sendable {
        case releaseLookupFailed(String)
        case assetMissing(String)
        case checksumMissing(String)
        case checksumMismatch(expected: String, actual: String)
        case extractionFailed(String)
        case selfCheckFailed(String)

        var errorDescription: String? {
            switch self {
            case .releaseLookupFailed(let detail):
                L10n.format("Could not check latest download engine release: %@", detail)
            case .assetMissing(let name):
                L10n.format("Release package %@ was not found.", name)
            case .checksumMissing(let name):
                L10n.format("Verification checksum for %@ was not found.", name)
            case .checksumMismatch:
                L10n.string("Downloaded engine failed SHA-256 integrity verification and was discarded.")
            case .extractionFailed(let detail):
                L10n.format("Could not unpack download engine: %@", detail)
            case .selfCheckFailed(let detail):
                L10n.format("Downloaded engine failed startup self-check: %@", detail)
            }
        }
    }

    /// Direct GitHub Releases download endpoints (no GitHub REST API calls, avoiding anonymous HTTP 403 rate limits).
    static let ytDlpLatestBaseURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download")!
    static let denoLatestBaseURL = URL(string: "https://github.com/denoland/deno/releases/latest/download")!

    /// Downloads, SHA-256 verifies, unpacks, and activates official `yt-dlp_macos.zip` (directory bundle).
    /// Also installs official `deno` JS runtime if no JS runtime (`deno`/`node`/`bun`) exists on this Mac.
    static func installOrUpdateEngine(
        managedRoot: URL = managedRootDirectory,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws -> VideoToolchainStatus {
        progress(0.05, L10n.string("Checking latest yt-dlp release…"))
        try await installYtDlp(managedRoot: managedRoot) { fraction, text in
            progress(0.05 + fraction * 0.70, text)
        }

        let intermediate = discoverSync(managedRoot: managedRoot)
        if intermediate.jsRuntime == nil {
            progress(0.78, L10n.string("Installing Deno JavaScript runtime for YouTube…"))
            try? await installDeno(managedRoot: managedRoot) { fraction, text in
                progress(0.78 + fraction * 0.18, text)
            }
        }

        progress(0.98, L10n.string("Verifying media toolchain…"))
        let finalStatus = discoverSync(managedRoot: managedRoot)
        guard finalStatus.isReady else {
            throw InstallError.selfCheckFailed("yt-dlp_macos")
        }
        progress(1.0, L10n.string("Download engine ready"))
        return finalStatus
    }

    private static func installYtDlp(
        managedRoot: URL,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        let sumsURL = ytDlpLatestBaseURL.appendingPathComponent("SHA2-256SUMS")
        let zipURL = ytDlpLatestBaseURL.appendingPathComponent("yt-dlp_macos.zip")

        progress(0.10, L10n.format("Downloading yt-dlp %@ checksums…", "latest"))
        let sumsData = try await downloadData(from: sumsURL)
        guard let sumsText = String(data: sumsData, encoding: .utf8),
              let expectedHash = parseSHA256Checksum(from: sumsText, filename: "yt-dlp_macos.zip") else {
            throw InstallError.checksumMissing("yt-dlp_macos.zip")
        }

        let stagingRoot = managedRoot.appendingPathComponent("yt-dlp/.staging-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingRoot) }

        let zipFile = stagingRoot.appendingPathComponent("yt-dlp_macos.zip")
        try await downloadFile(from: zipURL, to: zipFile) { fraction in
            progress(0.15 + fraction * 0.65, L10n.format("Downloading yt-dlp %@…", "latest"))
        }

        progress(0.82, L10n.string("Verifying SHA-256 signature…"))
        let actualHash = try sha256Hex(of: zipFile)
        guard actualHash.lowercased() == expectedHash.lowercased() else {
            throw InstallError.checksumMismatch(expected: expectedHash, actual: actualHash)
        }

        progress(0.88, L10n.string("Unpacking yt-dlp bundle…"))
        let unpackedDir = stagingRoot.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
        try extractZip(zipFile, to: unpackedDir)

        // Locate the directory containing `yt-dlp_macos` (either root or one nested folder inside the zip).
        let payloadDir = locatePayloadDirectory(in: unpackedDir, executableName: "yt-dlp_macos") ?? unpackedDir
        let binaryURL = payloadDir.appendingPathComponent("yt-dlp_macos")
        guard fm.fileExists(atPath: binaryURL.path) else {
            throw InstallError.extractionFailed("yt-dlp_macos binary not found inside archive")
        }
        try makeExecutableAndClearQuarantine(directory: payloadDir, binary: binaryURL)

        progress(0.95, L10n.string("Running self-check…"))
        guard probeVersion(binaryURL, args: ["--version"]) != nil else {
            throw InstallError.selfCheckFailed("yt-dlp_macos --version failed")
        }

        try activateManagedTool(
            payloadDirectory: payloadDir,
            targetCurrentDirectory: managedRoot.appendingPathComponent("yt-dlp/current", isDirectory: true)
        )
    }

    private static func installDeno(
        managedRoot: URL,
        progress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        #if arch(arm64)
        let assetName = "deno-aarch64-apple-darwin.zip"
        #else
        let assetName = "deno-x86_64-apple-darwin.zip"
        #endif

        let zipURL = denoLatestBaseURL.appendingPathComponent(assetName)
        let checksumURL = denoLatestBaseURL.appendingPathComponent(assetName + ".sha256sum")

        var expectedHash: String?
        if let data = try? await downloadData(from: checksumURL),
           let text = String(data: data, encoding: .utf8) {
            expectedHash = parseSHA256Checksum(from: text, filename: assetName)
                ?? text.split(whereSeparator: \.isWhitespace).first.map(String.init)
        }

        let stagingRoot = managedRoot.appendingPathComponent("deno/.staging-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingRoot) }

        let zipFile = stagingRoot.appendingPathComponent(assetName)
        try await downloadFile(from: zipURL, to: zipFile) { fraction in
            progress(fraction * 0.75, L10n.format("Downloading Deno %@…", "latest"))
        }

        if let expectedHash, expectedHash.count == 64 {
            let actualHash = try sha256Hex(of: zipFile)
            guard actualHash.lowercased() == expectedHash.lowercased() else {
                throw InstallError.checksumMismatch(expected: expectedHash, actual: actualHash)
            }
        }

        let unpackedDir = stagingRoot.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpackedDir, withIntermediateDirectories: true)
        try extractZip(zipFile, to: unpackedDir)

        let payloadDir = locatePayloadDirectory(in: unpackedDir, executableName: "deno") ?? unpackedDir
        let binaryURL = payloadDir.appendingPathComponent("deno")
        guard fm.fileExists(atPath: binaryURL.path) else {
            throw InstallError.extractionFailed("deno binary not found inside archive")
        }
        try makeExecutableAndClearQuarantine(directory: payloadDir, binary: binaryURL)
        guard probeVersion(binaryURL, args: ["--version"]) != nil else {
            throw InstallError.selfCheckFailed("deno --version failed")
        }

        try activateManagedTool(
            payloadDirectory: payloadDir,
            targetCurrentDirectory: managedRoot.appendingPathComponent("deno/current", isDirectory: true)
        )
    }

    private static func downloadData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("NousBrowser", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw InstallError.releaseLookupFailed("HTTP \(http.statusCode)")
        }
        return data
    }

    private static func downloadFile(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.setValue("NousBrowser", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw InstallError.releaseLookupFailed("HTTP \(http.statusCode)")
        }
        let expectedLength = response.expectedContentLength
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var received: Int64 = 0
        var lastReported: Int64 = 0

        for try await byte in bytes {
            buffer.append(byte)
            received += 1
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if expectedLength > 0, received - lastReported >= 262_144 {
                    lastReported = received
                    onProgress(min(1.0, Double(received) / Double(expectedLength)))
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        onProgress(1.0)
    }

    static func parseSHA256Checksum(from text: String, filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let hash = String(parts[0])
            let file = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: " *./"))
            if hash.count == 64 && (file == filename || file.hasSuffix("/" + filename)) {
                return hash.lowercased()
            }
        }
        return nil
    }

    static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 262_144) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func extractZip(_ zipURL: URL, to destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-xk", zipURL.path, destination.path]
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let msg = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw InstallError.extractionFailed(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private static func locatePayloadDirectory(in root: URL, executableName: String) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: root.appendingPathComponent(executableName).path) {
            return root
        }
        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for child in children {
            if fm.fileExists(atPath: child.appendingPathComponent(executableName).path) {
                return child
            }
        }
        return nil
    }

    private static func makeExecutableAndClearQuarantine(directory: URL, binary: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        // Clear quarantine attribute inside our managed folder so macOS doesn't stall every launch.
        if let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                _ = removexattr(fileURL.path, "com.apple.quarantine", XATTR_NOFOLLOW)
            }
        }
        _ = removexattr(directory.path, "com.apple.quarantine", XATTR_NOFOLLOW)
    }

    private static func activateManagedTool(payloadDirectory: URL, targetCurrentDirectory: URL) throws {
        let fm = FileManager.default
        let parent = targetCurrentDirectory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let backup = parent.appendingPathComponent("previous-\(UUID().uuidString)", isDirectory: true)
        if fm.fileExists(atPath: targetCurrentDirectory.path) {
            try fm.moveItem(at: targetCurrentDirectory, to: backup)
        }
        do {
            try fm.moveItem(at: payloadDirectory, to: targetCurrentDirectory)
            try? fm.removeItem(at: backup)
        } catch {
            if fm.fileExists(atPath: backup.path) {
                try? fm.moveItem(at: backup, to: targetCurrentDirectory)
            }
            throw error
        }
    }
}
