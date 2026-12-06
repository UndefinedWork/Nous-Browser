import AppKit
import Foundation

/// Owns the immersive fullscreen Nous OS `NousOSDesktopWindow` lifecycle,
/// `NSApp.presentationOptions` enforcement/restoration, display parameter tracking,
/// and external command routing from `BrowserWindowManager` & `BrowserMainMenu`.
@MainActor
final class NousOSDesktopController: NSObject, NSWindowDelegate {
    let store: NousOSDesktopStore
    private(set) var isActive = false
    var focusedTab: BrowserTab? { store.focusedWindow?.tab }
    var onDidExit: (() -> Void)?

    private static let immersivePresentationOptions: NSApplication.PresentationOptions = [
        .hideDock,
        .hideMenuBar,
        .disableProcessSwitching
    ]

    private var desktopWindow: NousOSDesktopWindow?
    private var rootView: NousOSDesktopRootView?
    private var previousPresentationOptions: NSApplication.PresentationOptions = []
    private var appDidBecomeActiveObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var keyEventMonitor: Any?

    init(
        appearance: BrowserAppearanceSettings,
        preferences: BrowserPreferences,
        history: BrowserHistoryStore,
        storageDirectory: URL = BrowserRuntimePaths.current.directory
            .appendingPathComponent("DesktopOS", isDirectory: true),
        restoreSession: Bool = true
    ) {
        self.store = NousOSDesktopStore(
            appearance: appearance,
            preferences: preferences,
            history: history,
            storageDirectory: storageDirectory,
            restoreSession: restoreSession
        )
        super.init()
        store.onRequestExit = { [weak self] in
            self?.exit()
        }
    }

    // MARK: - Enter / Exit Lifecycle

