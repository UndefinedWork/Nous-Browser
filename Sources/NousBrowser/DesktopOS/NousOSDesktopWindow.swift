import AppKit
import Observation
import QuartzCore
import SwiftUI

// MARK: - Immersive Fullscreen Desktop Window

/// Borderless, screen-filling desktop host window for Nous OS.
///
/// Stays at `.normal` window level so `NSOpenPanel` (custom wallpaper import),
/// Chromium file choosers, JS sheets, and `NSMenu` context menus render cleanly above it.
/// Blocks accidental exits via Esc, ⌃⌘F, ⌘W, ⇧⌘W, ⌘M, and standard window commands;
/// closing is allowed ONLY when `isExitingIntentionally == true`.
@MainActor
final class NousOSDesktopWindow: NSWindow {
    weak var desktopController: NousOSDesktopController?
    weak var store: NousOSDesktopStore?
    var isExitingIntentionally = false
    private var fourFingerGestureTracker = NousOSFourFingerGestureTracker()

    init(screen: NSScreen, store: NousOSDesktopStore) {
        self.store = store
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        level = .normal
        collectionBehavior = [.fullScreenNone, .managed, .ignoresCycle]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        isRestorable = false
        hidesOnDeactivate = false
        tabbingMode = .disallowed
        acceptsMouseMovedEvents = true
        syncAppearance(with: store.appearance)
    }

