import AppKit
import Foundation
import Observation
import NousAutomation

/// Coordinates the embedded OpenPencil design studio inside Nous Browser:
/// manages the loopback static/WebSocket server, opens or focuses OpenPencil
/// tabs, and routes MCP design tool calls from Claude, Codex, Antigravity,
/// and Gemini directly to the live canvas.
@MainActor
@Observable
final class OpenPencilManager {
    static let shared = OpenPencilManager()

    /// Canonical internal URL alias (`nous://design`).
    nonisolated static let canonicalURL = URL(string: "nous://design")!
    nonisolated static let editorTitle = "Design Studio"

    private(set) var isServerRunning = false
    private(set) var isEditorConnected = false
    private(set) var lastError: String?

    @ObservationIgnored private var server: OpenPencilServer?
    /// Wired by `BrowserAppDelegate` so private windows or Nous OS can open OpenPencil cleanly.
    @ObservationIgnored var openInRegularWindow: ((URL) -> Void)?

    private init() {}

    /// Whether a URL refers to OpenPencil (either the `nous://open-pencil` alias
    /// or the loopback server URL hosted by Nous Browser).
    nonisolated static func isOpenPencilAlias(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == NativePage.scheme,
              let host = url.host?.lowercased() else { return false }
        return host == "open-pencil" || host == "openpencil" || host == "design"
    }

    func isEditorURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        if Self.isOpenPencilAlias(url) { return true }
        guard let host = url.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost",
              let port = url.port else { return false }
        if let server, server.isRunning, UInt16(port) == server.port { return true }
        return port == Int(OpenPencilServer.defaultPort)
    }

    func ensureStarted() async throws -> URL {
        if let server, server.isRunning, let url = server.baseURL {
            return url
        }
        guard let root = OpenPencilServer.resolveBundleDirectory() else {
            lastError = OpenPencilServer.ServerError.bundleNotFound.localizedDescription
            throw OpenPencilServer.ServerError.bundleNotFound
        }
        let instance = server ?? OpenPencilServer(rootDirectory: root)
        instance.onConnectionStateChanged = { [weak self] connected in
            self?.isEditorConnected = connected
        }
        self.server = instance
        do {
            try await instance.start()
            isServerRunning = instance.isRunning
            isEditorConnected = instance.isEditorConnected
            lastError = nil
            guard let url = instance.baseURL else {
                throw OpenPencilServer.ServerError.failedToStart("Server port unavailable.")
            }
            return url
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    /// Opens OpenPencil in the given browser controller (reusing an existing
    /// OpenPencil tab in the active space if one is already open, or opening a
    /// new tab). Private windows delegate to a regular window so local design
    /// storage and MCP agent control work reliably.
    func open(in controller: BrowserController?) {
        Task { @MainActor in
            do {
                let url = try await ensureStarted()
                if let controller, !controller.model.isPrivate {
                    controller.dismissAddress()
                    openOrFocus(url: url, in: controller.model)
                } else if let openInRegularWindow {
                    openInRegularWindow(url)
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.string("Unable to Open Design Studio")
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    /// Focuses an existing OpenPencil tab in `model` if present, otherwise opens a new tab.
    @discardableResult
    func openOrFocus(url: URL, in model: BrowserModel) -> BrowserTab? {
        if let existing = model.tabs.first(where: { isEditorURL($0.url) }) {
            model.selectTab(existing.id)
            if existing.url != url {
                existing.load(url)
            }
            return existing
        }
        model.newTab(url: url)
        return model.selectedTab
    }

    /// Ensures the OpenPencil editor is running and connected over WebSocket.
    /// Used by MCP `design_*` tools when an AI agent requests design access.
    func ensureConnectedEditor(windows: BrowserWindowManager, autoOpen: Bool) async throws -> BrowserTab? {
        let editorURL = try await ensureStarted()
        if let server, server.isEditorConnected {
            return findExistingEditorTab(in: windows)
        }

        // If an OpenPencil tab already exists (for example hibernated or still loading), select it.
        if let existing = findExistingEditorContextAndTab(in: windows) {
            existing.context.controller.model.selectTab(existing.tab.id)
            existing.tab.loadIfNeeded()
            if existing.tab.url != editorURL {
                existing.tab.load(editorURL)
            }
            windows.activate(existing.context)
            if let server, await server.waitForEditorConnection(timeoutSeconds: 15) {
                return existing.tab
            }
            throw OpenPencilServer.ServerError.editorNotConnected
        }

        guard autoOpen else {
            throw OpenPencilServer.ServerError.editorNotConnected
        }

        guard let context = windows.activeRegularContext ?? windows.newWindow() else {
            throw OpenPencilServer.ServerError.failedToStart("No browser window available to open OpenPencil.")
        }
        context.controller.dismissAddress()
        let tab = openOrFocus(url: editorURL, in: context.controller.model)
        windows.activate(context)
        if let server, await server.waitForEditorConnection(timeoutSeconds: 18) {
            return tab
        }
        throw OpenPencilServer.ServerError.timedOut
    }

    func callRPC(command: String, args: JSONValue = .object([:]), timeoutSeconds: Double = 25) async throws -> JSONValue {
        guard let server, server.isRunning, server.isEditorConnected else {
            throw OpenPencilServer.ServerError.editorNotConnected
        }
        return try await server.sendRPC(command: command, args: args, timeoutSeconds: timeoutSeconds)
    }

    func findExistingEditorTab(in windows: BrowserWindowManager) -> BrowserTab? {
        findExistingEditorContextAndTab(in: windows)?.tab
    }

    private func findExistingEditorContextAndTab(in windows: BrowserWindowManager) -> (context: BrowserWindowContext, tab: BrowserTab)? {
        for context in windows.regularWindows {
            if let tab = context.controller.model.tabs.first(where: { isEditorURL($0.url) }) {
                return (context, tab)
            }
        }
        return nil
    }

    func shutdown() {
        server?.stop()
        server = nil
        isServerRunning = false
        isEditorConnected = false
    }
}
