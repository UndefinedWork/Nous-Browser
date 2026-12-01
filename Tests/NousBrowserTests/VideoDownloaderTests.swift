import AppKit
import Foundation
import SQLite3
import Testing
@testable import NousBrowser

@Suite("Video Downloader")
struct VideoDownloaderTests {

    // MARK: - URL Extraction, Redirect Unwrapping & Canonicalization

    @Test("Extracts URLs from social share text and normalizes Twitter mirrors")
    func extractAndNormalizeSocialURLs() throws {
        let shareText = "看这个超棒的视频 https://fxtwitter.com/OpenAI/status/1234567890?s=20 太厉害了"
        let canonical = try #require(VideoDownloadURL.canonicalize(shareText))
        #expect(canonical.url.absoluteString == "https://x.com/OpenAI/status/1234567890?s=20")
        #expect(canonical.platform == .twitter)
        #expect(canonical.kind == .webpage)

        let bare = try #require(VideoDownloadURL.canonicalize("youtu.be/dQw4w9WgXcQ"))
        #expect(bare.url.absoluteString == "https://youtu.be/dQw4w9WgXcQ")
        #expect(bare.platform == .youtube)
    }

    @Test("Unwraps nested redirect links and rejects non-HTTP schemes")
    func unwrapRedirectsAndRejectSchemes() throws {
        let wrapped = "https://www.youtube.com/redirect?q=https%3A%2F%2Fl.instagram.com%2F%3Fu%3Dhttps%253A%252F%252Fwww.bilibili.com%252Fzh-Hans%252Fvideo%252FBV1xx411c7mD"
        let canonical = try #require(VideoDownloadURL.canonicalize(wrapped))
        #expect(canonical.url.absoluteString == "https://www.bilibili.com/video/BV1xx411c7mD")
        #expect(canonical.platform == .bilibili)

        #expect(VideoDownloadURL.canonicalize("javascript:alert(1)") == nil)
        #expect(VideoDownloadURL.canonicalize("file:///etc/passwd") == nil)
        #expect(VideoDownloadURL.canonicalize("not a link at all") == nil)
    }

    @Test("Normalizes RedNote, Dropbox, Wikimedia, HLS, and direct media links")
    func normalizeSpecialSitesAndMediaKinds() throws {
        let rednote = try #require(VideoDownloadURL.canonicalize("https://rednote.com/explore/65f123456789"))
        #expect(rednote.url.host == "www.xiaohongshu.com")
        #expect(rednote.platform == .xiaohongshu)

        let dropbox = try #require(VideoDownloadURL.canonicalize("https://www.dropbox.com/s/abc/demo.mp4?dl=0"))
        #expect(dropbox.url.absoluteString.contains("dl=1"))
        #expect(dropbox.kind == .directMedia)
        #expect(dropbox.platform == .directMedia)

        let wiki = try #require(VideoDownloadURL.canonicalize("https://commons.wikimedia.org/wiki/File:Sample.webm"))
        #expect(wiki.url.path == "/wiki/Special:FilePath/Sample.webm")
        #expect(wiki.kind == .directMedia)

        let hls = try #require(VideoDownloadURL.canonicalize("https://cdn.example.com/live/master.m3u8"))
        #expect(hls.kind == .hls)
        #expect(hls.platform == .hls)

        let ytPlaylist = try #require(VideoDownloadURL.canonicalize("https://www.youtube.com/playlist?list=PL12345"))
        #expect(ytPlaylist.isPlaylistHint == true)
    }

    @Test("Clamps CJK filenames cleanly within APFS UTF-8 byte ceiling")
    func utf8FilenameClamping() {
        let title = String(repeating: "视频测试标题", count: 20) // 120 chars = 360 UTF-8 bytes
        let clamped = VideoDownloadURL.utf8Clamped(title, maxBytes: 150)
        #expect(clamped.utf8.count <= 150)
        #expect(clamped.utf8.count >= 147)
    }

    // MARK: - Clip Range Parsing

