import Foundation
import Testing
import NousAutomation
@testable import NousBrowser

@Suite("OpenPencil server and WebSocket bridge", .serialized)
@MainActor
struct OpenPencilServerTests {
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

        // 1. Static HTML & WASM MIME types
        let (htmlData, htmlResp) = try await URLSession.shared.data(from: base)
        let httpHTML = try #require(htmlResp as? HTTPURLResponse)
        #expect(httpHTML.statusCode == 200)
        #expect(String(decoding: htmlData, as: UTF8.self).contains("OpenPencil"))

        let (_, wasmResp) = try await URLSession.shared.data(from: base.appendingPathComponent("engine.wasm"))
        let httpWasm = try #require(wasmResp as? HTTPURLResponse)
        #expect(httpWasm.statusCode == 200)
        #expect(httpWasm.value(forHTTPHeaderField: "Content-Type") == "application/wasm")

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
}