    func enter(from sourceWindow: NSWindow?) {
        if isActive {
            bringToFront()
            return
        }

        guard let targetScreen = sourceWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        store.prepareForEntry()
        store.appearance.apply()
        previousPresentationOptions = NSApp.presentationOptions

        let window = NousOSDesktopWindow(screen: targetScreen, store: store)
        window.syncAppearance(with: store.appearance)
        window.delegate = self
        window.desktopController = self

        store.updateDesktopSize(targetScreen.frame.size, topSafeAreaInset: targetScreen.safeAreaInsets.top)
        let root = NousOSDesktopRootView(
            frame: CGRect(origin: .zero, size: targetScreen.frame.size),
            store: store
        )
        window.contentView = root

        desktopWindow = window
        rootView = root

        // Attach hostWindow BEFORE any tab loads so NBChromiumView's dialogPresentationWindow is non-nil.
        store.hostWindow = window

        // First launch with no saved windows seeds a welcoming centered Start Page window.
        if store.windows.isEmpty {
            _ = store.seedWelcomeWindow()
        }

        root.syncStage()
        isActive = true

        // True immersive mode: hide Dock & Menu Bar without auto-hide hover reveal,
        // and disable system ⌘Tab process switching so Nous OS owns ⌘Tab window switching.
        NSApp.presentationOptions = Self.immersivePresentationOptions
        installObservers()

        window.setFrame(targetScreen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let focused = store.focusedWindow,
           !focused.isMinimized,
           focused.tab.hasWebContent,
           focused.tab.errorDescription == nil {
            window.makeFirstResponder(focused.tab.webView)
        }
    }

    /// Exits Nous OS cleanly and restores the standard browser.
    /// Invoked ONLY by `store.onRequestExit` from Nous OS Settings.
    func exit() {
        guard isActive else { return }
        isActive = false
        removeObservers()

        NSApp.presentationOptions = previousPresentationOptions.subtracting(Self.immersivePresentationOptions)

        store.dismissOverlay()
        store.persistSession()
        store.shutdownAllWindows()
        store.hostWindow = nil
        store.onStageNeedsSync = nil

        tearDownDesktopWindow()
        onDidExit?()
    }

    func bringToFront() {
        guard isActive, let window = desktopWindow else { return }
        NSApp.presentationOptions = Self.immersivePresentationOptions
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Termination fail-safe: unconditionally resets `NSApp.presentationOptions = []`,
    /// persists the Nous OS session, shuts down all Chromium tabs, and closes the desktop window.
    func shutdownForTermination() {
        NSApp.presentationOptions = []
        removeObservers()
        isActive = false

        store.persistSession()
        store.shutdownAllWindows()
        store.hostWindow = nil
        store.onStageNeedsSync = nil

        tearDownDesktopWindow()
    }

    // MARK: - Command Routing

    func openExternalURLs(_ urls: [URL]) {
        let valid = urls.filter(BrowserModel.canOpenExternalURL)
        guard !valid.isEmpty else { return }

        store.dismissOverlay()
        if store.windows.count == 1,
           let only = store.windows.first,
           !only.isMinimized,
           only.tab.url == nil,
           !only.tab.hasWebContent {
            only.tab.webView.dialogPresentationWindow = store.hostWindow
            only.tab.load(valid[0])
            store.focusWindow(only.id)
            for url in valid.dropFirst() {
                _ = store.openWindow(url: url)
            }
            store.persistSession()
        } else {
            for url in valid {
                _ = store.openWindow(url: url)
            }
        }

        if isActive {
            bringToFront()
        }
    }

    func openNewWindowOrSpotlight() {
        store.dismissOverlay()
        let created = store.openWindow()
        store.focusAddressBar(created.id)
    }

    func focusAddressBarOrSpotlight() {
        if store.activeOverlay != .none {
            store.dismissOverlay()
        }
        if let focused = store.focusedWindow, !focused.isMinimized {
            store.focusAddressBar(focused.id)
        } else {
            store.toggleSpotlight()
        }
    }

    func closeFocusedWindow() {
        if store.activeOverlay != .none {
            store.dismissOverlay()
        } else {
            store.closeFocusedWindow()
        }
    }

    func minimizeFocusedWindow() {
        guard store.activeOverlay == .none else { return }
        store.minimizeFocusedWindow()
    }

    func toggleSpotlight() {
        store.toggleSpotlight()
    }

    func toggleExpose() {
        store.toggleExpose()
    }

    func toggleSettings() {
        store.toggleSettings()
    }

    func revealPage(_ view: NSView) -> Bool {
        guard isActive else { return false }
        let revealed = store.revealPage(view)
        if revealed {
            bringToFront()
        }
        return revealed
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        (sender as? NousOSDesktopWindow)?.isExitingIntentionally == true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if isActive {
            NSApp.presentationOptions = Self.immersivePresentationOptions
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if store.activeOverlay == .windowSwitcher {
            store.cancelWindowSwitcher()
        }
    }

    func windowDidChangeScreen(_ notification: Notification) {
        updateWindowForCurrentScreen()
    }

    // MARK: - Private Helpers

    private func installObservers() {
        removeObservers()
        let center = NotificationCenter.default
        appDidBecomeActiveObserver = center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                NSApp.presentationOptions = Self.immersivePresentationOptions
            }
        }

        screenParametersObserver = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateWindowForCurrentScreen()
            }
        }

        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                self?.handleLocalKeyEvent(event) ?? false
            }
            return consumed ? nil : event
        }
    }

    private func removeObservers() {
        let center = NotificationCenter.default
        if let appDidBecomeActiveObserver {
            center.removeObserver(appDidBecomeActiveObserver)
            self.appDidBecomeActiveObserver = nil
        }
        if let screenParametersObserver {
            center.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        if let keyEventMonitor {
            NSEvent.removeMonitor(keyEventMonitor)
            self.keyEventMonitor = nil
        }
    }

    /// Intercepts `⌘Tab` / `⇧⌘Tab` and switcher navigation before Chromium or AppKit consumes them.
    /// Returns `true` when the event should be swallowed.
    private func handleLocalKeyEvent(_ event: NSEvent) -> Bool {
        guard isActive, let window = desktopWindow, window.attachedSheet == nil else {
            return false
        }
        if let eventWindow = event.window, eventWindow !== window {
            return false
        }

        switch event.type {
        case .flagsChanged:
            if store.activeOverlay == .windowSwitcher, !event.modifierFlags.contains(.command) {
                store.commitWindowSwitcher()
            }
            return false
        case .keyDown:
            let mods = event.modifierFlags.intersection([.command, .shift, .control, .option])
            if event.keyCode == 48 && (mods == .command || mods == [.command, .shift]) {
                store.beginOrCycleWindowSwitcher(reverse: mods.contains(.shift))
                return true
            }
            if store.activeOverlay != .windowSwitcher {
                let captureFlags = event.modifierFlags.intersection(CaptureShortcut.relevant)
                let matchesCapture = CaptureShortcuts.Action.allCases.contains { action in
                    guard let shortcut = CaptureShortcuts.shared.shortcut(action) else { return false }
                    return shortcut.keyCode == event.keyCode && shortcut.flags == captureFlags
                }
                if matchesCapture {
                    if !event.isARepeat {
                        _ = store.handleCaptureShortcut(keyCode: event.keyCode, modifierFlags: event.modifierFlags)
                    }
                    return true
                }
            }
            guard store.activeOverlay == .windowSwitcher else {
                return false
            }
            switch event.keyCode {
            case 53: // Escape
                store.cancelWindowSwitcher()
                return true
            case 36, 76: // Return / Keypad Enter
                store.commitWindowSwitcher()
                return true
            case 123: // Left Arrow
                store.beginOrCycleWindowSwitcher(reverse: true)
                return true
            case 124: // Right Arrow
                store.beginOrCycleWindowSwitcher(reverse: false)
                return true
            case 13 where mods.isEmpty || mods == .command: // W -> close highlighted window
                if store.switcherWindowIDs.indices.contains(store.switcherSelectedIndex) {
                    let targetID = store.switcherWindowIDs[store.switcherSelectedIndex]
                    store.closeWindow(targetID)
                }
                return true
            case 12 where mods.isEmpty || mods == .command: // Q -> ignore while switcher open
                return true
            default:
                return false
            }
        default:
            return false
        }
    }

    private func updateWindowForCurrentScreen() {
        guard isActive, let window = desktopWindow,
              let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }
        window.setFrame(screen.frame, display: true)
        store.updateDesktopSize(screen.frame.size, topSafeAreaInset: screen.safeAreaInsets.top)
        NSApp.presentationOptions = Self.immersivePresentationOptions
        rootView?.syncStage()
    }

    private func tearDownDesktopWindow() {
        rootView?.tearDown()
        rootView = nil
        if let window = desktopWindow {
            window.isExitingIntentionally = true
            window.delegate = nil
            window.desktopController = nil
            window.contentView = nil
            window.close()
        }
        desktopWindow = nil
    }
}