    /// Synchronizes the desktop host window (and all AppKit/NSHostingView layers inside it)
    /// with `BrowserAppearanceSettings`. Leaving `appearance == nil` for `.system` preserves
    /// live macOS appearance inheritance matching regular browser windows.
    func syncAppearance(with settings: BrowserAppearanceSettings) {
        let resolved: NSAppearance? = switch settings.mode {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if appearance?.name != resolved?.name || (appearance == nil) != (resolved == nil) {
            appearance = resolved
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Prevent AppKit from clamping the borderless desktop below the hidden menu bar height.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    // MARK: Exit-Prevention No-Ops

    override func toggleFullScreen(_ sender: Any?) {}
    override func performClose(_ sender: Any?) {}
    override func performMiniaturize(_ sender: Any?) {}
    override func performZoom(_ sender: Any?) {}
    override func cancelOperation(_ sender: Any?) {}

    // MARK: Click-to-Focus & Escape Handling

    override func sendEvent(_ event: NSEvent) {
        if let store {
            switch event.type {
            case .gesture, .beginGesture, .endGesture:
                if attachedSheet == nil {
                    handleIndirectTrackpadGesture(event, store: store)
                }
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                if store.activeOverlay == .none,
                   attachedSheet == nil,
                   let rootView = contentView as? NousOSDesktopRootView {
                    let pointInRoot = rootView.convert(event.locationInWindow, from: nil)
                    if !rootView.isPointInSystemChrome(pointInRoot),
                       let hitWindowID = rootView.windowStageView.windowID(at: pointInRoot),
                       store.focusedWindowID != hitWindowID {
                        // Focus and reorder via sortSubviews BEFORE super.sendEvent so Chromium's
                        // NBChromiumShouldCancelFocus approves focus on the very same click.
                        store.focusWindow(hitWindowID)
                    }
                }
            case .keyDown:
                let mods = event.modifierFlags.intersection([.command, .shift, .control, .option])
                if event.keyCode == 53 && mods.isEmpty && attachedSheet == nil && store.activeOverlay != .none {
                    if store.activeOverlay == .windowSwitcher {
                        store.cancelWindowSwitcher()
                    } else {
                        store.dismissOverlay()
                    }
                    return
                }
            default:
                break
            }
        }
        super.sendEvent(event)
    }

    private func handleIndirectTrackpadGesture(_ event: NSEvent, store: NousOSDesktopStore) {
        if event.type == .endGesture {
            fourFingerGestureTracker.reset()
            return
        }
        let points = event.touches(matching: .touching, in: nil)
            .filter { $0.type == .indirect && !$0.isResting }
            .map(\.normalizedPosition)
        guard let direction = fourFingerGestureTracker.process(normalizedTouches: points) else {
            return
        }
        switch direction {
        case .swipeUp:
            if store.activeOverlay == .none {
                store.toggleExpose()
            }
        case .swipeDown:
            if store.activeOverlay == .expose {
                store.dismissOverlay()
            }
        }
    }

    // MARK: Keyboard Shortcut Interception

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isKeyWindow, attachedSheet == nil, let store else {
            return super.performKeyEquivalent(with: event)
        }
        guard event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }

        let mods = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let keyCode = event.keyCode

        // Escape: dismiss active OS overlay; never exit Nous OS.
        if keyCode == 53 && mods.isEmpty {
            if store.activeOverlay == .windowSwitcher {
                store.cancelWindowSwitcher()
                return true
            }
            if store.activeOverlay != .none {
                store.dismissOverlay()
                return true
            }
            // Allow HTML5 video fullscreen or inline controls to receive Esc.
            return super.performKeyEquivalent(with: event)
        }

        // ⌘Tab / ⇧⌘Tab: cycle Nous OS floating windows in MRU order.
        if keyCode == 48 && (mods == .command || mods == [.command, .shift]) {
            store.beginOrCycleWindowSwitcher(reverse: mods.contains(.shift))
            return true
        }

        // User-configured Screenshot / Record Screen / Capture Page shortcuts.
        if store.activeOverlay != .windowSwitcher {
            let captureFlags = event.modifierFlags.intersection(CaptureShortcut.relevant)
            let matchesCapture = CaptureShortcuts.Action.allCases.contains { action in
                guard let shortcut = CaptureShortcuts.shared.shortcut(action) else { return false }
                return shortcut.keyCode == keyCode && shortcut.flags == captureFlags
            }
            if matchesCapture {
                if !event.isARepeat {
                    _ = store.handleCaptureShortcut(keyCode: keyCode, modifierFlags: event.modifierFlags)
                }
                return true
            }
        }

        // Swallow ⌃⌘F (never toggle native Space fullscreen).
        if mods == [.command, .control] && chars == "f" {
            return true
        }

        // Swallow ⇧⌘W (never close desktop window).
        if mods == [.command, .shift] && chars == "w" {
            return true
        }

        // Swallow ⇧⌘N (private windows disabled while in Nous OS).
        if mods == [.command, .shift] && chars == "n" {
            return true
        }

        // ⌘, -> Toggle Nous OS Settings.
        if mods == .command && chars == "," {
            store.toggleSettings()
            return true
        }

        // ⌘K -> Toggle Spotlight.
        if mods == .command && chars == "k" {
            store.toggleSpotlight()
            return true
        }

        // ⌃↑ or ⌘↑ -> Toggle Exposé (Mission Control).
        if keyCode == 126 {
            if mods == .control {
                store.toggleExpose()
                return true
            }
            if mods == .command && (store.activeOverlay != .none || !(firstResponder is NSText)) {
                store.toggleExpose()
                return true
            }
        }

        // ⌘W -> Dismiss overlay or close focused floating window (never close desktop).
        if mods == .command && chars == "w" {
            if store.activeOverlay != .none {
                store.dismissOverlay()
            } else {
                store.closeFocusedWindow()
            }
            return true
        }

        // ⌘M -> Minimize focused floating window (never miniaturize desktop).
        if mods == .command && chars == "m" {
            if store.activeOverlay == .none {
                store.minimizeFocusedWindow()
            }
            return true
        }

        // ⌘T / ⌘N -> Open a new floating window (discard key repeats).
        if mods == .command && (chars == "t" || chars == "n") {
            guard !event.isARepeat else { return true }
            if let desktopController {
                desktopController.openNewWindowOrSpotlight()
            } else {
                store.dismissOverlay()
                let created = store.openWindow()
                store.focusAddressBar(created.id)
            }
            return true
        }

        // ⌘L -> Focus address bar of focused window or open Spotlight.
        if mods == .command && chars == "l" {
            if let desktopController {
                desktopController.focusAddressBarOrSpotlight()
            } else if let focused = store.focusedWindow, !focused.isMinimized {
                store.dismissOverlay()
                store.focusAddressBar(focused.id)
            } else {
                store.toggleSpotlight()
            }
            return true
        }

        // Focused floating web window shortcuts when no modal overlay is active.
        if store.activeOverlay == .none, let focused = store.focusedWindow {
            if mods == .command {
                switch chars {
                case "r":
                    store.reload(focused.id, bypassingCache: false)
                    return true
                case "[":
                    store.goBack(focused.id)
                    return true
                case "]":
                    store.goForward(focused.id)
                    return true
                case "=", "+":
                    store.zoomIn(focused.id)
                    return true
                case "-":
                    store.zoomOut(focused.id)
                    return true
                case "0":
                    store.resetZoom(focused.id)
                    return true
                case "d":
                    if focused.tab.hasWebContent {
                        store.toggleBookmark(focused.id)
                        return true
                    }
                case "p":
                    if focused.tab.hasWebContent {
                        focused.tab.webView.printPage()
                        return true
                    }
                case ".":
                    if focused.tab.isLoading {
                        store.stopLoading(focused.id)
                        return true
                    }
                default:
                    break
                }
            } else if mods == [.command, .shift] {
                switch chars {
                case "r":
                    store.reload(focused.id, bypassingCache: true)
                    return true
                case "+":
                    store.zoomIn(focused.id)
                    return true
                case "c":
                    if focused.tab.url != nil {
                        _ = store.copyURL(focused.id)
                        return true
                    }
                default:
                    break
                }
            }
        }

        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - Root Desktop Layer Hierarchy

/// Exact 7-layer AppKit hierarchy inside the single fullscreen Nous OS `NSWindow`, bottom-to-top:
/// 1. `wallpaperHost`
/// 2. `snapPreviewHost` (non-hit-testing)
/// 3. `windowStageView` (floating Chromium windows reordered via `sortSubviews`)
/// 4. `topBarHost` (compact top bar rect only)
/// 5. `dockHost` (compact bottom-center Dock rect only)
/// 6. `modalOverlayHost` (hidden when `activeOverlay == .none`)
/// 7. `toastHost` (non-hit-testing)
@MainActor
final class NousOSDesktopRootView: NSView {
    private unowned let store: NousOSDesktopStore

    let wallpaperHost: NousOSWallpaperHostingView
    let snapPreviewHost: NousOSPassthroughHostingView<NousOSSnapPreviewView>
    let windowStageView: NousOSWindowStageView
    let topBarHost: NSHostingView<NousOSTopBarView>
    let dockHost: NousOSDockHostingView
    let modalOverlayHost: NSHostingView<NousOSModalOverlayView>
    let toastHost: NousOSPassthroughHostingView<NousOSToastView>

    private var lastOverlay: NousOSOverlay = .none
    private var isObservationActive = true

    override var isFlipped: Bool { true }

    init(frame frameRect: NSRect, store: NousOSDesktopStore) {
        self.store = store
        self.wallpaperHost = NousOSWallpaperHostingView(store: store)
        self.snapPreviewHost = NousOSPassthroughHostingView(rootView: NousOSSnapPreviewView(store: store))
        self.windowStageView = NousOSWindowStageView(frame: CGRect(origin: .zero, size: frameRect.size), store: store)
        self.topBarHost = NSHostingView(rootView: NousOSTopBarView(store: store))
        self.dockHost = NousOSDockHostingView(store: store)
        self.modalOverlayHost = NSHostingView(rootView: NousOSModalOverlayView(store: store))
        self.toastHost = NousOSPassthroughHostingView(rootView: NousOSToastView(store: store))
        super.init(frame: frameRect)

        wantsLayer = true
        autoresizingMask = [.width, .height]
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = false

        wallpaperHost.allowedTouchTypes = [.indirect]
        wallpaperHost.wantsRestingTouches = false
        windowStageView.allowedTouchTypes = [.indirect]
        windowStageView.wantsRestingTouches = false
        modalOverlayHost.allowedTouchTypes = [.indirect]
        modalOverlayHost.wantsRestingTouches = false

        configureFullBoundsLayer(wallpaperHost)
        configureFullBoundsLayer(snapPreviewHost)
        configureFullBoundsLayer(windowStageView)
        configureCompactChromeLayer(topBarHost)
        configureCompactChromeLayer(dockHost)
        configureFullBoundsLayer(modalOverlayHost)
        configureFullBoundsLayer(toastHost)

        // Strict bottom-to-top layering order.
        addSubview(wallpaperHost)
        addSubview(snapPreviewHost)
        addSubview(windowStageView)
        addSubview(topBarHost)
        addSubview(dockHost)
        addSubview(modalOverlayHost)
        addSubview(toastHost)

        store.onStageNeedsSync = { [weak self] in
            self?.syncStage()
        }

        syncStage()
        observeStoreChanges()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(frame:store:)")
    }

    override func layout() {
        super.layout()
        let full = bounds
        wallpaperHost.frame = full
        snapPreviewHost.frame = full
        windowStageView.frame = full
        modalOverlayHost.frame = full
        toastHost.frame = full
        layoutSystemChrome()
    }

    func isPointInSystemChrome(_ pointInRoot: NSPoint) -> Bool {
        if !topBarHost.isHidden && topBarHost.frame.contains(pointInRoot) {
            return true
        }
        if !dockHost.isHidden && dockHost.frame.contains(pointInRoot) {
            let localInDock = dockHost.convert(pointInRoot, from: self)
            return dockHost.isPointInInteractiveDockArea(localInDock)
        }
        return false
    }

    func syncStage() {
        (window as? NousOSDesktopWindow)?.syncAppearance(with: store.appearance)

        let overlay = store.activeOverlay
        let overlayChanged = overlay != lastOverlay
        let exitedModalOverlay = overlayChanged && lastOverlay != .none && overlay == .none
        lastOverlay = overlay

        modalOverlayHost.isHidden = (overlay == .none)
        // Hide the Dock during Exposé (matching macOS Mission Control) so Exposé's bottom toolbar never collides with it.
        dockHost.isHidden = (overlay == .expose)
        // During Exposé, hide windowStageView (WasHidden) once fresh snapshots have been captured
        // so SwiftUI renders cached snapshots at 120fps without racing Chromium's capturePNG.
        windowStageView.isHidden = (overlay == .expose && !store.isCapturingExposeSnapshots)

        windowStageView.sync(with: store)
        layoutSystemChrome()

        if exitedModalOverlay,
           let focused = store.focusedWindow,
           !focused.isMinimized,
           focused.tab.hasWebContent,
           focused.tab.errorDescription == nil,
           let hostWindow = window {
            hostWindow.makeFirstResponder(focused.tab.webView)
        }
    }

    func tearDown() {
        isObservationActive = false
        windowStageView.tearDown()
    }

    private func layoutSystemChrome() {
        let topBarHeight: CGFloat = 44
        let topBarY: CGFloat = store.topSafeAreaInset > 0 ? 6 : 8
        topBarHost.frame = CGRect(x: 0, y: topBarY, width: bounds.width, height: topBarHeight)

        // Span full desktop width flush to the bottom so SwiftUI's centered Dock capsule and
        // per-button hover tooltips are NEVER clipped; `NousOSDockHostingView.hitTest` restricts
        // pointer hits strictly to the live Dock capsule rect reported via `store.dockCapsuleSize`.
        let iconSize = CGFloat(NousOSDesktopSettings.clampDockIconSize(store.settings.dockIconSize))
        let dockHostHeight = max(136, iconSize + 84)
        dockHost.frame = CGRect(
            x: 0,
            y: max(0, bounds.height - dockHostHeight),
            width: bounds.width,
            height: dockHostHeight
        )
    }

    private func configureFullBoundsLayer(_ view: NSView) {
        view.wantsLayer = true
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        if let hosting = view as? NSHostingView<NousOSWallpaperHostView> {
            hosting.sizingOptions = []
        } else if let hosting = view as? NSHostingView<NousOSSnapPreviewView> {
            hosting.sizingOptions = []
        } else if let hosting = view as? NSHostingView<NousOSModalOverlayView> {
            hosting.sizingOptions = []
        } else if let hosting = view as? NSHostingView<NousOSToastView> {
            hosting.sizingOptions = []
        }
    }

    private func configureCompactChromeLayer(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.masksToBounds = false
        view.layer?.backgroundColor = nil
        if let top = view as? NSHostingView<NousOSTopBarView> {
            top.sizingOptions = []
        } else if let dock = view as? NSHostingView<NousOSDockView> {
            dock.sizingOptions = []
        }
    }

    private func observeStoreChanges() {
        guard isObservationActive else { return }
        withObservationTracking {
            _ = store.appearance.mode
            _ = store.activeOverlay
            _ = store.windowOrder
            _ = store.focusedWindowID
            _ = store.settings.dockIconSize
            for item in store.windows {
                _ = item.frame
                _ = item.isMinimized
                _ = item.tab.hasWebContent
                _ = item.tab.errorDescription
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObservationActive else { return }
                self.syncStage()
                self.observeStoreChanges()
            }
        }
    }
}

// MARK: - Hosting View Helpers

/// Non-hit-testing `NSHostingView` for passive overlays (snap preview, toasts).
@MainActor
final class NousOSPassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Wallpaper host providing left-click focus clear and desktop right-click context menu
/// on empty wallpaper areas (never includes an Exit action outside Settings).
@MainActor
final class NousOSWallpaperHostingView: NSHostingView<NousOSWallpaperHostView> {
    private unowned let store: NousOSDesktopStore

    init(store: NousOSDesktopStore) {
        self.store = store
        super.init(rootView: NousOSWallpaperHostView(store: store))
        sizingOptions = []
    }

    @available(*, unavailable)
    required init(rootView: NousOSWallpaperHostView) {
        fatalError("Use init(store:)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(store:)")
    }

    override func mouseDown(with event: NSEvent) {
        if store.activeOverlay == .none {
            // Clicking empty desktop clears text-field editing focus cleanly.
            if window?.firstResponder is NSText {
                window?.makeFirstResponder(nil)
            }
        }
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard store.activeOverlay == .none else { return nil }
        return makeDesktopContextMenu()
    }

    private func makeDesktopContextMenu() -> NSMenu {
        let menu = NSMenu(title: "Nous OS")
        menu.autoenablesItems = false

        let hasWindows = !store.windows.isEmpty

        menu.addItem(makeMenuItem(
            title: L10n.string("New Web Window"),
            symbol: "plus.rectangle.on.rectangle",
            action: #selector(contextNewWindow)
        ))
        menu.addItem(makeMenuItem(
            title: L10n.string("Spotlight"),
            symbol: "magnifyingglass",
            action: #selector(contextToggleSpotlight)
        ))
        menu.addItem(makeMenuItem(
            title: L10n.string("Exposé"),
            symbol: "rectangle.3.group",
            action: #selector(contextToggleExpose)
        ))

        menu.addItem(.separator())

        let tileItem = makeMenuItem(
            title: L10n.string("Tile Windows"),
            symbol: "rectangle.split.2x2",
            action: #selector(contextTileWindows)
        )
        tileItem.isEnabled = hasWindows
        menu.addItem(tileItem)

        let cascadeItem = makeMenuItem(
            title: L10n.string("Cascade Windows"),
            symbol: "square.stack.3d.down.right",
            action: #selector(contextCascadeWindows)
        )
        cascadeItem.isEnabled = hasWindows
        menu.addItem(cascadeItem)

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(
            title: L10n.string("Change Wallpaper…"),
            symbol: "photo.on.rectangle.angled",
            action: #selector(contextChangeWallpaper)
        ))
        menu.addItem(makeMenuItem(
            title: L10n.string("System Settings…"),
            symbol: "gearshape",
            action: #selector(contextOpenSettings)
        ))

        return menu
    }

    private func makeMenuItem(title: String, symbol: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    @objc private func contextNewWindow() {
        let created = store.openWindow()
        store.focusAddressBar(created.id)
    }

    @objc private func contextToggleSpotlight() {
        store.toggleSpotlight()
    }

    @objc private func contextToggleExpose() {
        store.toggleExpose()
    }

    @objc private func contextTileWindows() {
        store.tileAllWindows()
    }

    @objc private func contextCascadeWindows() {
        store.cascadeWindows()
    }

    @objc private func contextChangeWallpaper() {
        NousOSSettingsNavigation.shared.selectedTab = .wallpaper
        store.activeOverlay = .settings
    }

    @objc private func contextOpenSettings() {
        store.activeOverlay = .settings
    }
}

/// Full-width bottom Dock host that restricts pointer hit-testing strictly to the live
/// horizontally centered Dock capsule rect (`store.dockCapsuleSize` + `NousOSDesign.dockBottomInset`),
/// so every Dock button is 1:1 clickable with zero clipping while clicks outside the capsule
/// pass cleanly through to desktop windows and wallpaper underneath.
@MainActor
final class NousOSDockHostingView: NSHostingView<NousOSDockView> {
    private unowned let store: NousOSDesktopStore

    init(store: NousOSDesktopStore) {
        self.store = store
        super.init(rootView: NousOSDockView(store: store))
        sizingOptions = []
    }

    @available(*, unavailable)
    required init(rootView: NousOSDockView) {
        fatalError("Use init(store:)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(store:)")
    }

    /// Returns the exact Dock capsule bounding rect in this view's own `bounds` coordinates.
    func interactiveCapsuleRectInBounds() -> CGRect {
        let reported = store.dockCapsuleSize
        let capsuleSize: CGSize
        if reported.width.isFinite, reported.height.isFinite,
           reported.width > 10, reported.height > 10 {
            capsuleSize = reported
        } else {
            let iconSize = CGFloat(NousOSDesktopSettings.clampDockIconSize(store.settings.dockIconSize))
            let fallbackHeight = iconSize + 22
            let fitting = fittingSize
            let fallbackWidth = (fitting.width.isFinite && fitting.width > 10)
                ? min(bounds.width, fitting.width)
                : min(bounds.width, 640)
            capsuleSize = CGSize(width: fallbackWidth, height: fallbackHeight)
        }

        let bottomInset = NousOSDesign.dockBottomInset
        let width = min(bounds.width, capsuleSize.width)
        let height = min(bounds.height, capsuleSize.height)
        let x = (bounds.width - width) / 2
        let y: CGFloat = isFlipped
            ? max(0, bounds.height - bottomInset - height)
            : bottomInset
        return CGRect(x: x, y: y, width: width, height: height)
    }

    func isPointInInteractiveDockArea(_ localPoint: NSPoint) -> Bool {
        interactiveCapsuleRectInBounds().contains(localPoint)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0 else { return nil }
        let local = convert(point, from: superview)
        guard isPointInInteractiveDockArea(local) else { return nil }
        return super.hitTest(point)
    }
}

// MARK: - Window Stage (In-Place Z-Order via sortSubviews)

/// Manages one `NousOSFloatingWindowView` per open window and reorders z-order IN PLACE
/// via `NSView.sortSubviews(_:context:)` — never detaching live Chromium views.
@MainActor
final class NousOSWindowStageView: NSView {
    private unowned let store: NousOSDesktopStore
    private var floatingViews: [UUID: NousOSFloatingWindowView] = [:]

    override var isFlipped: Bool { true }

    init(frame frameRect: NSRect, store: NousOSDesktopStore) {
        self.store = store
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(frame:store:)")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0 else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        for subview in subviews.reversed() where !subview.isHidden {
            if let hit = subview.hitTest(local) {
                return hit
            }
        }
        return nil
    }

    func windowID(at pointInRoot: NSPoint) -> UUID? {
        guard !isHidden else { return nil }
        let local = convert(pointInRoot, from: superview)
        for subview in subviews.reversed() {
            guard let floating = subview as? NousOSFloatingWindowView,
                  !floating.isHidden,
                  floating.frame.contains(local) else { continue }
            return floating.windowID
        }
        return nil
    }

    func sync(with store: NousOSDesktopStore) {
        let liveIDs = Set(store.windows.map(\.id))

        // Remove closed windows.
        for (id, view) in floatingViews where !liveIDs.contains(id) {
            view.detach()
            view.removeFromSuperview()
            floatingViews.removeValue(forKey: id)
        }

        // Create newly opened windows.
        for item in store.windows where floatingViews[item.id] == nil {
            let view = NousOSFloatingWindowView(store: store, item: item)
            floatingViews[item.id] = view
            addSubview(view)
        }

        // Assign zRank from bottom-to-top windowOrder.
        var rankByID: [UUID: Int] = [:]
        for (idx, id) in store.windowOrder.enumerated() {
            rankByID[id] = idx
        }
        var fallbackRank = store.windowOrder.count
        for item in store.windows where rankByID[item.id] == nil {
            rankByID[item.id] = fallbackRank
            fallbackRank += 1
        }

        for item in store.windows {
            guard let view = floatingViews[item.id] else { continue }
            view.zRank = rankByID[item.id] ?? 0
            let isActive = (item.id == store.focusedWindowID) && !item.isMinimized
            view.apply(item: item, isActive: isActive)
        }

        // Reorder IN PLACE via NSView.sortSubviews — NEVER removeFromSuperview + addSubview.
        if needsZOrderSort() {
            sortSubviews({ lhs, rhs, _ in
                MainActor.assumeIsolated {
                    let leftRank = (lhs as? NousOSFloatingWindowView)?.zRank ?? Int.min
                    let rightRank = (rhs as? NousOSFloatingWindowView)?.zRank ?? Int.min
                    if leftRank < rightRank { return .orderedAscending }
                    if leftRank > rightRank { return .orderedDescending }
                    return .orderedSame
                }
            }, context: nil)
        }
    }

    func tearDown() {
        for view in floatingViews.values {
            view.detach()
            view.removeFromSuperview()
        }
        floatingViews.removeAll()
    }

    private func needsZOrderSort() -> Bool {
        var previousRank = Int.min
        for subview in subviews {
            guard let floating = subview as? NousOSFloatingWindowView else { continue }
            if floating.zRank < previousRank {
                return true
            }
            previousRank = floating.zRank
        }
        return false
    }
}

// MARK: - Floating Window Card Anatomy

/// Flipped container view (`isFlipped == true`, top-left origin) used inside floating window cards
/// so `y = 0..<44` is strictly the Liquid Glass titlebar and `y = 44..<height` is `webContainer`
/// flush to the bottom edge.
@MainActor
final class NousOSFlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

/// One floating macOS-style Liquid Glass window container with:
/// - `shadowContainer`: explicit rounded `CGPath` shadow path for zero-cost 120fps drag/resize
/// - `clippedSurface`: flipped continuous 26pt rounded clip hosting `chromeHost`, `webContainer`, and `rimOverlayView`
/// - `resizeEdgeView`: topmost 6pt edge / 14pt L-corner 8-way resize hit ring with native cursors
@MainActor
final class NousOSFloatingWindowView: NSView {
    let windowID: UUID
    var zRank: Int = 0

    private unowned let store: NousOSDesktopStore
    private weak var tab: BrowserTab?

    let shadowContainer: NousOSFlippedContainerView
    let clippedSurface: NousOSFlippedContainerView
    private let chromeHost: NSHostingView<NousOSWindowChromeView>
    let webContainer: NousOSFlippedContainerView
    private let rimOverlayView: NousOSWindowRimOverlayView
    private let resizeEdgeView: NousOSResizeEdgeView

    private var isActiveWindow = false

    override var isFlipped: Bool { true }

    init(store: NousOSDesktopStore, item: NousOSWindowItem) {
        self.windowID = item.id
        self.store = store
        self.tab = item.tab

        self.shadowContainer = NousOSFlippedContainerView(frame: CGRect(origin: .zero, size: item.frame.size))
        self.clippedSurface = NousOSFlippedContainerView(frame: CGRect(origin: .zero, size: item.frame.size))
        self.chromeHost = NSHostingView(rootView: NousOSWindowChromeView(store: store, windowID: item.id))
        self.webContainer = NousOSFlippedContainerView(frame: .zero)
        self.rimOverlayView = NousOSWindowRimOverlayView(frame: CGRect(origin: .zero, size: item.frame.size))
        self.resizeEdgeView = NousOSResizeEdgeView(store: store, windowID: item.id)

        super.init(frame: item.frame)

        wantsLayer = true
        layer?.masksToBounds = false
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = false

        shadowContainer.wantsLayer = true
        shadowContainer.layer?.masksToBounds = false
        shadowContainer.autoresizingMask = [.width, .height]

        clippedSurface.wantsLayer = true
        clippedSurface.layer?.masksToBounds = true
        clippedSurface.layer?.cornerRadius = NousOSDesign.windowCornerRadius
        clippedSurface.layer?.cornerCurve = .continuous
        clippedSurface.autoresizingMask = [.width, .height]

        chromeHost.wantsLayer = true
        chromeHost.sizingOptions = []
        chromeHost.autoresizingMask = [.width, .height]

        webContainer.wantsLayer = true
        webContainer.layer?.masksToBounds = true

        rimOverlayView.autoresizingMask = [.width, .height]
        resizeEdgeView.autoresizingMask = [.width, .height]

        // Mount webView once inside webContainer.
        let webView = item.tab.webView
        webView.autoresizingMask = [.width, .height]
        if webView.superview !== webContainer {
            webView.removeFromSuperview()
            webView.frame = webContainer.bounds
            webContainer.addSubview(webView)
        } else if webView.frame != webContainer.bounds {
            webView.frame = webContainer.bounds
        }

        clippedSurface.addSubview(chromeHost)
        clippedSurface.addSubview(webContainer)
        clippedSurface.addSubview(rimOverlayView)
        shadowContainer.addSubview(clippedSurface)

        addSubview(shadowContainer)
        addSubview(resizeEdgeView)

        layoutSublayersAndFrames()
        apply(item: item, isActive: item.id == store.focusedWindowID && !item.isMinimized)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(store:item:)")
    }

    override func layout() {
        super.layout()
        layoutSublayersAndFrames()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateShadowAppearance()
        rimOverlayView.needsDisplay = true
    }

    func apply(item: NousOSWindowItem, isActive: Bool) {
        if frame != item.frame {
            frame = item.frame
            layoutSublayersAndFrames()
        }

        if isHidden != item.isMinimized {
            isHidden = item.isMinimized
        }

        let shouldShowWeb = !item.isMinimized && item.tab.hasWebContent && item.tab.errorDescription == nil
        if webContainer.isHidden == shouldShowWeb {
            webContainer.isHidden = !shouldShowWeb
        }
        let webView = item.tab.webView
        if webView.superview !== webContainer {
            webView.removeFromSuperview()
            webView.frame = webContainer.bounds
            webContainer.addSubview(webView)
        } else if webView.frame != webContainer.bounds {
            webView.frame = webContainer.bounds
        }
        if webView.isHidden == shouldShowWeb {
            webView.isHidden = !shouldShowWeb
        }

        if isActiveWindow != isActive {
            isActiveWindow = isActive
            rimOverlayView.isActive = isActive
            updateShadowAppearance()
        }
    }

    func detach() {
        if let webView = tab?.webView, webView.superview === webContainer {
            webView.removeFromSuperview()
        }
    }

    private func layoutSublayersAndFrames() {
        let full = bounds
        shadowContainer.frame = full
        clippedSurface.frame = full
        chromeHost.frame = full

        let titleHeight = NousOSLayoutEngine.titleBarHeight
        let webFrame = CGRect(
            x: 0,
            y: titleHeight,
            width: full.width,
            height: max(0, full.height - titleHeight)
        )
        webContainer.frame = webFrame
        if let webView = tab?.webView, webView.superview === webContainer {
            webView.frame = webContainer.bounds
        }

        rimOverlayView.frame = full
        resizeEdgeView.frame = full
        updateShadowPath()
    }

    private func updateShadowPath() {
        guard let shadowLayer = shadowContainer.layer else { return }
        let rect = shadowContainer.bounds
        guard rect.width > 0, rect.height > 0 else {
            shadowLayer.shadowPath = nil
            return
        }
        let radius = min(NousOSDesign.windowCornerRadius, rect.width / 2, rect.height / 2)
        shadowLayer.shadowPath = CGPath(
            roundedRect: rect,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
    }

    private func updateShadowAppearance() {
        guard let shadowLayer = shadowContainer.layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        shadowLayer.shadowColor = NSColor.black.cgColor
        if isActiveWindow {
            shadowLayer.shadowOpacity = isDark ? 0.54 : 0.28
            shadowLayer.shadowRadius = 28
            shadowLayer.shadowOffset = CGSize(width: 0, height: -14)
        } else {
            shadowLayer.shadowOpacity = isDark ? 0.30 : 0.14
            shadowLayer.shadowRadius = 14
            shadowLayer.shadowOffset = CGSize(width: 0, height: -6)
        }
        updateShadowPath()
    }
}

// MARK: - Window Rim Overlay (Non-Hit-Testing)

/// Draws the specular active/inactive continuous rounded border over the entire floating card.
@MainActor
private final class NousOSWindowRimOverlayView: NSView {
    var isActive: Bool = false {
        didSet {
            if oldValue != isActive { needsDisplay = true }
        }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 2, bounds.height > 2 else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let radius = NousOSDesign.windowCornerRadius

        // Subtle outer contrast stroke.
        let outerInset: CGFloat = 0.25
        let outerPath = NSBezierPath(
            roundedRect: bounds.insetBy(dx: outerInset, dy: outerInset),
            xRadius: max(0, radius - outerInset),
            yRadius: max(0, radius - outerInset)
        )
        let outerColor: NSColor = switch (isDark, isActive) {
        case (true, true): NSColor.black.withAlphaComponent(0.42)
        case (true, false): NSColor.black.withAlphaComponent(0.26)
        case (false, true): NSColor.black.withAlphaComponent(0.14)
        case (false, false): NSColor.black.withAlphaComponent(0.08)
        }
        outerColor.setStroke()
        outerPath.lineWidth = 0.5
        outerPath.stroke()

        // Specular Liquid Glass inner rim stroke.
        let lineWidth = NousOSDesign.windowRimWidth(isActive: isActive)
        let innerInset = lineWidth / 2 + 0.5
        let innerPath = NSBezierPath(
            roundedRect: bounds.insetBy(dx: innerInset, dy: innerInset),
            xRadius: max(0, radius - innerInset),
            yRadius: max(0, radius - innerInset)
        )
        let rimColor: NSColor = switch (isDark, isActive) {
        case (true, true): NSColor.white.withAlphaComponent(0.28)
        case (true, false): NSColor.white.withAlphaComponent(0.13)
        case (false, true): NSColor.white.withAlphaComponent(0.68)
        case (false, false): NSColor.white.withAlphaComponent(0.36)
        }
        rimColor.setStroke()
        innerPath.lineWidth = lineWidth
        innerPath.stroke()
    }
}

// MARK: - 8-Way Edge & Corner Resize Ring

/// Topmost floating-window view whose `hitTest` returns `self` ONLY within the 6pt edge / 14pt L-corner ring
/// and returns `nil` everywhere inside, driving smooth 8-way AppKit resize + native macOS resize cursors.
@MainActor
private final class NousOSResizeEdgeView: NSView {
    private enum Edge {
        case left, right, top, bottom
        case topLeft, topRight, bottomLeft, bottomRight

        var includesLeft: Bool { self == .left || self == .topLeft || self == .bottomLeft }
        var includesRight: Bool { self == .right || self == .topRight || self == .bottomRight }
        var includesTop: Bool { self == .top || self == .topLeft || self == .topRight }
        var includesBottom: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }

        var cursor: NSCursor {
            switch self {
            case .left: .frameResize(position: .left, directions: .all)
            case .right: .frameResize(position: .right, directions: .all)
            case .top: .frameResize(position: .top, directions: .all)
            case .bottom: .frameResize(position: .bottom, directions: .all)
            case .topLeft: .frameResize(position: .topLeft, directions: .all)
            case .topRight: .frameResize(position: .topRight, directions: .all)
            case .bottomLeft: .frameResize(position: .bottomLeft, directions: .all)
            case .bottomRight: .frameResize(position: .bottomRight, directions: .all)
            }
        }
    }

    private static let edgeWidth: CGFloat = 6
    private static let cornerReach: CGFloat = 14

    private unowned let store: NousOSDesktopStore
    private let windowID: UUID

    private var trackingArea: NSTrackingArea?
    private var hoveredEdge: Edge?
    private var activeEdge: Edge?
    private var dragStartMouseScreen: NSPoint = .zero
    private var dragStartFrame: CGRect = .zero

    override var isFlipped: Bool { true }

    init(store: NousOSDesktopStore, windowID: UUID) {
        self.store = store
        self.windowID = windowID
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(store:windowID:)")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0 else { return nil }
        let local = convert(point, from: superview)
        return edge(at: local) != nil ? self : nil
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(for: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        guard activeEdge == nil else { return }
        if hoveredEdge != nil {
            hoveredEdge = nil
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let edge = edge(at: local),
              let item = store.window(windowID) else {
            super.mouseDown(with: event)
            return
        }
        store.focusWindow(windowID)
        activeEdge = edge
        dragStartMouseScreen = NSEvent.mouseLocation
        dragStartFrame = item.frame
        edge.cursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let edge = activeEdge else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - dragStartMouseScreen.x
        // Flip Y from AppKit screen coordinates (+up) to flipped desktop coordinates (+down).
        let dy = -(current.y - dragStartMouseScreen.y)

        let work = store.workArea
        let minW = min(NousOSLayoutEngine.minimumWindowSize.width, work.width)
        let minH = min(NousOSLayoutEngine.minimumWindowSize.height, work.height)

        var minX = dragStartFrame.minX
        var maxX = dragStartFrame.maxX
        var minY = dragStartFrame.minY
        var maxY = dragStartFrame.maxY

        if edge.includesLeft {
            minX = max(work.minX, min(maxX - minW, dragStartFrame.minX + dx))
        }
        if edge.includesRight {
            maxX = min(work.maxX, max(minX + minW, dragStartFrame.maxX + dx))
        }
        if edge.includesTop {
            minY = max(work.minY, min(maxY - minH, dragStartFrame.minY + dy))
        }
        if edge.includesBottom {
            maxY = min(work.maxY, max(minY + minH, dragStartFrame.maxY + dy))
        }

        let resized = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        store.resizeWindow(windowID, to: resized)
        edge.cursor.set()
    }

    override func mouseUp(with event: NSEvent) {
        activeEdge = nil
        updateCursor(for: event)
    }

    private func updateCursor(for event: NSEvent) {
        if let activeEdge {
            activeEdge.cursor.set()
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        let detected = edge(at: local)
        hoveredEdge = detected
        if let detected {
            detected.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    /// Returns an 8-way resize edge ONLY for points inside the outer 6pt perimeter ring,
    /// classifying L-shaped 14pt corner bands cleanly without touching interior controls.
    private func edge(at point: NSPoint) -> Edge? {
        guard bounds.contains(point) else { return nil }
        let w = bounds.width
        let h = bounds.height
        let onLeft = point.x <= Self.edgeWidth
        let onRight = point.x >= w - Self.edgeWidth
        let onTop = point.y <= Self.edgeWidth
        let onBottom = point.y >= h - Self.edgeWidth

        guard onLeft || onRight || onTop || onBottom else { return nil }

        let nearLeft = point.x <= Self.cornerReach
        let nearRight = point.x >= w - Self.cornerReach
        let nearTop = point.y <= Self.cornerReach
        let nearBottom = point.y >= h - Self.cornerReach

        if nearLeft && nearTop { return .topLeft }
        if nearRight && nearTop { return .topRight }
        if nearLeft && nearBottom { return .bottomLeft }
        if nearRight && nearBottom { return .bottomRight }
        if onLeft { return .left }
        if onRight { return .right }
        if onTop { return .top }
        if onBottom { return .bottom }
        return nil
    }
}

// MARK: - Titlebar Drag Handle (Screen-Space AppKit Drag)

/// AppKit screen-space `NSEvent.mouseLocation` titlebar drag + double-click maximize handle
/// for zero SwiftUI gesture feedback jitter.
struct NousOSDragHandleView: NSViewRepresentable {
    let store: NousOSDesktopStore
    let windowID: UUID

    func makeNSView(context: Context) -> NousOSDragHandleNSView {
        NousOSDragHandleNSView(store: store, windowID: windowID)
    }

    func updateNSView(_ nsView: NousOSDragHandleNSView, context: Context) {
        nsView.update(store: store, windowID: windowID)
    }
}

@MainActor
final class NousOSDragHandleNSView: NSView {
    private weak var store: NousOSDesktopStore?
    private var windowID: UUID
    private var isDragging = false
    private var startMouseScreen: NSPoint = .zero

    init(store: NousOSDesktopStore, windowID: UUID) {
        self.store = store
        self.windowID = windowID
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(store:windowID:)")
    }

    func update(store: NousOSDesktopStore, windowID: UUID) {
        self.store = store
        self.windowID = windowID
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil && isDragging {
            isDragging = false
            store?.endDrag(windowID: windowID)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        guard let store else { return }
        if event.clickCount == 2 {
            isDragging = false
            store.toggleMaximizeWindow(windowID)
            return
        }
        isDragging = true
        startMouseScreen = NSEvent.mouseLocation
        store.beginDrag(windowID: windowID)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging, let store else { return }
        let current = NSEvent.mouseLocation
        let delta = CGSize(
            width: current.x - startMouseScreen.x,
            height: -(current.y - startMouseScreen.y)
        )
        let cursorInDesktop = window?.contentView?.convert(event.locationInWindow, from: nil) ?? .zero
        store.updateDrag(windowID: windowID, delta: delta, cursorInDesktop: cursorInDesktop)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        store?.endDrag(windowID: windowID)
    }
}
