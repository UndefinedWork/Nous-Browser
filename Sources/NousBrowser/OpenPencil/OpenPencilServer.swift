import AppKit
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
    private nonisolated static let maxWebSocketPayloadBytes = 16 * 1024 * 1024
    private nonisolated static let maxFilePayloadBytes = 100 * 1024 * 1024
    private nonisolated static let maxCoverPayloadBytes = 10 * 1024 * 1024
    private nonisolated static let allowedFileExtensions: Set<String> = [
        "fig", "pen", "sketch", "jam", "deck", "svg", "png", "jpg", "jpeg", "webp", "pdf", "json", "md"
    ]
    private nonisolated static let designLibraryExtensions: Set<String> = ["fig", "jam", "deck"]

    struct DesignsStorageProvider {
        let designsFolder: @MainActor () -> URL
        let dataFolder: @MainActor () -> URL
        let isUsingICloud: @MainActor () -> Bool

        static var library: DesignsStorageProvider {
            DesignsStorageProvider(
                designsFolder: { LibraryStore.shared.designsFolder },
                dataFolder: { LibraryStore.shared.designsDataFolder },
                isUsingICloud: { LibraryStore.shared.isUsingICloud }
            )
        }
    }

    private struct DesignIndexEntry: Codable {
        var filename: String
        var lastRequestedName: String
    }

    let bridgeToken: String
    private(set) var port: UInt16 = 0
    private(set) var isRunning = false
    var onConnectionStateChanged: ((Bool) -> Void)?

    private let rootDirectory: URL
    private let preferredPort: UInt16?
    private let designsStorage: DesignsStorageProvider
    private let queue = DispatchQueue(label: "com.cellier.nous-browser.open-pencil")
    private let staticIOQueue = DispatchQueue(label: "com.cellier.nous-browser.open-pencil.static-io", qos: .userInitiated, attributes: .concurrent)
    private let designsIOQueue = DispatchQueue(label: "com.cellier.nous-browser.open-pencil.designs-io", qos: .userInitiated)
    private nonisolated let staticCache = StaticAssetCache()
    private var listener: NWListener?
    private var connections: [UUID: ClientConnection] = [:]
    private var registeredOrder: [UUID] = []
    private var pendingRPCs: [String: PendingRPC] = [:]
    private var connectionWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]

    private final class StaticAssetCache: @unchecked Sendable {
        private let cache: NSCache<NSString, CachedStaticAsset> = {
            let cache = NSCache<NSString, CachedStaticAsset>()
            cache.totalCostLimit = 24 * 1024 * 1024
            return cache
        }()

        func object(forKey key: NSString) -> CachedStaticAsset? {
            cache.object(forKey: key)
        }

        func setObject(_ obj: CachedStaticAsset, forKey key: NSString, cost: Int) {
            cache.setObject(obj, forKey: key, cost: cost)
        }
    }

    private final class CachedStaticAsset: NSObject, @unchecked Sendable {
        let data: Data
        let etag: String
        let mime: String
        let mtime: TimeInterval
        let size: Int
        init(data: Data, etag: String, mime: String, mtime: TimeInterval, size: Int) {
            self.data = data
            self.etag = etag
            self.mime = mime
            self.mtime = mtime
            self.size = size
        }
    }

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
        var keepAlive = true
        var inFlightHTTP = false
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

    private struct HTTPRequestHead: Sendable {
        let method: String
        let target: String
        let headers: [String: String]
        let bodyOffset: Int
    }

    init(
        rootDirectory: URL,
        preferredPort: UInt16? = OpenPencilServer.defaultPort,
        designsStorage: DesignsStorageProvider = .library
    ) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.preferredPort = preferredPort
        self.designsStorage = designsStorage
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
        guard !client.inFlightHTTP else { return }
        if !client.httpHeaderParsed {
            let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            guard let headerRange = client.buffer.range(of: delimiter) else {
                if client.buffer.count > 65_536 {
                    sendHTTP(status: 431, reason: "Request Header Fields Too Large", body: Data(), forceClose: true, on: client)
                }
                return
            }
            let headerData = client.buffer.subdata(in: 0..<headerRange.lowerBound)
            guard let headerString = String(data: headerData, encoding: .utf8) else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), forceClose: true, on: client)
                return
            }
            let lines = headerString.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), forceClose: true, on: client)
                return
            }
            let parts = requestLine.split(separator: " ", maxSplits: 2)
            guard parts.count >= 2 else {
                sendHTTP(status: 400, reason: "Bad Request", body: Data(), forceClose: true, on: client)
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
                sendHTTP(status: 413, reason: "Payload Too Large", body: Data(), forceClose: true, on: client)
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
        client.keepAlive = head.headers["connection"]?.lowercased() != "close"
        client.inFlightHTTP = true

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
            client.inFlightHTTP = false
            handleWebSocketUpgrade(head, on: client)
            return
        }

        // 2. Same-origin bridge info at /__nous__/bridge-info
        if urlPath == "/__nous__/bridge-info" {
            handleBridgeInfo(head, on: client)
            return
        }

        // 2a. Bundled Nous Browser display fonts at /__nous__/fonts/...
        if urlPath.hasPrefix("/__nous__/fonts/") {
            handleBundledFont(head, urlPath: urlPath, on: client)
            return
        }

        // 2b. Built-in Nous Library designs storage at /__nous__/designs
        if urlPath == "/__nous__/designs" || urlPath.hasPrefix("/__nous__/designs/") {
            handleDesignsAPI(head, urlPath: urlPath, body: body, on: client)
            return
        }

        // 3. Authenticated file proxy at /files/... for open_document & save_document
        if urlPath.hasPrefix("/files/") {
            handleFileProxy(head, urlPath: urlPath, body: body, on: client)
            return
        }

        // 4. Static OpenPencil web assets (GET / HEAD)
        if head.method == "GET" || head.method == "HEAD" {
            handleStaticAsset(head: head, urlPath: urlPath, on: client)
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

    private struct HTTPResponsePayload: Sendable {
        let status: Int
        let reason: String
        let contentType: String
        let extraHeaders: [String: String]
        let body: Data
        let contentLengthOverride: Int?

        init(
            status: Int = 200,
            reason: String = "OK",
            contentType: String = "text/plain; charset=utf-8",
            extraHeaders: [String: String] = [:],
            body: Data = Data(),
            contentLengthOverride: Int? = nil
        ) {
            self.status = status
            self.reason = reason
            self.contentType = contentType
            self.extraHeaders = extraHeaders
            self.body = body
            self.contentLengthOverride = contentLengthOverride
        }

        static func json(_ object: [String: Any], status: Int = 200, reason: String = "OK") -> HTTPResponsePayload {
            let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
            return HTTPResponsePayload(
                status: status,
                reason: reason,
                contentType: "application/json; charset=utf-8",
                extraHeaders: ["Cache-Control": "no-store"],
                body: data
            )
        }
    }

    private func dispatchToMain(_ clientID: UUID, payload: HTTPResponsePayload) {
        Task { @MainActor [weak self] in
            guard let self, let client = self.connections[clientID] else { return }
            self.sendHTTP(
                status: payload.status,
                reason: payload.reason,
                contentType: payload.contentType,
                extraHeaders: payload.extraHeaders,
                body: payload.body,
                contentLengthOverride: payload.contentLengthOverride,
                on: client
            )
        }
    }

    // MARK: - Bundled Nous Browser Fonts

    private func handleBundledFont(_ head: HTTPRequestHead, urlPath: String, on client: ClientConnection) {
        guard head.method == "GET" || head.method == "HEAD" else {
            sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
            return
        }
        let fontName = String(urlPath.dropFirst("/__nous__/fonts/".count))
        guard fontName == "InstrumentSerif-Regular.ttf" else {
            sendHTTP(status: 404, reason: "Not Found", body: Data("Font not found.".utf8), on: client)
            return
        }
        let clientID = client.id
        let ifNoneMatch = head.headers["if-none-match"]
        let isHead = head.method == "HEAD"
        let resourceURL = Bundle.main.resourceURL
        let bundleURL = Bundle.main.bundleURL
        let cwd = FileManager.default.currentDirectoryPath
        let cache = staticCache

        staticIOQueue.async { [weak self] in
            guard let self else { return }
            let candidates: [URL] = [
                resourceURL?.appendingPathComponent("Fonts/\(fontName)"),
                resourceURL?.appendingPathComponent(fontName),
                URL(fileURLWithPath: cwd).appendingPathComponent("Resources/Fonts/\(fontName)"),
                bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/Fonts/\(fontName)")
            ].compactMap { $0 }

            let fm = FileManager.default
            guard let fontURL = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else {
                self.dispatchToMain(clientID, payload: HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Font not found.".utf8)))
                return
            }
            let payload = Self.loadStaticPayload(
                fileURL: fontURL,
                isHead: isHead,
                ifNoneMatch: ifNoneMatch,
                immutable: true,
                cache: cache
            )
            self.dispatchToMain(clientID, payload: payload)
        }
    }

    // MARK: - Nous Library Designs Storage API

    private func handleDesignsAPI(_ head: HTTPRequestHead, urlPath: String, body: Data, on client: ClientConnection) {
        guard isTrustedLoopbackHost(head.headers) else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Forbidden".utf8), on: client)
            return
        }
        guard head.headers["authorization"] == "Bearer \(bridgeToken)" else {
            sendHTTP(status: 401, reason: "Unauthorized", body: Data("Unauthorized".utf8), on: client)
            return
        }

        let designsFolder = designsStorage.designsFolder().standardizedFileURL
        let dataFolder = designsStorage.dataFolder().standardizedFileURL
        let isUsingICloud = designsStorage.isUsingICloud()
        let clientID = client.id

        // Collection endpoint: GET /__nous__/designs
        if urlPath == "/__nous__/designs" || urlPath == "/__nous__/designs/" {
            guard head.method == "GET" else {
                sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
                return
            }
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload = Self.buildListDesignsPayload(
                    designsFolder: designsFolder,
                    dataFolder: dataFolder,
                    isUsingICloud: isUsingICloud
                )
                self.dispatchToMain(clientID, payload: payload)
            }
            return
        }

        let suffix = String(urlPath.dropFirst("/__nous__/designs/".count))

        // Reveal in Finder: POST /__nous__/designs/reveal
        if suffix == "reveal" {
            guard head.method == "POST" else {
                sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
                return
            }
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                try? FileManager.default.createDirectory(at: designsFolder, withIntermediateDirectories: true)
                var targetURL = designsFolder
                if !body.isEmpty,
                   let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let id = json["id"] as? String,
                   Self.isValidDesignID(id) {
                    let index = Self.loadDesignIndex(in: dataFolder)
                    if let resolved = Self.resolveExistingDesignURL(id: id, designsFolder: designsFolder, index: index) {
                        targetURL = resolved
                    }
                }
                Task { @MainActor [weak self] in
                    if targetURL == designsFolder {
                        NSWorkspace.shared.open(designsFolder)
                    } else {
                        NSWorkspace.shared.activateFileViewerSelecting([targetURL])
                    }
                    guard let self, let active = self.connections[clientID] else { return }
                    self.sendJSON(["revealed": true], on: active)
                }
            }
            return
        }

        let parts = suffix.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let rawID = parts.first,
              let decodedID = rawID.removingPercentEncoding,
              Self.isValidDesignID(decodedID) else {
            sendHTTP(status: 400, reason: "Bad Request", body: Data("Invalid design identifier.".utf8), on: client)
            return
        }

        // Cover PNG endpoint: GET/PUT /__nous__/designs/<id>/cover
        if parts.count == 2 && parts[1] == "cover" {
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload = Self.buildDesignCoverPayload(head, id: decodedID, dataFolder: dataFolder, body: body)
                self.dispatchToMain(clientID, payload: payload)
            }
            return
        }

        guard parts.count == 1 else {
            sendHTTP(status: 404, reason: "Not Found", body: Data("Not Found".utf8), on: client)
            return
        }

        switch head.method {
        case "GET", "HEAD":
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload = Self.buildGetDesignPayload(head, id: decodedID, designsFolder: designsFolder, dataFolder: dataFolder)
                self.dispatchToMain(clientID, payload: payload)
            }
        case "PUT":
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload = Self.buildPutDesignPayload(head, id: decodedID, designsFolder: designsFolder, dataFolder: dataFolder, body: body)
                self.dispatchToMain(clientID, payload: payload)
            }
        case "DELETE":
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload = Self.buildDeleteDesignPayload(id: decodedID, designsFolder: designsFolder, dataFolder: dataFolder)
                self.dispatchToMain(clientID, payload: payload)
            }
        default:
            sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
        }
    }

    private nonisolated static func buildListDesignsPayload(
        designsFolder: URL,
        dataFolder: URL,
        isUsingICloud: Bool
    ) -> HTTPResponsePayload {
        let fm = FileManager.default
        try? fm.createDirectory(at: designsFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dataFolder, withIntermediateDirectories: true)

        var index = loadDesignIndex(in: dataFolder)
        var filenameToID: [String: String] = [:]
        for (docID, entry) in index {
            filenameToID[entry.filename] = docID
        }

        let items = (try? fm.contentsOfDirectory(
            at: designsFolder,
            includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey, .isRegularFileKey, .isDirectoryKey],
            options: []
        )) ?? []

        var seenFilenames = Set<String>()
        var totalBytes: Int64 = 0
        var documents: [[String: Any]] = []
        let formatter = makeISO8601Formatter()

        for item in items {
            var filename = item.lastPathComponent
            var isPlaceholder = false
            if filename.hasPrefix("."), filename.hasSuffix(".icloud") {
                filename = String(filename.dropFirst().dropLast(7))
                isPlaceholder = true
                try? fm.startDownloadingUbiquitousItem(at: designsFolder.appendingPathComponent(filename))
            } else if filename.hasPrefix(".") {
                continue
            }
            let ext = (filename as NSString).pathExtension.lowercased()
            guard designLibraryExtensions.contains(ext) else { continue }
            guard !seenFilenames.contains(filename) else { continue }
            seenFilenames.insert(filename)

            let values = try? item.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey, .isDirectoryKey])
            if values?.isDirectory == true { continue }

            let mtime = values?.contentModificationDate ?? values?.creationDate ?? Date.distantPast
            let size = Int64(values?.fileSize ?? 0)
            totalBytes += max(0, size)
            let docID = filenameToID[filename] ?? filename
            let stem = (filename as NSString).deletingPathExtension
            let kind = designKind(forExtension: ext)
            let revision = designRevision(modifiedAt: mtime, size: size)
            let hasCover = fm.fileExists(atPath: coverURL(for: docID, in: dataFolder).path)

            documents.append([
                "id": docID,
                "filename": filename,
                "name": stem,
                "kind": kind,
                "size": size,
                "updatedAt": formatter.string(from: mtime),
                "revision": revision,
                "hasCover": hasCover,
                "isPlaceholder": isPlaceholder
            ])
        }

        let originalCount = index.count
        index = index.filter { seenFilenames.contains($0.value.filename) }
        if index.count != originalCount {
            saveDesignIndex(index, in: dataFolder)
        }

        documents.sort { lhs, rhs in
            let lDate = lhs["updatedAt"] as? String ?? ""
            let rDate = rhs["updatedAt"] as? String ?? ""
            return lDate > rDate
        }

        let payload: [String: Any] = [
            "storage": [
                "isUsingICloud": isUsingICloud,
                "folderPath": designsFolder.path,
                "folderName": designsFolder.lastPathComponent
            ],
            "usage": [
                "bytesUsed": totalBytes,
                "documentCount": documents.count
            ],
            "documents": documents
        ]
        return .json(payload)
    }

    private nonisolated static func buildGetDesignPayload(
        _ head: HTTPRequestHead,
        id: String,
        designsFolder: URL,
        dataFolder: URL
    ) -> HTTPResponsePayload {
        let index = loadDesignIndex(in: dataFolder)
        guard let fileURL = resolveExistingDesignURL(id: id, designsFolder: designsFolder, index: index) else {
            return HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Design not found.".utf8))
        }

        let fm = FileManager.default
        if !fm.fileExists(atPath: fileURL.path) {
            try? fm.startDownloadingUbiquitousItem(at: fileURL)
            return HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Design is downloading from iCloud.".utf8))
        }

        do {
            let values = try fileURL.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey])
            let mtime = values.contentModificationDate ?? values.creationDate ?? Date.distantPast
            let fileSize = values.fileSize ?? 0
            guard fileSize <= maxFilePayloadBytes else {
                return HTTPResponsePayload(status: 413, reason: "Payload Too Large", body: Data("Design file exceeds size limit.".utf8))
            }
            let revision = designRevision(modifiedAt: mtime, size: Int64(fileSize))
            var extraHeaders: [String: String] = [
                "Cache-Control": "no-store",
                "Accept-Ranges": "bytes",
                "X-Nous-Revision": revision,
                "X-Nous-File-Size": "\(fileSize)"
            ]

            if head.method == "HEAD" {
                return HTTPResponsePayload(
                    status: 200,
                    reason: "OK",
                    contentType: "application/octet-stream",
                    extraHeaders: extraHeaders,
                    body: Data(),
                    contentLengthOverride: fileSize
                )
            }

            if let rangeHeader = head.headers["range"],
               let byteRange = parseByteRange(rangeHeader, totalLength: fileSize) {
                let handle = try FileHandle(forReadingFrom: fileURL)
                defer { try? handle.close() }
                try handle.seek(toOffset: UInt64(byteRange.lowerBound))
                let sliceLength = byteRange.upperBound - byteRange.lowerBound + 1
                let chunk = (try handle.read(upToCount: sliceLength)) ?? Data()
                extraHeaders["Content-Range"] = "bytes \(byteRange.lowerBound)-\(byteRange.upperBound)/\(fileSize)"
                return HTTPResponsePayload(
                    status: 206,
                    reason: "Partial Content",
                    contentType: "application/octet-stream",
                    extraHeaders: extraHeaders,
                    body: chunk
                )
            }

            let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            return HTTPResponsePayload(
                status: 200,
                reason: "OK",
                contentType: "application/octet-stream",
                extraHeaders: extraHeaders,
                body: data
            )
        } catch {
            return HTTPResponsePayload(status: 500, reason: "Internal Server Error", body: Data(error.localizedDescription.utf8))
        }
    }

    private nonisolated static func buildPutDesignPayload(
        _ head: HTTPRequestHead,
        id: String,
        designsFolder: URL,
        dataFolder: URL,
        body: Data
    ) -> HTTPResponsePayload {
        let fm = FileManager.default
        try? fm.createDirectory(at: designsFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        var index = loadDesignIndex(in: dataFolder)

        let rawHeaderName = head.headers["x-nous-document-name"]?.removingPercentEncoding ?? ""
        let requestedName = rawHeaderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedKind = (head.headers["x-nous-document-kind"] ?? "design").lowercased()
        let desiredExt = fileExtension(forKind: requestedKind)
        let fallbackStem = designLibraryExtensions.contains((id as NSString).pathExtension.lowercased())
            ? (id as NSString).deletingPathExtension
            : "Untitled"
        let effectiveRequestedName = requestedName.isEmpty ? fallbackStem : requestedName
        let sanitizedBase = sanitizeDesignBaseName(effectiveRequestedName)

        let targetURL: URL
        var oldURLToRemove: URL?

        if let existingEntry = index[id],
           let existingURL = safeDesignFileURL(filename: existingEntry.filename, in: designsFolder),
           fm.fileExists(atPath: existingURL.path) {
            let existingStem = (existingEntry.filename as NSString).deletingPathExtension
            let existingExt = (existingEntry.filename as NSString).pathExtension.lowercased()
            let ext = designLibraryExtensions.contains(existingExt) ? existingExt : desiredExt
            if effectiveRequestedName != existingEntry.lastRequestedName && sanitizedBase != existingStem {
                targetURL = uniqueDesignURL(in: designsFolder, baseName: sanitizedBase, ext: ext)
                if targetURL != existingURL {
                    oldURLToRemove = existingURL
                }
            } else {
                targetURL = existingURL
            }
        } else if let directURL = safeDesignFileURL(filename: id, in: designsFolder),
                  designLibraryExtensions.contains(directURL.pathExtension.lowercased()),
                  fm.fileExists(atPath: directURL.path) {
            let directStem = (id as NSString).deletingPathExtension
            let directExt = (id as NSString).pathExtension.lowercased()
            if !requestedName.isEmpty && sanitizedBase != directStem {
                targetURL = uniqueDesignURL(in: designsFolder, baseName: sanitizedBase, ext: directExt)
                if targetURL != directURL {
                    oldURLToRemove = directURL
                }
            } else {
                targetURL = directURL
            }
        } else {
            targetURL = uniqueDesignURL(in: designsFolder, baseName: sanitizedBase, ext: desiredExt)
        }

        do {
            try body.write(to: targetURL, options: .atomic)
            if let oldURLToRemove {
                try? fm.removeItem(at: oldURLToRemove)
            }
            index[id] = DesignIndexEntry(
                filename: targetURL.lastPathComponent,
                lastRequestedName: effectiveRequestedName
            )
            saveDesignIndex(index, in: dataFolder)

            let values = try? targetURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let mtime = values?.contentModificationDate ?? Date()
            let size = Int64(values?.fileSize ?? body.count)
            let revision = designRevision(modifiedAt: mtime, size: size)
            let formatter = makeISO8601Formatter()
            let payload: [String: Any] = [
                "id": id,
                "filename": targetURL.lastPathComponent,
                "name": (targetURL.lastPathComponent as NSString).deletingPathExtension,
                "kind": designKind(forExtension: targetURL.pathExtension.lowercased()),
                "size": size,
                "updatedAt": formatter.string(from: mtime),
                "revision": revision
            ]
            return .json(payload)
        } catch {
            return HTTPResponsePayload(status: 500, reason: "Internal Server Error", body: Data(error.localizedDescription.utf8))
        }
    }

    private nonisolated static func buildDeleteDesignPayload(
        id: String,
        designsFolder: URL,
        dataFolder: URL
    ) -> HTTPResponsePayload {
        let fm = FileManager.default
        var index = loadDesignIndex(in: dataFolder)
        if let fileURL = resolveExistingDesignURL(id: id, designsFolder: designsFolder, index: index),
           fm.fileExists(atPath: fileURL.path) {
            do {
                try fm.trashItem(at: fileURL, resultingItemURL: nil)
            } catch {
                try? fm.removeItem(at: fileURL)
            }
        }
        if index.removeValue(forKey: id) != nil {
            saveDesignIndex(index, in: dataFolder)
        }
        try? fm.removeItem(at: coverURL(for: id, in: dataFolder))
        return .json(["deleted": true])
    }

    private nonisolated static func buildDesignCoverPayload(
        _ head: HTTPRequestHead,
        id: String,
        dataFolder: URL,
        body: Data
    ) -> HTTPResponsePayload {
        let fileURL = coverURL(for: id, in: dataFolder)
        if head.method == "GET" {
            guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let size = values.fileSize, size > 0 else {
                return HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Cover not found.".utf8))
            }
            let mtime = values.contentModificationDate ?? Date.distantPast
            let etag = "W/\"\(designRevision(modifiedAt: mtime, size: Int64(size)))\""
            if head.headers["if-none-match"] == etag {
                return HTTPResponsePayload(
                    status: 304,
                    reason: "Not Modified",
                    contentType: "image/png",
                    extraHeaders: ["Cache-Control": "no-cache", "ETag": etag],
                    body: Data(),
                    contentLengthOverride: 0
                )
            }
            guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
                return HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Cover not found.".utf8))
            }
            return HTTPResponsePayload(
                status: 200,
                reason: "OK",
                contentType: "image/png",
                extraHeaders: ["Cache-Control": "no-cache", "ETag": etag],
                body: data
            )
        }
        if head.method == "PUT" {
            guard body.count <= maxCoverPayloadBytes else {
                return HTTPResponsePayload(status: 413, reason: "Payload Too Large", body: Data("Cover exceeds size limit.".utf8))
            }
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try body.write(to: fileURL, options: .atomic)
                return .json(["saved": true])
            } catch {
                return HTTPResponsePayload(status: 500, reason: "Internal Server Error", body: Data(error.localizedDescription.utf8))
            }
        }
        return HTTPResponsePayload(status: 405, reason: "Method Not Allowed")
    }

    private func sendJSON(_ object: [String: Any], status: Int = 200, reason: String = "OK", on client: ClientConnection) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        sendHTTP(
            status: status,
            reason: reason,
            contentType: "application/json; charset=utf-8",
            extraHeaders: ["Cache-Control": "no-store"],
            body: data,
            on: client
        )
    }

    private nonisolated static func isValidDesignID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 255 else { return false }
        if id == "." || id == ".." { return false }
        if id.contains("/") || id.contains("\\") || id.contains("\0") { return false }
        if id.contains("..") { return false }
        return true
    }

    private nonisolated static func safeDesignFileURL(filename: String, in designsFolder: URL) -> URL? {
        guard isValidDesignID(filename) else { return nil }
        let candidate = designsFolder.appendingPathComponent(filename, isDirectory: false).standardizedFileURL
        let prefix = designsFolder.path.hasSuffix("/") ? designsFolder.path : designsFolder.path + "/"
        guard candidate.path.hasPrefix(prefix) else { return nil }
        return candidate
    }

    private nonisolated static func resolveExistingDesignURL(id: String, designsFolder: URL, index: [String: DesignIndexEntry]) -> URL? {
        let fm = FileManager.default
        if let entry = index[id],
           let mapped = safeDesignFileURL(filename: entry.filename, in: designsFolder) {
            if fm.fileExists(atPath: mapped.path) || fm.fileExists(atPath: iCloudPlaceholderURL(for: mapped).path) {
                return mapped
            }
        }
        if let direct = safeDesignFileURL(filename: id, in: designsFolder),
           designLibraryExtensions.contains(direct.pathExtension.lowercased()) {
            if fm.fileExists(atPath: direct.path) || fm.fileExists(atPath: iCloudPlaceholderURL(for: direct).path) {
                return direct
            }
        }
        return nil
    }

    private nonisolated static func designIndexURL(in dataFolder: URL) -> URL {
        dataFolder.appendingPathComponent("index.json", isDirectory: false)
    }

    private nonisolated static func loadDesignIndex(in dataFolder: URL) -> [String: DesignIndexEntry] {
        guard let data = try? Data(contentsOf: designIndexURL(in: dataFolder)),
              let decoded = try? JSONDecoder().decode([String: DesignIndexEntry].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private nonisolated static func saveDesignIndex(_ index: [String: DesignIndexEntry], in dataFolder: URL) {
        try? FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: designIndexURL(in: dataFolder), options: .atomic)
    }

    private nonisolated static func coverURL(for id: String, in dataFolder: URL) -> URL {
        let digest = SHA256.hash(data: Data(id.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return dataFolder
            .appendingPathComponent("Covers", isDirectory: true)
            .appendingPathComponent("\(hex).png", isDirectory: false)
    }

    private nonisolated static func iCloudPlaceholderURL(for fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(".\(fileURL.lastPathComponent).icloud")
    }

    private nonisolated static func sanitizeDesignBaseName(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let capped = cleaned.count > 180 ? String(cleaned.prefix(180)).trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        return capped.isEmpty ? "Untitled" : capped
    }

    private nonisolated static func uniqueDesignURL(in folder: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        let first = folder.appendingPathComponent("\(baseName).\(ext)", isDirectory: false)
        if !fm.fileExists(atPath: first.path) && !fm.fileExists(atPath: iCloudPlaceholderURL(for: first).path) {
            return first
        }
        var index = 2
        while true {
            let candidate = folder.appendingPathComponent("\(baseName) \(index).\(ext)", isDirectory: false)
            if !fm.fileExists(atPath: candidate.path) && !fm.fileExists(atPath: iCloudPlaceholderURL(for: candidate).path) {
                return candidate
            }
            index += 1
        }
    }

    private nonisolated static func fileExtension(forKind kind: String) -> String {
        switch kind {
        case "board": "jam"
        case "slides": "deck"
        default: "fig"
        }
    }

    private nonisolated static func designKind(forExtension ext: String) -> String {
        switch ext {
        case "jam": "board"
        case "deck": "slides"
        default: "design"
        }
    }

    private nonisolated static func designRevision(modifiedAt: Date, size: Int64) -> String {
        let ms = Int64((modifiedAt.timeIntervalSince1970 * 1000).rounded())
        return "\(ms)-\(size)"
    }

    private nonisolated static func makeISO8601Formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    private nonisolated static func parseByteRange(_ header: String, totalLength: Int) -> ClosedRange<Int>? {
        guard totalLength > 0 else { return nil }
        let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("bytes=") else { return nil }
        let spec = String(trimmed.dropFirst("bytes=".count))
        guard !spec.contains(",") else { return nil }
        let bounds = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }
        let startStr = String(bounds[0]).trimmingCharacters(in: .whitespaces)
        let endStr = String(bounds[1]).trimmingCharacters(in: .whitespaces)
        if startStr.isEmpty {
            guard let suffix = Int(endStr), suffix > 0 else { return nil }
            let start = max(0, totalLength - suffix)
            return start...(totalLength - 1)
        }
        guard let start = Int(startStr), start >= 0, start < totalLength else { return nil }
        if endStr.isEmpty {
            return start...(totalLength - 1)
        }
        guard let rawEnd = Int(endStr), rawEnd >= start else { return nil }
        let end = min(rawEnd, totalLength - 1)
        return start...end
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

        let clientID = client.id
        if head.method == "GET" {
            staticIOQueue.async { [weak self] in
                guard let self else { return }
                let payload: HTTPResponsePayload
                do {
                    let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                    let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
                    if size > Self.maxFilePayloadBytes {
                        payload = HTTPResponsePayload(status: 413, reason: "Payload Too Large", body: Data("Design file exceeds size limit.".utf8))
                    } else {
                        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
                        payload = HTTPResponsePayload(
                            status: 200,
                            reason: "OK",
                            contentType: "application/octet-stream",
                            extraHeaders: ["Cache-Control": "no-store"],
                            body: data
                        )
                    }
                } catch {
                    payload = HTTPResponsePayload(status: 404, reason: "Not Found", body: Data(error.localizedDescription.utf8))
                }
                self.dispatchToMain(clientID, payload: payload)
            }
            return
        }

        if head.method == "PUT" {
            designsIOQueue.async { [weak self] in
                guard let self else { return }
                let payload: HTTPResponsePayload
                do {
                    try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try body.write(to: fileURL, options: .atomic)
                    payload = .json(["saved": true])
                } catch {
                    payload = HTTPResponsePayload(status: 500, reason: "Internal Server Error", body: Data(error.localizedDescription.utf8))
                }
                self.dispatchToMain(clientID, payload: payload)
            }
            return
        }

        sendHTTP(status: 405, reason: "Method Not Allowed", body: Data(), on: client)
    }

    private func handleStaticAsset(head: HTTPRequestHead, urlPath: String, on client: ClientConnection) {
        let decodedPath = urlPath.removingPercentEncoding ?? urlPath
        let trimmed = decodedPath.hasPrefix("/") ? String(decodedPath.dropFirst()) : decodedPath
        let relative = trimmed.isEmpty ? "index.html" : trimmed

        let candidate = rootDirectory.appendingPathComponent(relative).standardizedFileURL
        let rootPrefix = rootDirectory.path.hasSuffix("/") ? rootDirectory.path : rootDirectory.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) || candidate.path == rootDirectory.path else {
            sendHTTP(status: 403, reason: "Forbidden", body: Data("Forbidden".utf8), on: client)
            return
        }

        let clientID = client.id
        let rootDir = rootDirectory
        let isHead = head.method == "HEAD"
        let ifNoneMatch = head.headers["if-none-match"]
        let isHashedAsset = relative.hasPrefix("assets/") || candidate.pathExtension.lowercased() == "wasm"
        let cache = staticCache

        staticIOQueue.async { [weak self] in
            guard let self else { return }
            var resolved = candidate
            var isDir: ObjCBool = false
            let fm = FileManager.default
            if fm.fileExists(atPath: resolved.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    resolved = resolved.appendingPathComponent("index.html")
                }
            } else if resolved.pathExtension.isEmpty {
                resolved = rootDir.appendingPathComponent("index.html")
            }

            guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir), !isDir.boolValue else {
                self.dispatchToMain(clientID, payload: HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Not Found".utf8)))
                return
            }

            let payload = Self.loadStaticPayload(
                fileURL: resolved,
                isHead: isHead,
                ifNoneMatch: ifNoneMatch,
                immutable: isHashedAsset && resolved.lastPathComponent != "index.html",
                cache: cache
            )
            self.dispatchToMain(clientID, payload: payload)
        }
    }

    private nonisolated static func loadStaticPayload(
        fileURL: URL,
        isHead: Bool,
        ifNoneMatch: String?,
        immutable: Bool,
        cache: StaticAssetCache
    ) -> HTTPResponsePayload {
        let key = fileURL.path as NSString
        let cacheControl: String
        if fileURL.lastPathComponent == "index.html" {
            cacheControl = "no-cache"
        } else if immutable {
            cacheControl = "public, max-age=31536000, immutable"
        } else {
            cacheControl = "public, max-age=3600"
        }

        if let cached = cache.object(forKey: key) {
            if let ifNoneMatch, ifNoneMatch == cached.etag {
                return HTTPResponsePayload(
                    status: 304,
                    reason: "Not Modified",
                    contentType: cached.mime,
                    extraHeaders: ["Cache-Control": cacheControl, "ETag": cached.etag],
                    body: Data(),
                    contentLengthOverride: 0
                )
            }
            return HTTPResponsePayload(
                status: 200,
                reason: "OK",
                contentType: cached.mime,
                extraHeaders: ["Cache-Control": cacheControl, "ETag": cached.etag],
                body: isHead ? Data() : cached.data,
                contentLengthOverride: cached.size
            )
        }

        let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let mtime = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let fileSize = values?.fileSize ?? 0
        let etag = "W/\"\(Int64((mtime * 1000).rounded()))-\(fileSize)\""
        let mime = mimeType(for: fileURL.pathExtension)

        if let ifNoneMatch, ifNoneMatch == etag {
            return HTTPResponsePayload(
                status: 304,
                reason: "Not Modified",
                contentType: mime,
                extraHeaders: ["Cache-Control": cacheControl, "ETag": etag],
                body: Data(),
                contentLengthOverride: 0
            )
        }

        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else {
            return HTTPResponsePayload(status: 404, reason: "Not Found", body: Data("Not Found".utf8))
        }

        if data.count <= 512 * 1024 {
            let entry = CachedStaticAsset(data: data, etag: etag, mime: mime, mtime: mtime, size: data.count)
            cache.setObject(entry, forKey: key, cost: data.count)
        }

        return HTTPResponsePayload(
            status: 200,
            reason: "OK",
            contentType: mime,
            extraHeaders: ["Cache-Control": cacheControl, "ETag": etag],
            body: isHead ? Data() : data,
            contentLengthOverride: data.count
        )
    }

    private func sendHTTP(
        status: Int,
        reason: String,
        contentType: String = "text/plain; charset=utf-8",
        extraHeaders: [String: String] = [:],
        body: Data,
        contentLengthOverride: Int? = nil,
        forceClose: Bool = false,
        on client: ClientConnection
    ) {
        let shouldKeepAlive = !forceClose && client.keepAlive
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(contentLengthOverride ?? body.count)\r\n"
        if shouldKeepAlive {
            header += "Connection: keep-alive\r\n"
            header += "Keep-Alive: timeout=15, max=200\r\n"
        } else {
            header += "Connection: close\r\n"
        }
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"
        var response = Data(header.utf8)
        response.append(body)
        let id = client.id
        client.network.send(content: response, completion: .contentProcessed { [weak self] sendError in
            Task { @MainActor [weak self] in
                guard let self, let active = self.connections[id] else { return }
                if sendError != nil || !shouldKeepAlive {
                    self.removeConnection(id)
                } else {
                    active.inFlightHTTP = false
                    if !active.buffer.isEmpty && !active.isWebSocket {
                        self.processHTTPData(for: active)
                    }
                }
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

    private nonisolated static func mimeType(for ext: String) -> String {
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