    @Test("Parses clip timestamps and formats yt-dlp section arguments")
    func clipRangeParsing() throws {
        let range = try VideoClipRange.parse(startRaw: "0:45", endRaw: "2：30.5").get()
        let unwrapped = try #require(range)
        #expect(unwrapped.startSeconds == 45)
        #expect(unwrapped.endSeconds == 150.5)
        #expect(unwrapped.ytDlpSectionArgument == "*45-150.5")
        #expect(unwrapped.filenameSuffix == "0.45-2.30")

        let openEnd = try #require(try VideoClipRange.parse(startRaw: "1:02:03", endRaw: "").get())
        #expect(openEnd.startSeconds == 3723)
        #expect(openEnd.ytDlpSectionArgument == "*3723-inf")
        #expect(openEnd.filenameSuffix == "1.02.03-end")

        #expect(try VideoClipRange.parse(startRaw: "", endRaw: "").get() == nil)
        #expect(VideoClipRange.parse(startRaw: "2:00", endRaw: "1:00") == .failure(.endBeforeStart))
        #expect(VideoClipRange.parse(startRaw: "1:75", endRaw: "2:00") == .failure(.invalidStart))
        #expect(VideoClipRange.parse(startRaw: "0:10", endRaw: "abc") == .failure(.invalidEnd))
    }

    // MARK: - System Proxy & Checksum Verification

    @Test("Resolves macOS system proxy settings and respects ExceptionsList")
    func systemProxyResolution() throws {
        let settings: [String: Any] = [
            kCFNetworkProxiesHTTPSEnable as String: 1,
            kCFNetworkProxiesHTTPSProxy as String: "127.0.0.1",
            kCFNetworkProxiesHTTPSPort as String: 7890,
            kCFNetworkProxiesExceptionsList as String: ["localhost", "*.local", "127.0.0.1"]
        ]

        let youtube = try #require(URL(string: "https://www.youtube.com/watch?v=abc"))
        let proxy = VideoDownloadToolchain.resolveSystemProxy(for: youtube, systemSettings: settings)
        #expect(proxy.proxyURL == "http://127.0.0.1:7890")
        #expect(proxy.environment["HTTPS_PROXY"] == "http://127.0.0.1:7890")
        #expect(proxy.redact("Failed via http://127.0.0.1:7890 timeout") == "Failed via <proxy> timeout")

        let local = try #require(URL(string: "https://myserver.local/video.mp4"))
        let bypassed = VideoDownloadToolchain.resolveSystemProxy(for: local, systemSettings: settings)
        #expect(bypassed.proxyURL == nil)
        #expect(bypassed.environment.isEmpty)
    }

    @Test("Parses official SHA2-256SUMS manifest accurately")
    func sha256ChecksumParsing() {
        let sample = """
        1111111111111111111111111111111111111111111111111111111111111111  yt-dlp
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  ./yt-dlp_macos.zip
        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  yt-dlp.exe
        """
        let found = VideoDownloadToolchain.parseSHA256Checksum(from: sample, filename: "yt-dlp_macos.zip")
        #expect(found == String(repeating: "a", count: 64))
        #expect(VideoDownloadToolchain.parseSHA256Checksum(from: sample, filename: "missing.zip") == nil)
    }

    // MARK: - Nous Browser Chromium Cookie Decryption & Netscape Export

