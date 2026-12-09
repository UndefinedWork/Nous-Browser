import CryptoKit
import Foundation
import Network
import Security
import NousAutomation

/// Loopback-only HTTP + RFC 6455 WebSocket server that hosts the bundled
/// OpenPencil web editor inside Nous Browser and bridges live RPC commands from
/// Nous Browser's MCP server (Claude, Codex, Antigravity, Gemini) directly to
/// the running OpenPencil canvas.
@MainActor
final class OpenPencilServer {
    enum ServerError: LocalizedError, Sendable {
        case bundleNotFound
        case failedToStart(String)
        case editorNotConnected
        case rpcFailed(String)
        case timedOut

        var errorDescription: String? {
            switch self {
            case .bundleNotFound:
                "Design Studio assets are not installed in this build of Nous Browser."
            case .failedToStart(let reason):
                "Could not start the local Design Studio server: \(reason)"
            case .editorNotConnected:
                "Design Studio is not open yet. Call design_open first or open Design Studio from the + menu in Nous Browser."
            case .rpcFailed(let message):
                message
            case .timedOut:
                "Design Studio did not respond before the timeout."
            }
        }
    }

    static let defaultPort: UInt16 = 47618
    private static let maxWebSocketPayloadBytes = 16 * 1024 * 1024
    private static let maxFilePayloadBytes = 100 * 1024 * 1024
    private static let allowedFileExtensions: Set<String> = [
        "fig", "pen", "sketch", "jam", "svg", "png", "jpg", "jpeg", "webp", "pdf", "json", "md"
    ]

    let bridgeToken: String
    private(set) var port: UInt16 = 0
    private(set) var isRunning = false
    var onConnectionStateChanged: ((Bool) -> Void)?

    private let rootDirectory: URL
    private let preferredPort: UInt16?
    private let queue = DispatchQueue(label: "com.cellier.nous-browser.open-pencil")
    private var listener: NWListener?
    private var connections: [UUID: ClientConnection] = [:]
    private var registeredOrder: [UUID] = []
    private var pendingRPCs: [String: PendingRPC] = [:]
    private var connectionWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    var isEditorConnected: Bool { !registeredOrder.isEmpty }

    var baseURL: URL? {
        guard isRunning, port > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/")
    }

    private struct PendingRPC {
        let connectionID: UUID
        let continuation: CheckedContinuation<JSONValue, Error>
        let timeoutTask: Task<Void, Never>
    }

    private final class ClientConnection {
        let id: UUID
        let network: NWConnection
        var isWebSocket = false
        var isRegistered = false
        var buffer = Data()
        var fragmentedOpcode: UInt8?
        var fragmentedPayload = Data()
        var httpHeaderParsed = false
        var expectedBodyLength = 0
        var pendingHTTPRequest: HTTPRequestHead?

        init(id: UUID, network: NWConnection) {
            self.id = id
            self.network = network
        }
    }

    private struct HTTPRequestHead {
        let method: String
        let target: String
        let headers: [String: String]
        let bodyOffset: Int
    }

