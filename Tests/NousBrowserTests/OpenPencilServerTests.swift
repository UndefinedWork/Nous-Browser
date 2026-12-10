import Foundation
import Testing
import NousAutomation
@testable import NousBrowser

@Suite("OpenPencil server and WebSocket bridge", .serialized)
@MainActor
struct OpenPencilServerTests {
    private func makeUncachedSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    private func makeTempBundle() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-open-pencil-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("<!doctype html><title>OpenPencil</title>".utf8).write(to: dir.appendingPathComponent("index.html"))
        try Data([0x00, 0x61, 0x73, 0x6D]).write(to: dir.appendingPathComponent("engine.wasm"))
        return dir
    }

    @Test("Address normalization recognizes nous://open-pencil and nous://design aliases")
    func addressNormalizationRecognizesOpenPencilAliases() {
        #expect(BrowserModel.normalizeAddress("nous://open-pencil") == OpenPencilManager.canonicalURL)
        #expect(BrowserModel.normalizeAddress("nous://design") == OpenPencilManager.canonicalURL)
        #expect(BrowserModel.normalizeAddress("nous://openpencil") == OpenPencilManager.canonicalURL)
    }

    @Test("Static hosting, bridge-info origin protection, and authenticated file proxy work")
    func staticBridgeInfoAndFileProxy() async throws {
        let dir = try makeTempBundle()
        defer { try? FileManager.default.removeItem(at: dir) }

        let server = OpenPencilServer(rootDirectory: dir, preferredPort: nil)
        try await server.start()
        defer { server.stop() }

        let base = try #require(server.baseURL)
        let session = makeUncachedSession()
        defer { session.invalidateAndCancel() }

        // 1. Static HTML, WASM MIME types, ETag 304, Keep-Alive, and bundled Instrument Serif font
        let (htmlData, htmlResp) = try await session.data(from: base)
        let httpHTML = try #require(htmlResp as? HTTPURLResponse)
        #expect(httpHTML.statusCode == 200)
        #expect(String(decoding: htmlData, as: UTF8.self).contains("OpenPencil"))
        let htmlETag = try #require(httpHTML.value(forHTTPHeaderField: "ETag"))
        #expect(httpHTML.value(forHTTPHeaderField: "Connection")?.lowercased() == "keep-alive")

        var conditionalReq = URLRequest(url: base)
        conditionalReq.setValue(htmlETag, forHTTPHeaderField: "If-None-Match")
        let (_, notModResp) = try await session.data(for: conditionalReq)
        #expect((notModResp as? HTTPURLResponse)?.statusCode == 304)

        let (_, wasmResp) = try await session.data(from: base.appendingPathComponent("engine.wasm"))
        let httpWasm = try #require(wasmResp as? HTTPURLResponse)
        #expect(httpWasm.statusCode == 200)
        #expect(httpWasm.value(forHTTPHeaderField: "Content-Type") == "application/wasm")
        #expect(httpWasm.value(forHTTPHeaderField: "Cache-Control")?.contains("immutable") == true)

        let (fontData, fontResp) = try await session.data(
            from: base.appendingPathComponent("__nous__/fonts/InstrumentSerif-Regular.ttf")
        )
        let httpFont = try #require(fontResp as? HTTPURLResponse)
        #expect(httpFont.statusCode == 200)
        #expect(httpFont.value(forHTTPHeaderField: "Content-Type") == "font/ttf")
        #expect(httpFont.value(forHTTPHeaderField: "Cache-Control")?.contains("immutable") == true)
        #expect(fontData.count > 1024)

        // 2. Bridge info succeeds for loopback same-origin and blocks cross-origin
        let bridgeURL = base.appendingPathComponent("__nous__/bridge-info")
        let (infoData, infoResp) = try await URLSession.shared.data(from: bridgeURL)
        let httpInfo = try #require(infoResp as? HTTPURLResponse)
        #expect(httpInfo.statusCode == 200)
        let infoJSON = try #require(try JSONSerialization.jsonObject(with: infoData) as? [String: String])
        #expect(infoJSON["token"] == server.bridgeToken)
        #expect(infoJSON["wsUrl"] == "ws://127.0.0.1:\(server.port)/__nous__/ws")

        var foreignReq = URLRequest(url: bridgeURL)
        foreignReq.setValue("https://evil.example", forHTTPHeaderField: "Origin")
        let (_, foreignResp) = try await URLSession.shared.data(for: foreignReq)
        #expect((foreignResp as? HTTPURLResponse)?.statusCode == 403)

        // 3. Authenticated file proxy round-trips .fig files and rejects unauthorized/disallowed requests
        let designFile = dir.appendingPathComponent("sample.fig")
        let encodedFileURL = URL(string: "\(base.absoluteString)files/\(designFile.path)")!
        var unauthPut = URLRequest(url: encodedFileURL)
        unauthPut.httpMethod = "PUT"
        unauthPut.httpBody = Data("fig-bytes".utf8)
        let (_, unauthResp) = try await URLSession.shared.data(for: unauthPut)
        #expect((unauthResp as? HTTPURLResponse)?.statusCode == 401)

        var authPut = unauthPut
        authPut.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (_, putResp) = try await URLSession.shared.data(for: authPut)
        #expect((putResp as? HTTPURLResponse)?.statusCode == 200)

        var authGet = URLRequest(url: encodedFileURL)
        authGet.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (readBack, getResp) = try await URLSession.shared.data(for: authGet)
        #expect((getResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(readBack == Data("fig-bytes".utf8))

        // Disallowed extension (.sh) is blocked even with valid token
        let disallowedURL = URL(string: "\(base.absoluteString)files/\(dir.appendingPathComponent("bad.sh").path)")!
        var disallowedReq = URLRequest(url: disallowedURL)
        disallowedReq.httpMethod = "PUT"
        disallowedReq.httpBody = Data("echo hi".utf8)
        disallowedReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (_, disallowedResp) = try await URLSession.shared.data(for: disallowedReq)
        #expect((disallowedResp as? HTTPURLResponse)?.statusCode == 403)
    }

    @Test("WebSocket bridge registers editor and round-trips RPC requests")
    func webSocketBridgeRoundTrip() async throws {
        let dir = try makeTempBundle()
        defer { try? FileManager.default.removeItem(at: dir) }

        let server = OpenPencilServer(rootDirectory: dir, preferredPort: nil)
        try await server.start()
        defer { server.stop() }

        let wsURL = URL(string: "ws://127.0.0.1:\(server.port)/__nous__/ws")!
        let wsTask = URLSession.shared.webSocketTask(with: wsURL)
        wsTask.resume()
        defer { wsTask.cancel(with: .normalClosure, reason: nil) }

        // Register as editor
        let registerJSON = "{\"type\":\"register\",\"token\":\"\(server.bridgeToken)\"}"
        try await wsTask.send(.string(registerJSON))

        let connected = await server.waitForEditorConnection(timeoutSeconds: 5)
        #expect(connected)
        #expect(server.isEditorConnected)

        // Start a background mock editor responder that echoes the command & args
        let responder = Task {
            let incoming = try await wsTask.receive()
            guard case .string(let text) = incoming,
                  let data = text.data(using: .utf8),
                  let req = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let reqID = req["id"] as? String,
                  let cmd = req["command"] as? String else {
                Issue.record("Unexpected WebSocket request frame")
                return
            }
            let reply: [String: Any] = [
                "type": "response",
                "id": reqID,
                "ok": true,
                "result": ["echo": cmd, "layers": 42]
            ]
            let replyData = try JSONSerialization.data(withJSONObject: reply)
            try await wsTask.send(.string(String(decoding: replyData, as: UTF8.self)))
        }

        let rpcResponse = try await server.sendRPC(command: "nous_status", args: .object([:]), timeoutSeconds: 5)
        try await responder.value
        let inner = rpcResponse.objectValue?["result"]?.objectValue
        #expect(inner?["echo"]?.stringValue == "nous_status")
        #expect(inner?["layers"]?.doubleValue == 42)
    }

    @Test("Nous Library designs API lists external .fig files, saves, renames, serves ranges, covers, and deletes")
    func designsLibraryStorageAPI() async throws {
        let dir = try makeTempBundle()
        let storageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-designs-storage-test-\(UUID().uuidString)", isDirectory: true)
        let designsFolder = storageRoot.appendingPathComponent("Designs", isDirectory: true)
        let dataFolder = storageRoot.appendingPathComponent("Data/Designs", isDirectory: true)
        try FileManager.default.createDirectory(at: designsFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: storageRoot)
        }

        // Seed an externally dropped .fig file (simulating Finder or iCloud Drive delivery).
        let externalPayload = Data("FIG-ARCHIVE-0123456789-EXTERNAL".utf8)
        let externalFile = designsFolder.appendingPathComponent("External Mockup.fig")
        try externalPayload.write(to: externalFile)

        let storageProvider = OpenPencilServer.DesignsStorageProvider(
            designsFolder: { designsFolder },
            dataFolder: { dataFolder },
            isUsingICloud: { true }
        )
        let server = OpenPencilServer(
            rootDirectory: dir,
            preferredPort: nil,
            designsStorage: storageProvider
        )
        try await server.start()
        defer { server.stop() }

        let base = try #require(server.baseURL)
        let listURL = base.appendingPathComponent("__nous__/designs")

        // 1. Unauthorized & cross-origin requests are rejected
        let (_, unauthListResp) = try await URLSession.shared.data(from: listURL)
        #expect((unauthListResp as? HTTPURLResponse)?.statusCode == 401)

        var foreignReq = URLRequest(url: listURL)
        foreignReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        foreignReq.setValue("https://evil.example", forHTTPHeaderField: "Origin")
        let (_, foreignResp) = try await URLSession.shared.data(for: foreignReq)
        #expect((foreignResp as? HTTPURLResponse)?.statusCode == 403)

        // 2. Listing surfaces the external .fig file & iCloud status
        var listReq = URLRequest(url: listURL)
        listReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (listData, listResp) = try await URLSession.shared.data(for: listReq)
        #expect((listResp as? HTTPURLResponse)?.statusCode == 200)
        let listJSON = try #require(try JSONSerialization.jsonObject(with: listData) as? [String: Any])
        let storageMeta = try #require(listJSON["storage"] as? [String: Any])
        #expect(storageMeta["isUsingICloud"] as? Bool == true)
        let docs = try #require(listJSON["documents"] as? [[String: Any]])
        #expect(docs.count == 1)
        #expect(docs[0]["id"] as? String == "External Mockup.fig")
        #expect(docs[0]["name"] as? String == "External Mockup")
        #expect(docs[0]["kind"] as? String == "design")
        #expect(docs[0]["hasCover"] as? Bool == false)

        // 3. Full GET and HTTP Range GET on the external .fig file
        let extURL = URL(string: "\(base.absoluteString)__nous__/designs/External%20Mockup.fig")!
        var rangeReq = URLRequest(url: extURL)
        rangeReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        rangeReq.setValue("bytes=4-10", forHTTPHeaderField: "Range")
        let (rangeData, rangeResp) = try await URLSession.shared.data(for: rangeReq)
        let httpRange = try #require(rangeResp as? HTTPURLResponse)
        #expect(httpRange.statusCode == 206)
        #expect(String(decoding: rangeData, as: UTF8.self) == "ARCHIVE")

        // 4. PUT a new design by UUID with Unicode/Chinese title
        let docID = "01JTESTDESIGN0001"
        let docURL = URL(string: "\(base.absoluteString)__nous__/designs/\(docID)")!
        var putReq = URLRequest(url: docURL)
        putReq.httpMethod = "PUT"
        putReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        putReq.setValue("首页设计".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), forHTTPHeaderField: "X-Nous-Document-Name")
        putReq.setValue("design", forHTTPHeaderField: "X-Nous-Document-Kind")
        putReq.httpBody = Data("v1-fig-bytes".utf8)
        let (putData, putResp) = try await URLSession.shared.data(for: putReq)
        #expect((putResp as? HTTPURLResponse)?.statusCode == 200)
        let putJSON = try #require(try JSONSerialization.jsonObject(with: putData) as? [String: Any])
        #expect(putJSON["filename"] as? String == "首页设计.fig")
        #expect(FileManager.default.fileExists(atPath: designsFolder.appendingPathComponent("首页设计.fig").path))

        // 5. Second autosave with same title overwrites in place without duplicating
        putReq.httpBody = Data("v2-fig-bytes".utf8)
        let (_, putResp2) = try await URLSession.shared.data(for: putReq)
        #expect((putResp2 as? HTTPURLResponse)?.statusCode == 200)
        #expect(!FileManager.default.fileExists(atPath: designsFolder.appendingPathComponent("首页设计 2.fig").path))
        #expect(try Data(contentsOf: designsFolder.appendingPathComponent("首页设计.fig")) == Data("v2-fig-bytes".utf8))

        // 6. Renaming updates the filename on disk cleanly
        putReq.setValue("仪表盘".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), forHTTPHeaderField: "X-Nous-Document-Name")
        putReq.httpBody = Data("v3-fig-bytes".utf8)
        let (renameData, renameResp) = try await URLSession.shared.data(for: putReq)
        #expect((renameResp as? HTTPURLResponse)?.statusCode == 200)
        let renameJSON = try #require(try JSONSerialization.jsonObject(with: renameData) as? [String: Any])
        #expect(renameJSON["filename"] as? String == "仪表盘.fig")
        #expect(!FileManager.default.fileExists(atPath: designsFolder.appendingPathComponent("首页设计.fig").path))
        #expect(FileManager.default.fileExists(atPath: designsFolder.appendingPathComponent("仪表盘.fig").path))

        // 7. Cover PNG round-trips cleanly
        let coverURL = URL(string: "\(base.absoluteString)__nous__/designs/\(docID)/cover")!
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var putCover = URLRequest(url: coverURL)
        putCover.httpMethod = "PUT"
        putCover.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        putCover.httpBody = fakePNG
        let (_, putCoverResp) = try await URLSession.shared.data(for: putCover)
        #expect((putCoverResp as? HTTPURLResponse)?.statusCode == 200)

        let session = makeUncachedSession()
        defer { session.invalidateAndCancel() }

        var getCover = URLRequest(url: coverURL)
        getCover.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (gotCover, getCoverResp) = try await session.data(for: getCover)
        let httpCover = try #require(getCoverResp as? HTTPURLResponse)
        #expect(httpCover.statusCode == 200)
        #expect(gotCover == fakePNG)
        let coverETag = try #require(httpCover.value(forHTTPHeaderField: "ETag"))

        var cachedCoverReq = getCover
        cachedCoverReq.setValue(coverETag, forHTTPHeaderField: "If-None-Match")
        let (_, cachedCoverResp) = try await session.data(for: cachedCoverReq)
        #expect((cachedCoverResp as? HTTPURLResponse)?.statusCode == 304)

        // Listing now reports hasCover == true for the saved design
        let (listData2, _) = try await session.data(for: listReq)
        let listJSON2 = try #require(try JSONSerialization.jsonObject(with: listData2) as? [String: Any])
        let docs2 = try #require(listJSON2["documents"] as? [[String: Any]])
        let savedDoc = try #require(docs2.first { $0["id"] as? String == docID })
        #expect(savedDoc["hasCover"] as? Bool == true)

        // 8. Path traversal is rejected
        let badURL = URL(string: "\(base.absoluteString)__nous__/designs/..%2Fsecret.fig")!
        var badReq = URLRequest(url: badURL)
        badReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (_, badResp) = try await session.data(for: badReq)
        #expect((badResp as? HTTPURLResponse)?.statusCode == 400)

        // 9. DELETE removes the file from Designs/ and clears its cover
        var delReq = URLRequest(url: docURL)
        delReq.httpMethod = "DELETE"
        delReq.setValue("Bearer \(server.bridgeToken)", forHTTPHeaderField: "Authorization")
        let (_, delResp) = try await session.data(for: delReq)
        #expect((delResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(!FileManager.default.fileExists(atPath: designsFolder.appendingPathComponent("仪表盘.fig").path))

        let (_, missingCoverResp) = try await session.data(for: getCover)
        #expect((missingCoverResp as? HTTPURLResponse)?.statusCode == 404)
    }
}