    @Test("Decrypts macOS Chromium v10 cookies for both legacy and v24+ schemas")
    func chromiumV10CookieDecryption() throws {
        let key = NousCookieExporter.deriveKey(password: "test-nous-local-storage-password")
        #expect(key.count == 16)

        // Schema v24+ (Chromium 130+): includes 32-byte SHA256(host_key) prefix before cookie value.
        let encryptedV24 = try #require(NousCookieExporter.encryptV10CookieValue(
            plaintextValue: "auth_token_secret_123",
            key: key,
            hostKey: ".x.com",
            dbVersion: 24
        ))
        let decryptedV24 = NousCookieExporter.decryptV10CookieValue(
            encrypted: encryptedV24,
            key: key,
            hostKey: ".x.com",
            dbVersion: 24
        )
        #expect(decryptedV24 == "auth_token_secret_123")

        // Legacy schema < 24: no domain hash prefix.
        let encryptedV20 = try #require(NousCookieExporter.encryptV10CookieValue(
            plaintextValue: "legacy_session_xyz",
            key: key,
            hostKey: ".bilibili.com",
            dbVersion: 20
        ))
        let decryptedV20 = NousCookieExporter.decryptV10CookieValue(
            encrypted: encryptedV20,
            key: key,
            hostKey: ".bilibili.com",
            dbVersion: 20
        )
        #expect(decryptedV20 == "legacy_session_xyz")
    }

    @Test("Exports only domain-matched, unexpired cookies from SQLite snapshot as Netscape cookies.txt")
    func sqliteCookieSnapshotExport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-cookie-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("Cookies")
        let password = "unit-test-storage-secret"
        let key = NousCookieExporter.deriveKey(password: password)

        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let createSQL = """
            CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
            INSERT INTO meta VALUES ('version', '24');
            CREATE TABLE cookies (
                host_key TEXT, name TEXT, value TEXT, encrypted_value BLOB,
                path TEXT, is_secure INTEGER, expires_utc INTEGER
            );
            """
        #expect(sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK)

        let futureChromeUTC: Int64 = (Int64(Date().timeIntervalSince1970) + 86_400 + 11_644_473_600) * 1_000_000
        let expiredChromeUTC: Int64 = (Int64(Date().timeIntervalSince1970) - 86_400 + 11_644_473_600) * 1_000_000

        func insertCookie(host: String, name: String, value: String, expires: Int64) throws {
            let blob = try #require(NousCookieExporter.encryptV10CookieValue(
                plaintextValue: value, key: key, hostKey: host, dbVersion: 24
            ))
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO cookies VALUES (?, ?, '', ?, '/', 1, ?)", -1, &stmt, nil) == SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, host, -1, transient)
            sqlite3_bind_text(stmt, 2, name, -1, transient)
            _ = blob.withUnsafeBytes { sqlite3_bind_blob(stmt, 3, $0.baseAddress, Int32(blob.count), transient) }
            sqlite3_bind_int64(stmt, 4, expires)
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }

        try insertCookie(host: ".x.com", name: "auth_token", value: "live_x_token", expires: futureChromeUTC)
        try insertCookie(host: ".x.com", name: "expired_tok", value: "old_token", expires: expiredChromeUTC)
        try insertCookie(host: ".bank.example", name: "secret", value: "unrelated_cookie", expires: futureChromeUTC)

        let exported = try NousCookieExporter.export(
            cookiesDatabaseURL: dbURL,
            safeStoragePassword: password,
            domainSuffixes: ["x.com", "twitter.com"]
        )
        defer { exported.cleanup() }

        let content = try String(contentsOf: exported.fileURL, encoding: .utf8)
        #expect(content.contains("# Netscape HTTP Cookie File"))
        #expect(content.contains(".x.com\tTRUE\t/\tTRUE\t"))
        #expect(content.contains("\tauth_token\tlive_x_token"))
        #expect(!content.contains("expired_tok"))
        #expect(!content.contains("unrelated_cookie"))

        let exportedPath = exported.fileURL.path
        exported.cleanup()
        #expect(!FileManager.default.fileExists(atPath: exportedPath))
    }

    // MARK: - Command Builder

    @Test("Builds vertical-aware, no-watermark, MP4, audio, clip, and fallback yt-dlp arguments")
    func ytDlpArgumentBuilder() throws {
        let toolchain = VideoToolchainStatus(
            ytDlp: VideoToolBinary(url: URL(fileURLWithPath: "/tools/yt-dlp_macos"), version: "2026.01.01", isManaged: true),
            ffmpeg: VideoToolBinary(url: URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"), version: nil, isManaged: false),
            ffprobe: VideoToolBinary(url: URL(fileURLWithPath: "/opt/homebrew/bin/ffprobe"), version: nil, isManaged: false),
            jsRuntime: VideoJSRuntimeBinary(kind: .deno, url: URL(fileURLWithPath: "/tools/deno"), version: "2.0", isManaged: true)
        )

        // 1. Vertical TikTok video at 1080p MP4 with clip range & precise cut
        let tiktok = try #require(VideoDownloadURL.canonicalize("https://www.tiktok.com/@creator/video/123"))
        let clip = VideoClipRange(startSeconds: 15, endSeconds: 45)
        let verticalReq = VideoDownloadRequest(
            canonical: tiktok,
            outputDirectory: URL(fileURLWithPath: "/tmp/out"),
            taskTempDirectory: URL(fileURLWithPath: "/tmp/out/.nous-dl-tmp/abc"),
            format: .mp4,
            quality: .p1080,
            isVertical: true,
            isLive: false,
            cookieSource: .none,
            temporaryCookieFileURL: nil,
            includeSubtitles: true,
            subtitleLanguage: "en",
            clipRange: clip,
            preciseCut: true,
            infoJSONPath: nil,
            useYouTubeFallbackClient: false,
            proxyURL: "http://127.0.0.1:7890"
        )
        let args = VideoYtDlpCommandBuilder.downloadArguments(for: verticalReq, toolchain: toolchain)
        #expect(args.contains("--no-js-runtimes"))
        #expect(args.contains("deno:/tools/deno"))
        #expect(args.contains("--ffmpeg-location"))
        #expect(args.contains("/opt/homebrew/bin"))
        #expect(args.contains("--proxy"))
        #expect(args.contains("--merge-output-format"))
        #expect(args.contains("--remux-video"))
        #expect(args.contains("--download-sections"))
        #expect(args.contains("*15-45"))
        #expect(args.contains("--force-keyframes-at-cuts"))
        #expect(args.contains("--embed-subs"))
        #expect(!args.contains("--cookies"))
        #expect(!args.contains("--cookies-from-browser"))

        let formatIdx = try #require(args.firstIndex(of: "-f"))
        let formatExpr = args[formatIdx + 1]
        #expect(formatExpr.contains("[format_note!*=watermark]"))
        #expect(formatExpr.contains("[width<=1080]"))

        // 2. Audio-only MP3 extraction
        let yt = try #require(VideoDownloadURL.canonicalize("https://www.youtube.com/watch?v=abc12345678"))
        let audioReq = VideoDownloadRequest(
            canonical: yt,
            outputDirectory: URL(fileURLWithPath: "/tmp/out"),
            taskTempDirectory: URL(fileURLWithPath: "/tmp/out/.nous-dl-tmp/def"),
            format: .audioMP3,
            quality: .best,
            isVertical: false,
            isLive: false,
            cookieSource: .none,
            temporaryCookieFileURL: nil,
            includeSubtitles: true,
            subtitleLanguage: nil,
            clipRange: nil,
            preciseCut: false,
            infoJSONPath: nil,
            useYouTubeFallbackClient: true,
            proxyURL: nil
        )
        let audioArgs = VideoYtDlpCommandBuilder.downloadArguments(for: audioReq, toolchain: toolchain)
        #expect(audioArgs.contains("-x"))
        #expect(audioArgs.contains("--audio-format"))
        #expect(audioArgs.contains("mp3"))
        #expect(audioArgs.contains("youtube:player_client=tv_simply,web_embedded"))
        #expect(!audioArgs.contains("--embed-subs"))

        // 3. No-ffmpeg single-stream selector
        let noFFmpegSelector = VideoYtDlpCommandBuilder.buildVideoFormatSelector(
            quality: .p720,
            isVertical: false,
            prefersNoWatermark: false,
            hasFFmpeg: false
        )
        #expect(noFFmpegSelector == "best[ext=mp4][height<=720]/best[height<=720]/best")
    }

    // MARK: - Probe JSON Parsing & Sanitization

    @Test("Parses probe JSON into quality tiers with estimated sizes and strips cookies from cached info JSON")
    func probeParsingAndSanitization() throws {
        let json = """
        {
          "id": "abc123",
          "title": "Sample 4K Showcase",
          "uploader": "Nous Studio",
          "duration": 120,
          "width": 3840,
          "height": 2160,
          "thumbnail": "https://i.ytimg.com/vi/abc123/maxresdefault.jpg",
          "cookies": "SENSITIVE_COOKIE=1",
          "http_headers": {
            "User-Agent": "Mozilla/5.0",
            "Cookie": "secret=yes",
            "Authorization": "Bearer secret"
          },
          "subtitles": {
            "en": [{"ext": "vtt"}],
            "zh-Hans": [{"ext": "vtt"}]
          },
          "formats": [
            { "format_id": "140", "vcodec": "none", "acodec": "mp4a.40.2", "filesize": 2000000 },
            { "format_id": "137", "vcodec": "avc1", "acodec": "none", "width": 1920, "height": 1080, "fps": 60, "filesize": 40000000 },
            { "format_id": "313", "vcodec": "vp9", "acodec": "none", "width": 3840, "height": 2160, "fps": 60, "filesize": 120000000 },
            { "format_id": "136", "vcodec": "avc1", "acodec": "none", "width": 1280, "height": 720, "fps": 30, "filesize": 18000000 }
          ]
        }
        """
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-probe-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let canonical = try #require(VideoDownloadURL.canonicalize("https://www.youtube.com/watch?v=abc123"))
        let info = try VideoProbeParser.parse(jsonData: Data(json.utf8), canonical: canonical, cacheDirectory: cacheDir)

        #expect(info.title == "Sample 4K Showcase")
        #expect(info.uploader == "Nous Studio")
        #expect(info.isVertical == false)
        #expect(info.isLive == false)
        #expect(info.availableSubtitles == ["zh-Hans", "en"])
        #expect(info.availableQualities.map(\.quality) == [.p2160, .p1080, .p720])
        #expect(info.availableQualities.first(where: { $0.quality == .p1080 })?.estimatedBytes == 42_000_000)

        // Verify cached info JSON strips cookies & auth headers.
        let cachedPath = try #require(info.sanitizedInfoJSONPath)
        let cachedText = try String(contentsOf: cachedPath, encoding: .utf8)
        #expect(!cachedText.contains("SENSITIVE_COOKIE"))
        #expect(!cachedText.contains("secret=yes"))
        #expect(!cachedText.contains("Bearer secret"))
    }

    @Test("Parses flat playlist entries and vertical shorts properly")
    func playlistAndVerticalProbe() throws {
        let playlistJSON = """
        {
          "_type": "playlist",
          "title": "Demo Playlist",
          "uploader": "Channel",
          "entries": [
            { "id": "vid00000001", "title": "First Clip", "url": "vid00000001", "duration": 65 },
            { "id": "vid00000002", "title": "Second Clip", "webpage_url": "https://www.youtube.com/watch?v=vid00000002", "duration": 130 }
          ]
        }
        """
        let canonical = try #require(VideoDownloadURL.canonicalize("https://www.youtube.com/playlist?list=PL99"))
        let info = try VideoProbeParser.parse(jsonData: Data(playlistJSON.utf8), canonical: canonical)
        #expect(info.isPlaylist == true)
        #expect(info.playlistEntries.count == 2)
        #expect(info.playlistEntries[0].url.absoluteString == "https://www.youtube.com/watch?v=vid00000001")
        #expect(info.playlistEntries[1].title == "Second Clip")

        let verticalJSON = """
        {
          "title": "Vertical Short",
          "width": 1080,
          "height": 1920,
          "live_status": "is_live",
          "formats": [
            { "vcodec": "avc1", "acodec": "mp4a", "width": 1080, "height": 1920 }
          ]
        }
        """
        let shortCanon = try #require(VideoDownloadURL.canonicalize("https://x.com/user/status/999"))
        let shortInfo = try VideoProbeParser.parse(jsonData: Data(verticalJSON.utf8), canonical: shortCanon)
        #expect(shortInfo.isVertical == true)
        #expect(shortInfo.isLive == true)
        #expect(shortInfo.sanitizedInfoJSONPath == nil)
        #expect(shortInfo.availableQualities.map(\.quality) == [.p1080])
    }

    // MARK: - Progress Parser & Error Classifier

    @Test("Parses machine-readable progress lines, post-processing events, and final file paths")
    func progressAndOutputParsing() {
        let pLine = "NOUS_DL|P|downloading|5242880|10485760|NA|1048576.5|5.0"
        if case .progress(let p) = VideoOutputParser.parse(line: pLine) {
            #expect(p.downloadedBytes == 5_242_880)
            #expect(p.totalBytes == 10_485_760)
            #expect(p.fraction == 0.5)
            #expect(p.speedBytesPerSecond == 1_048_576.5)
            #expect(p.etaSeconds == 5.0)
        } else {
            Issue.record("Expected progress event")
        }

        let estLine = "NOUS_DL|P|downloading|250|NA|1000|NA|NA"
        if case .progress(let p) = VideoOutputParser.parse(line: estLine) {
            #expect(p.totalBytes == 1000)
            #expect(p.fraction == 0.25)
        } else {
            Issue.record("Expected estimated progress event")
        }

        #expect(VideoOutputParser.parse(line: "NOUS_DL|F|/Users/test/Downloads/My Video.mp4") == .finalFilePath("/Users/test/Downloads/My Video.mp4"))
        if case .postProcessing = VideoOutputParser.parse(line: "[Merger] Merging formats into \"video.mp4\"") {
            // ok
        } else {
            Issue.record("Expected post-processing event")
        }
    }

    @Test("Classifies yt-dlp errors into structured codes with recovery actions and ANSI stripping")
    func errorClassification() {
        let verifyErr = VideoErrorClassifier.classify(stderr: "\u{001B}[0;31mERROR:\u{001B}[0m Sign in to confirm you're not a bot")
        #expect(verifyErr.code == .needVerify)
        #expect(verifyErr.recoveryAction == .openInBrowser)
        #expect(verifyErr.rawDetail?.contains("\u{001B}") == false)

        let loginErr = VideoErrorClassifier.classify(stderr: "ERROR: [twitter] 123: NSFW tweet requires authentication. Use --cookies")
        #expect(loginErr.code == .needLogin)
        #expect(loginErr.recoveryAction == .retryWithNousCookies)

        #expect(VideoErrorClassifier.classify(stderr: "ERROR: This video is DRM protected").code == .drmProtected)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: Video unavailable in your country (geo-restricted)").code == .geoRestricted)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: HTTP Error 429: Too Many Requests").code == .rateLimited)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: HTTP Error 403: Forbidden").code == .blocked)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: Unsupported URL: https://example.com").code == .unsupported)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: No video could be found in this tweet").code == .noMedia)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: This live event will begin in 2 hours").code == .liveUpcoming)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: [Errno 28] No space left on device").code == .diskFull)
        #expect(VideoErrorClassifier.classify(stderr: "ERROR: Unable to download webpage: timed out").code == .network)
    }

    // MARK: - NativePage Routing, Sidebar '+' Menu & Persistence

    @Test("Routes nous://video-downloader native page and exposes Download Video in sidebar '+' menu")
    @MainActor
    func nativePageAndSidebarMenuEntry() throws {
        let url = try #require(URL(string: "nous://video-downloader"))
        let page = try #require(NativePage(url: url))
        #expect(page == .videoDownloader)
        #expect(page.url == url)
        #expect(page.symbol == "arrow.down.square")
        #expect(page.isLibrary == false)

        let controller = BrowserController()
        let menu = SidebarNewMenu(controller: controller, newGroup: {}, newSpace: {}).makeMenu()
        let downloadTitle = L10n.string("Download Video")
        let entry = menu.items.first { $0.title == downloadTitle }
        #expect(entry != nil)
        #expect(entry?.image != nil)
    }

    @Test("Persists download history and normalizes interrupted active tasks on reload")
    func historyPersistenceRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-video-history-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("video-downloads.json")

        let completed = VideoDownloadRecord(
            id: UUID(),
            urlString: "https://x.com/user/status/1",
            platform: .twitter,
            title: "Finished Clip",
            uploader: "@user",
            thumbnailURLString: nil,
            format: .mp4,
            quality: .p1080,
            isVertical: false,
            isLive: false,
            includeSubtitles: false,
            subtitleLanguage: nil,
            clipRange: nil,
            preciseCut: false,
            outputDirectoryPath: "/tmp",
            phase: .completed,
            statusText: nil,
            progressFraction: 1.0,
            downloadedBytes: 1_024_000,
            totalBytes: 1_024_000,
            speedBytesPerSecond: nil,
            etaSeconds: nil,
            savedFilePath: "/tmp/Finished Clip.mp4",
            error: nil,
            createdAt: Date(),
            finishedAt: Date()
        )
        var interrupted = completed
        interrupted = VideoDownloadRecord(
            id: UUID(),
            urlString: "https://www.youtube.com/watch?v=abc",
            platform: .youtube,
            title: "In Progress Clip",
            uploader: nil,
            thumbnailURLString: nil,
            format: .audioM4A,
            quality: .best,
            isVertical: false,
            isLive: false,
            includeSubtitles: false,
            subtitleLanguage: nil,
            clipRange: nil,
            preciseCut: false,
            outputDirectoryPath: "/tmp",
            phase: .downloading,
            statusText: nil,
            progressFraction: 0.4,
            downloadedBytes: 400,
            totalBytes: 1000,
            speedBytesPerSecond: 100,
            etaSeconds: 6,
            savedFilePath: nil,
            error: nil,
            createdAt: Date(),
            finishedAt: nil
        )

        VideoDownloadManager.saveHistory([completed, interrupted], to: file)
        let loaded = VideoDownloadManager.loadHistory(from: file)
        #expect(loaded.count == 2)
        #expect(loaded[0].phase == .completed)
        #expect(loaded[0].savedFilePath == "/tmp/Finished Clip.mp4")
        #expect(loaded[1].phase == .cancelled)
        #expect(loaded[1].speedBytesPerSecond == nil)
    }

    @Test("Discovers bundled MediaTools out of the box and uses direct non-API GitHub download endpoints")
    func bundledToolchainDiscoveryAndDirectEndpoints() throws {
        // Ensure updater never depends on anonymous rate-limited api.github.com endpoints.
        #expect(VideoDownloadToolchain.ytDlpLatestBaseURL.host == "github.com")
        #expect(VideoDownloadToolchain.denoLatestBaseURL.host == "github.com")

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-bundled-tools-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let managedRoot = root.appendingPathComponent("managed", isDirectory: true)
        let bundledRoot = root.appendingPathComponent("bundled", isDirectory: true)

        func writeFakeTool(at url: URL, versionOutput: String) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let script = "#!/bin/sh\necho \"\(versionOutput)\"\n"
            try Data(script.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        let bundledYt = bundledRoot.appendingPathComponent("yt-dlp/yt-dlp_macos")
        let bundledDeno = bundledRoot.appendingPathComponent("deno/deno")
        let bundledFFmpeg = bundledRoot.appendingPathComponent("ffmpeg/ffmpeg")
        let bundledFFprobe = bundledRoot.appendingPathComponent("ffmpeg/ffprobe")
        try writeFakeTool(at: bundledYt, versionOutput: "2026.11.23")
        try writeFakeTool(at: bundledDeno, versionOutput: "deno 2.9.8")
        try writeFakeTool(at: bundledFFmpeg, versionOutput: "ffmpeg version 8.0")
        try writeFakeTool(at: bundledFFprobe, versionOutput: "ffprobe version 8.0")

        let quick = VideoDownloadToolchain.discoverQuickPresence(managedRoot: managedRoot, bundledRoot: bundledRoot)
        #expect(quick.isReady == true)
        #expect(quick.hasRemuxer == true)
        #expect(quick.hasJSRuntime == true)
        #expect(quick.ytDlp?.url == bundledYt)

        let full = VideoDownloadToolchain.discoverSync(managedRoot: managedRoot, bundledRoot: bundledRoot)
        #expect(full.ytDlp?.url == bundledYt)
        #expect(full.ytDlp?.version == "2026.11.23")
        #expect(full.ffmpeg?.url == bundledFFmpeg)
        #expect(full.ffprobe?.url == bundledFFprobe)
        #expect(full.jsRuntime?.kind == .deno)
        #expect(full.jsRuntime?.url == bundledDeno)

        // When a newer managed yt-dlp update is installed, it overrides the bundled version.
        let newerManagedYt = managedRoot.appendingPathComponent("yt-dlp/current/yt-dlp_macos")
        try writeFakeTool(at: newerManagedYt, versionOutput: "2027.01.15")
        let updated = VideoDownloadToolchain.discoverSync(managedRoot: managedRoot, bundledRoot: bundledRoot)
        #expect(updated.ytDlp?.url == newerManagedYt)
        #expect(updated.ytDlp?.version == "2027.01.15")

        // If an older managed yt-dlp lags behind a newer bundled app copy, the newer bundled copy wins.
        try writeFakeTool(at: newerManagedYt, versionOutput: "2025.05.01")
        let bundledWins = VideoDownloadToolchain.discoverSync(managedRoot: managedRoot, bundledRoot: bundledRoot)
        #expect(bundledWins.ytDlp?.url == bundledYt)
        #expect(bundledWins.ytDlp?.version == "2026.11.23")

        // Verify offline auto-extraction of bundled tool archives in Resources/MediaTools.
        let archiveManagedRoot = root.appendingPathComponent("managed-from-archive", isDirectory: true)
        let archiveResDir = root.appendingPathComponent("resources-media-tools", isDirectory: true)
        try FileManager.default.createDirectory(at: archiveResDir, withIntermediateDirectories: true)

        func makeArchive(toolName: String, versionOutput: String, archiveName: String) throws {
            let srcDir = root.appendingPathComponent("src-\(toolName)", isDirectory: true)
            try writeFakeTool(at: srcDir.appendingPathComponent(toolName), versionOutput: versionOutput)
            let zipOut = archiveResDir.appendingPathComponent(archiveName)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-ck", srcDir.path, zipOut.path]
            try ditto.run()
            ditto.waitUntilExit()
            #expect(ditto.terminationStatus == 0)
        }

        try makeArchive(toolName: "yt-dlp_macos", versionOutput: "2026.11.23", archiveName: "yt-dlp_macos.zip")
        try Data("2026.11.23\n".utf8).write(to: archiveResDir.appendingPathComponent("yt-dlp.version"))
        try makeArchive(toolName: "deno", versionOutput: "deno 2.9.8", archiveName: "deno.zip")
        try makeArchive(toolName: "ffmpeg", versionOutput: "ffmpeg 8.0", archiveName: "ffmpeg.zip")
        try makeArchive(toolName: "ffprobe", versionOutput: "ffprobe 8.0", archiveName: "ffprobe.zip")

        let extracted = VideoDownloadToolchain.discoverSync(
            managedRoot: archiveManagedRoot,
            bundledRoot: nil,
            bundledResourcesRoot: archiveResDir
        )
        #expect(extracted.isReady == true)
        #expect(extracted.hasRemuxer == true)
        #expect(extracted.hasJSRuntime == true)
        #expect(extracted.ytDlp?.version == "2026.11.23")
        #expect(extracted.ytDlp?.url == archiveManagedRoot.appendingPathComponent("yt-dlp/current/yt-dlp_macos"))
        #expect(extracted.jsRuntime?.kind == .deno)
        #expect(extracted.jsRuntime?.url == archiveManagedRoot.appendingPathComponent("deno/current/deno"))
        #expect(extracted.ffmpeg?.url == archiveManagedRoot.appendingPathComponent("ffmpeg/current/ffmpeg"))
        #expect(extracted.ffprobe?.url == archiveManagedRoot.appendingPathComponent("ffmpeg/current/ffprobe"))
    }
}