    init(rootDirectory: URL, preferredPort: UInt16? = OpenPencilServer.defaultPort) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.preferredPort = preferredPort
        self.bridgeToken = Self.generateToken()
    }

    static func resolveBundleDirectory() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("OpenPencil", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("index.html").path) {
                return bundled
            }
        }
        // Development / swift test fallback: search relative to executable or workspace.
        let candidates: [URL] = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent(".build/open-pencil/dist", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent(".build/open-pencil/dist", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("index.html").path) {
                return candidate
            }
        }
        return nil
    }

    func start() async throws {
        if isRunning, listener != nil, port > 0 { return }
        guard FileManager.default.fileExists(atPath: rootDirectory.appendingPathComponent("index.html").path) else {
            throw ServerError.bundleNotFound
        }

        // Prefer a deterministic port so Chromium's IndexedDB/OPFS origin persists across launches.
        var portsToTry: [UInt16] = []
        if let preferredPort, preferredPort > 0 {
            portsToTry.append(preferredPort)
            for offset: UInt16 in 1...10 where preferredPort <= UInt16.max - offset {
                portsToTry.append(preferredPort + offset)
            }
        }
        portsToTry.append(0) // ephemeral fallback

        var lastError: Error?
        for candidate in portsToTry {
            do {
                let startedPort = try await startListening(on: candidate)
                self.port = startedPort
                self.isRunning = true
                return
            } catch {
                lastError = error
            }
        }
        throw ServerError.failedToStart(lastError?.localizedDescription ?? "No loopback port available.")
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        port = 0
        for connection in connections.values {
            connection.network.cancel()
        }
        connections.removeAll()
        registeredOrder.removeAll()
        let pending = pendingRPCs
        pendingRPCs.removeAll()
        for entry in pending.values {
            entry.timeoutTask.cancel()
            entry.continuation.resume(throwing: ServerError.editorNotConnected)
        }
        let waiters = connectionWaiters
        connectionWaiters.removeAll()
        for waiter in waiters.values {
            waiter.resume(returning: false)
        }
        onConnectionStateChanged?(false)
    }

    func waitForEditorConnection(timeoutSeconds: Double = 15) async -> Bool {
        if isEditorConnected { return true }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if self.isEditorConnected {
                    continuation.resume(returning: true)
                    return
                }
                self.connectionWaiters[waiterID] = continuation
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    guard let self, let pending = self.connectionWaiters.removeValue(forKey: waiterID) else { return }
                    pending.resume(returning: self.isEditorConnected)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if let pending = self?.connectionWaiters.removeValue(forKey: waiterID) {
                    pending.resume(returning: false)
                }
            }
        }
    }

    func sendRPC(command: String, args: JSONValue = .object([:]), timeoutSeconds: Double = 25) async throws -> JSONValue {
        guard let targetID = registeredOrder.last, let connection = connections[targetID], connection.isRegistered else {
            throw ServerError.editorNotConnected
        }
        let requestID = UUID().uuidString
        let payload: JSONValue = .object([
            "type": .string("request"),
            "id": .string(requestID),
            "command": .string(command),
            "args": args
        ])
        let encoded = try JSONEncoder().encode(payload)
        guard let text = String(data: encoded, encoding: .utf8) else {
            throw ServerError.rpcFailed("Could not encode OpenPencil RPC request.")
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    guard let self, let pending = self.pendingRPCs.removeValue(forKey: requestID) else { return }
                    self.sendCancel(requestID: requestID, on: pending.connectionID)
                    pending.continuation.resume(throwing: ServerError.timedOut)
                }
                self.pendingRPCs[requestID] = PendingRPC(
                    connectionID: targetID,
                    continuation: continuation,
                    timeoutTask: timeoutTask
                )
                self.sendWebSocketText(text, on: connection)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, let pending = self.pendingRPCs.removeValue(forKey: requestID) else { return }
                pending.timeoutTask.cancel()
                self.sendCancel(requestID: requestID, on: pending.connectionID)
                pending.continuation.resume(throwing: CancellationError())
            }
        }
    }

    // MARK: - Listener

    private func startListening(on requestedPort: UInt16) async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let endpointPort: NWEndpoint.Port = requestedPort == 0
            ? .any
            : (NWEndpoint.Port(rawValue: requestedPort) ?? .any)
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: endpointPort)

        let nwListener = try NWListener(using: parameters)
        final class StartGate: @unchecked Sendable {
            private var settled = false
            private let continuation: CheckedContinuation<UInt16, Error>
            init(_ continuation: CheckedContinuation<UInt16, Error>) { self.continuation = continuation }
            func resume(returning value: UInt16) {
                guard !settled else { return }
                settled = true
                continuation.resume(returning: value)
            }
            func resume(throwing error: Error) {
                guard !settled else { return }
                settled = true
                continuation.resume(throwing: error)
            }
        }
        return try await withCheckedThrowingContinuation { continuation in
            let gate = StartGate(continuation)
            nwListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    switch state {
                    case .ready:
                        guard let self else { nwListener.cancel(); return }
                        let actualPort = nwListener.port?.rawValue ?? requestedPort
                        self.listener = nwListener
                        gate.resume(returning: actualPort)
                    case .failed(let error):
                        nwListener.cancel()
                        gate.resume(throwing: error)
                        if self?.listener === nwListener {
                            self?.stop()
                        }
                    case .cancelled:
                        gate.resume(throwing: CancellationError())
                    default:
                        break
                    }
                }
            }
            nwListener.newConnectionHandler = { [weak self] nwConnection in
                Task { @MainActor [weak self] in
                    self?.accept(nwConnection)
                }
            }
            nwListener.start(queue: queue)
        }
    }

    private func accept(_ nwConnection: NWConnection) {
        let id = UUID()
        let client = ClientConnection(id: id, network: nwConnection)
        connections[id] = client
        nwConnection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor [weak self] in
                    self?.removeConnection(id)
                }
            default:
                break
            }
        }
        nwConnection.start(queue: queue)
        receive(id)
    }

    private func removeConnection(_ id: UUID) {
        guard let client = connections.removeValue(forKey: id) else { return }
        client.network.cancel()
        let wasConnected = isEditorConnected
        registeredOrder.removeAll { $0 == id }
        let orphaned = pendingRPCs.filter { $0.value.connectionID == id }
        for (reqID, entry) in orphaned {
            pendingRPCs.removeValue(forKey: reqID)
            entry.timeoutTask.cancel()
            entry.continuation.resume(throwing: ServerError.editorNotConnected)
        }
        if wasConnected != isEditorConnected {
            onConnectionStateChanged?(isEditorConnected)
        }
    }

    private func receive(_ id: UUID) {
        guard let client = connections[id] else { return }
        client.network.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            Task { @MainActor [weak self] in
                guard let self, let client = self.connections[id] else { return }
                if let data, !data.isEmpty {
                    client.buffer.append(data)
                    if client.isWebSocket {
                        self.processWebSocketFrames(for: client)
                    } else {
                        self.processHTTPData(for: client)
                    }
                }
                if isComplete || error != nil {
                    self.removeConnection(id)
                } else if self.connections[id] != nil {
                    self.receive(id)
                }
            }
        }
    }

    // MARK: - HTTP Handling

    private func processHTTPData(for client: ClientConnection) {
        if !client.httpHeaderParsed {
            let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            guard let headerRange = client.buffer.range(of: delimiter) else {
                if client.buffer.count > 65_536 {
                    sendHTTP(status: 431, reason: "Request Header Fields Too Large", body: Data(), on: client)
                }
                return
            }
            let headerData = client.buffer.subdata(in: 0..<headerRange.lowerBound)
            guard let headerString = String(data: headerData, encoding: .utf8) else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), on: client)
                return
            }
            let lines = headerString.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), on: client)
                return
            }
            let parts = requestLine.split(separator: " ", maxSplits: 2)
            guard parts.count >= 2 else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), on: client)
                return
            }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if let colon = line.firstIndex(of: ":") {
                    let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[key] = val
                }
            }
            let contentLength = Int(headers["content-length"] ?? "0") ?? 0
            guard contentLength >= 0, contentLength <= Self.maxFilePayloadBytes else {
                sendHTTP(status: 413, reason: "Payload Too Large", body: Data(), on: client)
                return
            }
            client.httpHeaderParsed = true
            client.expectedBodyLength = contentLength
            client.pendingHTTPRequest = HTTPRequestHead(
                method: String(parts[0]).uppercased(),
                target: String(parts[1]),
                headers: headers,
                bodyOffset: headerRange.upperBound
            )
        }

        guard let head = client.pendingHTTPRequest else { return }
        let availableBody = client.buffer.count - head.bodyOffset
        guard availableBody >= client.expectedBodyLength else { return }

        let body = client.expectedBodyLength > 0
            ? client.buffer.subdata(in: head.bodyOffset..<(head.bodyOffset + client.expectedBodyLength))
            : Data()
        let consumed = head.bodyOffset + client.expectedBodyLength
        client.buffer.removeSubrange(0..<consumed)
        client.httpHeaderParsed = false
        client.expectedBodyLength = 0
        client.pendingHTTPRequest = nil

        handleHTTPRequest(head, body: body, on: client)
    }

    private func handleHTTPRequest(_ head: HTTPRequestHead, body: Data, on client: ClientConnection) {
        let urlPath: String
        if let qIdx = head.target.firstIndex(of: "?") {
            urlPath = String(head.target[..<qIdx])
        } else {
            urlPath = head.target
        }

        // 1. WebSocket upgrade at /__nous__/ws
        if urlPath == "/__nous__/ws",
           head.headers["upgrade"]?.lowercased() == "websocket" {
            handleWebSocketUpgrade(head, on: client)
            return
        }

        // 2. Same-origin bridge info at /__nous__/bridge-info
        if urlPath == "/__nous__/bridge-info" {
            handleBridgeInfo(head, on: client)
            return
        }

        // 3. Authenticated file proxy at /files/... for open_document & save_document
        if urlPath.hasPrefix("/files/") {
            handleFileProxy(head, urlPath: urlPath, body: body, on: client)
            return
        }

        // 4. Static OpenPencil web assets (GET / HEAD)
        if head.method == "GET" || head.method == "HEAD" {
            handleStaticAsset(method: head.method, urlPath: urlPath, on: client)
            return
        }

        sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
    }

    private func isTrustedLoopbackHost(_ headers: [String: String]) -> Bool {
        guard let host = headers["host"]?.lowercased() else { return false }
        let allowed = ["127.0.0.1:\(port)", "localhost:\(port)"]
        if !allowed.contains(host) { return false }
        if let origin = headers["origin"]?.lowercased(),
           origin != "http://127.0.0.1:\(port)",
           origin != "http://localhost:\(port)" {
            return false
        }
        if let fetchSite = headers["sec-fetch-site"]?.lowercased(),
           fetchSite != "same-origin" && fetchSite != "none" {
            return false
        }
        return true
    }

    private func handleBridgeInfo(_ head: HTTPRequestHead, on client: ClientConnection) {
        guard head.method == "GET" else {
            sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
            return
        }
        guard isTrustedLoopbackHost(head.headers) else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Forbidden".utf8), on: client)
            return
        }
        let info: [String: String] = [
            "wsUrl": "ws://127.0.0.1:\(port)/__nous__/ws",
            "token": bridgeToken
        ]
        let data = (try? JSONSerialization.data(withJSONObject: info)) ?? Data()
        sendHTTP(
            status: 200,
            reason: "OK",
            contentType: "application/json; charset=utf-8",
            extraHeaders: ["Cache-Control": "no-store"],
            body: data,
            on: client
        )
    }

    private func handleFileProxy(_ head: HTTPRequestHead, urlPath: String, body: Data, on client: ClientConnection) {
        guard head.headers["authorization"] == "Bearer \(bridgeToken)" else {
            sendHTTP(status: 401, reason: "Unauthorized", body: Data("Unauthorized".utf8), on: client)
            return
        }
        let encodedSuffix = String(urlPath.dropFirst("/files/".count))
        let segments = encodedSuffix.split(separator: "/", omittingEmptySubsequences: false)
            .map { String($0).removingPercentEncoding ?? String($0) }
        let rawPath = segments.joined(separator: "/")
        guard !rawPath.isEmpty, rawPath.hasPrefix("/"), !rawPath.contains("\0") else {
            sendHTTP(status: 400, reason: "Bad Request", body: Data("File path must be an absolute path.".utf8), on: client)
            return
        }
        let fileURL = URL(fileURLWithPath: rawPath).standardizedFileURL
        let ext = fileURL.pathExtension.lowercased()
        guard Self.allowedFileExtensions.contains(ext) else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Unsupported design file extension: .\(ext)".utf8), on: client)
            return
        }

        if head.method == "GET" {
            do {
                let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
                guard size <= Self.maxFilePayloadBytes else {
                    sendHTTP(status: 413, reason: "Payload Too Large", body: Data("Design file exceeds size limit.".utf8), on: client)
                    return
                }
                let data = try Data(contentsOf: fileURL)
                sendHTTP(
                    status: 200,
                    reason: "OK",
                    contentType: "application/octet-stream",
                    extraHeaders: ["Cache-Control": "no-store"],
                    body: data,
                    on: client
                )
            } catch {
                sendHTTP(status: 404, reason: "Not Found", body: Data(error.localizedDescription.utf8), on: client)
            }
            return
        }

        if head.method == "PUT" {
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try body.write(to: fileURL, options: .atomic)
                sendHTTP(
                    status: 200,
                    reason: "OK",
                    contentType: "application/json; charset=utf-8",
                    extraHeaders: ["Cache-Control": "no-store"],
                    body: Data("{\"saved\":true}".utf8),
                    on: client
                )
            } catch {
                sendHTTP(status: 500, reason: "Internal Server Error", body: Data(error.localizedDescription.utf8), on: client)
            }
            return
        }

        sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
    }

    private func handleStaticAsset(method: String, urlPath: String, on client: ClientConnection) {
        let decodedPath = urlPath.removingPercentEncoding ?? urlPath
        let trimmed = decodedPath.hasPrefix("/") ? String(decodedPath.dropFirst()) : decodedPath
        let relative = trimmed.isEmpty ? "index.html" : trimmed

        var candidate = rootDirectory.appendingPathComponent(relative).standardizedFileURL
        let rootPrefix = rootDirectory.path.hasSuffix("/") ? rootDirectory.path : rootDirectory.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) || candidate.path == rootDirectory.path else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Forbidden".utf8), on: client)
            return
        }

        var isDir: ObjCBool = false
        let fm = FileManager.default
        if fm.fileExists(atPath: candidate.path, isDirectory: &isDir) {
            if isDir.boolValue {
                candidate = candidate.appendingPathComponent("index.html")
            }
        } else if candidate.pathExtension.isEmpty {
            // SPA fallback for client-side routes.
            candidate = rootDirectory.appendingPathComponent("index.html")
        }

        guard fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue,
              let data = try? Data(contentsOf: candidate) else {
            sendHTTP(status: 404, reason: "Not Found", body: Data("Not Found".utf8), on: client)
            return
        }

        let mime = Self.mimeType(for: candidate.pathExtension)
        let cacheHeader = candidate.lastPathComponent == "index.html"
            ? "no-cache"
            : "public, max-age=3600"
        sendHTTP(
            status: 200,
            reason: "OK",
            contentType: mime,
            extraHeaders: ["Cache-Control": cacheHeader],
            body: method == "HEAD" ? Data() : data,
            contentLengthOverride: data.count,
            on: client
        )
    }

    private func sendHTTP(
        status: Int,
        reason: String,
        contentType: String = "text/plain; charset=utf-8",
        extraHeaders: [String: String] = [:],
        body: Data,
        contentLengthOverride: Int? = nil,
        on client: ClientConnection
    ) {
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(contentLengthOverride ?? body.count)\r\n"
        header += "Connection: close\r\n"
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"
        var response = Data(header.utf8)
        response.append(body)
        let id = client.id
        client.network.send(content: response, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.removeConnection(id)
            }
        })
    }

    // MARK: - RFC 6455 WebSocket

    private func handleWebSocketUpgrade(_ head: HTTPRequestHead, on client: ClientConnection) {
        guard isTrustedLoopbackHost(head.headers),
              let wsKey = head.headers["sec-websocket-key"], !wsKey.isEmpty else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Forbidden".utf8), on: client)
            return
        }
        let magic = wsKey + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(magic.utf8))
        let accept = Data(digest).base64EncodedString()

        let handshake =
            "HTTP/1.1 101 Switching Protocols\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"

        client.isWebSocket = true
        client.network.send(content: Data(handshake.utf8), completion: .contentProcessed { _ in })
        if !client.buffer.isEmpty {
            processWebSocketFrames(for: client)
        }
    }

    private func processWebSocketFrames(for client: ClientConnection) {
        while true {
            guard client.buffer.count >= 2 else { return }
            let b0 = client.buffer[0]
            let b1 = client.buffer[1]
            let fin = (b0 & 0x80) != 0
            let opcode = b0 & 0x0F
            let masked = (b1 & 0x80) != 0
            var length = UInt64(b1 & 0x7F)
            var offset = 2

            if length == 126 {
                guard client.buffer.count >= offset + 2 else { return }
                length = (UInt64(client.buffer[offset]) << 8) | UInt64(client.buffer[offset + 1])
                offset += 2
            } else if length == 127 {
                guard client.buffer.count >= offset + 8 else { return }
                length = 0
                for i in 0..<8 {
                    length = (length << 8) | UInt64(client.buffer[offset + i])
                }
                offset += 8
            }

            guard length <= UInt64(Self.maxWebSocketPayloadBytes) else {
                removeConnection(client.id)
                return
            }

            let maskLength = masked ? 4 : 0
            let totalLength = offset + maskLength + Int(length)
            guard client.buffer.count >= totalLength else { return }

            var payload = client.buffer.subdata(in: (offset + maskLength)..<totalLength)
            if masked {
                let mask = [
                    client.buffer[offset],
                    client.buffer[offset + 1],
                    client.buffer[offset + 2],
                    client.buffer[offset + 3]
                ]
                let byteCount = payload.count
                payload.withUnsafeMutableBytes { raw in
                    guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                    for i in 0..<byteCount {
                        bytes[i] ^= mask[i & 3]
                    }
                }
            }
            client.buffer.removeSubrange(0..<totalLength)

            switch opcode {
            case 0x8: // Close
                sendWebSocketFrame(opcode: 0x8, payload: Data(), on: client)
                removeConnection(client.id)
                return
            case 0x9: // Ping
                sendWebSocketFrame(opcode: 0xA, payload: payload, on: client)
            case 0xA: // Pong
                break
            case 0x1, 0x2: // Text / Binary
                if fin {
                    handleWebSocketMessage(opcode: opcode, payload: payload, on: client)
                } else {
                    client.fragmentedOpcode = opcode
                    client.fragmentedPayload = payload
                }
            case 0x0: // Continuation
                guard let origOpcode = client.fragmentedOpcode else {
                    removeConnection(client.id)
                    return
                }
                guard client.fragmentedPayload.count + payload.count <= Self.maxWebSocketPayloadBytes else {
                    removeConnection(client.id)
                    return
                }
                client.fragmentedPayload.append(payload)
                if fin {
                    let assembled = client.fragmentedPayload
                    client.fragmentedOpcode = nil
                    client.fragmentedPayload = Data()
                    handleWebSocketMessage(opcode: origOpcode, payload: assembled, on: client)
                }
            default:
                break
            }
        }
    }

    private func handleWebSocketMessage(opcode: UInt8, payload: Data, on client: ClientConnection) {
        guard opcode == 0x1,
              let json = try? JSONDecoder().decode(JSONValue.self, from: payload),
              let object = json.objectValue,
              let type = object["type"]?.stringValue else {
            return
        }

        if type == "register" {
            guard object["token"]?.stringValue == bridgeToken else {
                removeConnection(client.id)
                return
            }
            let wasConnected = isEditorConnected
            client.isRegistered = true
            registeredOrder.removeAll { $0 == client.id }
            registeredOrder.append(client.id)
            if !wasConnected {
                onConnectionStateChanged?(true)
            }
            let waiters = connectionWaiters
            connectionWaiters.removeAll()
            for waiter in waiters.values {
                waiter.resume(returning: true)
            }
            return
        }

        guard client.isRegistered else {
            removeConnection(client.id)
            return
        }

        if type == "response", let reqID = object["id"]?.stringValue {
            guard let pending = pendingRPCs.removeValue(forKey: reqID) else { return }
            pending.timeoutTask.cancel()
            if object["ok"]?.boolValue == false {
                let errMsg = object["error"]?.stringValue ?? "OpenPencil command failed."
                pending.continuation.resume(throwing: ServerError.rpcFailed(errMsg))
            } else {
                pending.continuation.resume(returning: .object(object))
            }
        }
    }

    private func sendCancel(requestID: String, on connectionID: UUID) {
        guard let client = connections[connectionID], client.isRegistered else { return }
        let msg: JSONValue = .object(["type": .string("cancel"), "id": .string(requestID)])
        if let data = try? JSONEncoder().encode(msg), let text = String(data: data, encoding: .utf8) {
            sendWebSocketText(text, on: client)
        }
    }

    private func sendWebSocketText(_ text: String, on client: ClientConnection) {
        sendWebSocketFrame(opcode: 0x1, payload: Data(text.utf8), on: client)
    }

    private func sendWebSocketFrame(opcode: UInt8, payload: Data, on client: ClientConnection) {
        var frame = Data()
        frame.append(0x80 | (opcode & 0x0F))
        let count = payload.count
        if count < 126 {
            frame.append(UInt8(count))
        } else if count <= Int(UInt16.max) {
            frame.append(126)
            frame.append(UInt8((count >> 8) & 0xFF))
            frame.append(UInt8(count & 0xFF))
        } else {
            frame.append(127)
            let len64 = UInt64(count)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((len64 >> shift) & 0xFF))
            }
        }
        frame.append(payload)
        client.network.send(content: frame, completion: .contentProcessed { _ in })
    }

    // MARK: - Utilities

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": "text/html; charset=utf-8"
        case "js", "mjs": "application/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "json", "webmanifest": "application/json; charset=utf-8"
        case "wasm": "application/wasm"
        case "svg": "image/svg+xml"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "webp": "image/webp"
        case "ico": "image/x-icon"
        case "woff2": "font/woff2"
        case "woff": "font/woff"
        case "ttf": "font/ttf"
        case "otf": "font/otf"
        case "txt", "md": "text/plain; charset=utf-8"
        case "map": "application/json; charset=utf-8"
        default: "application/octet-stream"
        }
    }
}
