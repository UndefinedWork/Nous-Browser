import AppKit
import Foundation
import Observation

// MARK: - Floating Window Item

/// Live runtime state for one floating window hosted inside the Nous OS desktop.
@MainActor
@Observable
final class NousOSWindowItem: Identifiable {
    let id: UUID
    let tab: BrowserTab
    var frame: CGRect
    var preMaximizedFrame: CGRect?
    var isMinimized: Bool
    var isMaximized: Bool
    var addressFocusToken: UUID

    init(
        id: UUID? = nil,
        tab: BrowserTab,
        frame: CGRect,
        preMaximizedFrame: CGRect? = nil,
        isMinimized: Bool = false,
        isMaximized: Bool = false,
        addressFocusToken: UUID = UUID()
    ) {
        self.id = id ?? tab.id
        self.tab = tab
        self.frame = frame
        self.preMaximizedFrame = preMaximizedFrame
        self.isMinimized = isMinimized
        self.isMaximized = isMaximized
        self.addressFocusToken = addressFocusToken
    }

    var record: NousOSWindowRecord {
        let temporary = ["data", "blob"].contains(tab.url?.scheme?.lowercased() ?? "")
        let persistedTitle = temporary ? L10n.string("New Tab") : tab.displayTitle
        return NousOSWindowRecord(
            id: id,
            title: persistedTitle,
            url: BrowserModel.persistableURL(tab.url),
            frame: frame,
            preMaximizedFrame: preMaximizedFrame,
            isMinimized: isMinimized,
            isMaximized: isMaximized
        )
    }
}

// MARK: - Desktop Store

/// Observable single source of truth for the Nous OS window manager, overlays,
/// wallpaper configuration, desktop settings, and session persistence.
@MainActor
@Observable
final class NousOSDesktopStore {
    let appearance: BrowserAppearanceSettings
    let preferences: BrowserPreferences
    let history: BrowserHistoryStore
    let storageDirectory: URL

    private(set) var windows: [NousOSWindowItem] = []
    private(set) var windowOrder: [UUID] = []
    private(set) var focusedWindowID: UUID?
    private(set) var switcherWindowIDs: [UUID] = []
    private(set) var switcherSelectedIndex: Int = 0
    var activeOverlay: NousOSOverlay = .none {
        didSet {
            guard oldValue != activeOverlay else { return }
            if oldValue == .windowSwitcher && activeOverlay != .windowSwitcher {
                switcherWindowIDs = []
                switcherSelectedIndex = 0
            }
            if activeOverlay == .expose {
                captureSnapshotsForExpose()
            } else {
                cancelExposeSnapshotBatch()
            }
            if activeOverlay != .none {
                activeSnapZone = nil
            }
            onStageNeedsSync?()
        }
    }
    var activeSnapZone: NousOSSnapZone?
    var wallpaper: NousOSWallpaperConfig = .default
    var settings: NousOSDesktopSettings = NousOSDesktopSettings()
    var toast: String?
    var desktopSize: CGSize
    private(set) var topSafeAreaInset: CGFloat = 0
    var workArea: CGRect
    private(set) var snapshots: [UUID: NSImage] = [:]

    @ObservationIgnored weak var hostWindow: NSWindow? {
        didSet { handleHostWindowChanged() }
    }
    /// Live size of the centered Bottom Dock capsule reported by `NousOSDockView`
    /// so `NousOSDockHostingView.hitTest` maps clicks 1:1 with zero clipping or drift.
    @ObservationIgnored var dockCapsuleSize: CGSize = .zero
    @ObservationIgnored var onRequestExit: (() -> Void)?
    @ObservationIgnored var onStageNeedsSync: (() -> Void)?

    @ObservationIgnored private var eventObservers: [UUID: UUID] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var snapshotTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private(set) var isCapturingExposeSnapshots = false
    @ObservationIgnored private var exposeCaptureGeneration = UUID()
    @ObservationIgnored private var remainingExposeCaptures = 0
    @ObservationIgnored private var exposeCaptureTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var isShutDown = false
    @ObservationIgnored private var dragState: DragState?

    private struct DragState {
        let windowID: UUID
        var startOrigin: CGPoint
        var startSize: CGSize
        var wasMaximized: Bool
        var preMaximizedSize: CGSize?
        var detachedFromMaximize: Bool
    }

    private static let zoomLevels: [CGFloat] = [
        0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5
    ]

    var sessionURL: URL {
        storageDirectory.appendingPathComponent("session.json")
    }

    var wallpaperLibrary: NousOSWallpaperLibrary {
        NousOSWallpaperLibrary.inStorageDirectory(storageDirectory)
    }

    var focusedWindow: NousOSWindowItem? {
        guard let focusedWindowID else { return nil }
        return windows.first { $0.id == focusedWindowID }
    }

    /// Visible (non-minimized) floating windows sorted bottom-to-top in z-order.
    var visibleWindowsOrdered: [NousOSWindowItem] {
        let lookup = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        var seen = Set<UUID>()
        var ordered: [NousOSWindowItem] = []
        for id in windowOrder {
            if let item = lookup[id], !item.isMinimized, seen.insert(id).inserted {
                ordered.append(item)
            }
        }
        for item in windows where !item.isMinimized && seen.insert(item.id).inserted {
            ordered.append(item)
        }
        return ordered
    }

    /// Minimized windows preserved in window order for the Dock and Exposé.
    var minimizedWindows: [NousOSWindowItem] {
        let lookup = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) })
        var seen = Set<UUID>()
        var result: [NousOSWindowItem] = []
        for id in windowOrder {
            if let item = lookup[id], item.isMinimized, seen.insert(id).inserted {
                result.append(item)
            }
        }
        for item in windows where item.isMinimized && seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }

    func window(_ id: UUID) -> NousOSWindowItem? {
        windows.first { $0.id == id }
    }

    init(
        appearance: BrowserAppearanceSettings,
        preferences: BrowserPreferences,
        history: BrowserHistoryStore,
        storageDirectory: URL = BrowserRuntimePaths.current.directory
            .appendingPathComponent("DesktopOS", isDirectory: true),
        restoreSession: Bool = true
    ) {
        self.appearance = appearance
        self.preferences = preferences
        self.history = history
        self.storageDirectory = storageDirectory
        let initialScreen = NSScreen.main ?? NSScreen.screens.first
        let initialDesktop = initialScreen?.frame.size ?? CGSize(width: 1440, height: 900)
        let initialTopSafeArea = initialScreen?.safeAreaInsets.top ?? 0
        self.desktopSize = initialDesktop
        self.topSafeAreaInset = initialTopSafeArea
        self.workArea = NousOSLayoutEngine.workArea(in: initialDesktop, topSafeAreaInset: initialTopSafeArea)
        if restoreSession {
            restoreSessionFromDisk()
        }
    }

    // MARK: - Window Lifecycle

    @discardableResult
    func openWindow(
        url: URL? = nil,
        title: String? = nil,
        frame: CGRect? = nil,
        isPopup: Bool = false
    ) -> NousOSWindowItem {
        openWindowInternal(url: url, title: title, frame: frame, isPopup: isPopup, activate: true)
    }

    /// Opens a built-in Nous native page (Library, Video Downloader, Insights, Capture editor),
    /// focusing/reusing an existing window hosting that page when appropriate.
    @discardableResult
    func openNativePage(_ page: NativePage) -> NousOSWindowItem {
        if let existing = windows.first(where: { $0.tab.nativePage == page }) {
            if existing.isMinimized {
                restoreWindow(existing.id)
            } else {
                focusWindow(existing.id)
            }
            return existing
        }
        if page.isLibrary, let libraryWindow = windows.first(where: { $0.tab.nativePage?.isLibrary == true }) {
            libraryWindow.tab.load(page.url)
            if libraryWindow.isMinimized {
                restoreWindow(libraryWindow.id)
            } else {
                focusWindow(libraryWindow.id)
            }
            onStageNeedsSync?()
            scheduleSave()
            return libraryWindow
        }
        return openWindow(url: page.url, title: page.title(fallback: ""), frame: nil, isPopup: false)
    }

    /// Seeds a welcoming centered Start Page window on first entry when no windows exist.
    @discardableResult
    func seedWelcomeWindow() -> NousOSWindowItem {
        let welcomeFrame = NousOSLayoutEngine.defaultFrame(for: 0, in: workArea)
        return openWindow(url: nil, title: nil, frame: welcomeFrame, isPopup: false)
    }

    @discardableResult
    private func openWindowInternal(
        url: URL?,
        title: String?,
        frame: CGRect?,
        isPopup: Bool,
        activate: Bool
    ) -> NousOSWindowItem {
        isShutDown = false
        let resolvedFrame: CGRect
        if let frame {
            resolvedFrame = NousOSLayoutEngine.clampedFrame(frame, in: workArea)
        } else if isPopup {
            let width = min(560, workArea.width)
            let height = min(660, workArea.height)
            let origin = CGPoint(
                x: workArea.minX + floor((workArea.width - width) / 2),
                y: workArea.minY + floor((workArea.height - height) / 2)
            )
            resolvedFrame = NousOSLayoutEngine.clampedFrame(CGRect(origin: origin, size: CGSize(width: width, height: height)), in: workArea)
        } else {
            resolvedFrame = NousOSLayoutEngine.defaultFrame(for: windows.count, in: workArea)
        }

        let tab = BrowserTab(title: title, url: url, owner: nil, isPopup: isPopup)
        // CRITICAL: Attach dialogPresentationWindow BEFORE any tab.load(url) call
        // so NBChromiumView's ensureContents() never defers indefinitely.
        tab.webView.dialogPresentationWindow = hostWindow

        let item = NousOSWindowItem(id: tab.id, tab: tab, frame: resolvedFrame)
        attachTabHooks(for: item)

        let previousFocusedID = focusedWindowID
        windows.append(item)
        if activate || focusedWindowID == nil {
            windowOrder.append(item.id)
            focusedWindowID = item.id
            tab.synchronizeNativeLifecycle(activeInWindow: true)
            if let previousFocusedID, previousFocusedID != item.id, let prev = window(previousFocusedID) {
                prev.tab.synchronizeNativeLifecycle(activeInWindow: false)
            }
        } else {
            let insertIndex = max(0, windowOrder.count - 1)
            windowOrder.insert(item.id, at: insertIndex)
            tab.synchronizeNativeLifecycle(activeInWindow: false)
        }

        if let url, !isPopup {
            if NativePage(url: url) != nil || hostWindow != nil {
                tab.load(url)
            }
        }

        onStageNeedsSync?()
        scheduleSave()
        return item
    }

    func closeWindow(_ id: UUID) {
        guard let index = windows.firstIndex(where: { $0.id == id }) else { return }
        let item = windows.remove(at: index)
        windowOrder.removeAll { $0 == id }
        snapshots.removeValue(forKey: id)
        snapshotTasks.removeValue(forKey: id)?.cancel()

        if dragState?.windowID == id {
            dragState = nil
            activeSnapZone = nil
        }

        detachTabHooks(for: item)
        item.tab.shutdown()

        if focusedWindowID == id {
            let nextFocused = nextTopmostVisibleWindow()
            focusedWindowID = nextFocused?.id
            nextFocused?.tab.synchronizeNativeLifecycle(activeInWindow: true)
        }

        if activeOverlay == .windowSwitcher, let switcherPos = switcherWindowIDs.firstIndex(of: id) {
            switcherWindowIDs.remove(at: switcherPos)
            if switcherWindowIDs.isEmpty {
                cancelWindowSwitcher()
            } else {
                switcherSelectedIndex = min(switcherSelectedIndex, switcherWindowIDs.count - 1)
            }
        }

        onStageNeedsSync?()
        scheduleSave()
    }

    func closeFocusedWindow() {
        guard let id = focusedWindowID else { return }
        closeWindow(id)
    }

    func focusWindow(_ id: UUID) {
        guard let item = window(id) else { return }
        let wasMinimized = item.isMinimized
        if wasMinimized {
            item.isMinimized = false
        }

        windowOrder.removeAll { $0 == id }
        windowOrder.append(id)

        let previousFocusedID = focusedWindowID
        focusedWindowID = id

        // Protect newly focused Chromium view before demoting the previous one.
        item.tab.webView.dialogPresentationWindow = hostWindow
        item.tab.synchronizeNativeLifecycle(activeInWindow: true)
        if item.tab.hasWebContent && item.tab.errorDescription == nil {
            item.tab.webView.isHidden = false
            if hostWindow != nil {
                item.tab.loadIfNeeded()
            }
        }

        if let previousFocusedID, previousFocusedID != id, let previous = window(previousFocusedID) {
            previous.tab.synchronizeNativeLifecycle(activeInWindow: false)
            captureSnapshot(for: previous)
        }

        onStageNeedsSync?()
        if wasMinimized || previousFocusedID != id {
            scheduleSave()
        }
    }

    func minimizeWindow(_ id: UUID) {
        guard let item = window(id), !item.isMinimized else { return }
        captureSnapshot(for: item)

        item.isMinimized = true
        item.tab.synchronizeNativeLifecycle(activeInWindow: false)
        item.tab.webView.isHidden = true

        if dragState?.windowID == id {
            dragState = nil
            activeSnapZone = nil
        }

        if focusedWindowID == id {
            let nextFocused = nextTopmostVisibleWindow()
            focusedWindowID = nextFocused?.id
            nextFocused?.tab.synchronizeNativeLifecycle(activeInWindow: true)
        }

        onStageNeedsSync?()
        scheduleSave()
    }

    func minimizeFocusedWindow() {
        guard let id = focusedWindowID else { return }
        minimizeWindow(id)
    }

    func restoreWindow(_ id: UUID) {
        guard let item = window(id) else { return }
        item.isMinimized = false
        focusWindow(id)
    }

    func toggleMaximizeWindow(_ id: UUID) {
        guard let item = window(id) else { return }
        if item.isMinimized {
            item.isMinimized = false
        }
        focusWindow(id)

        if item.isMaximized {
            let restored = item.preMaximizedFrame ?? NousOSLayoutEngine.defaultFrame(for: 0, in: workArea)
            item.frame = NousOSLayoutEngine.clampedFrame(restored, in: workArea)
            item.preMaximizedFrame = nil
            item.isMaximized = false
        } else {
            item.preMaximizedFrame = item.frame
            item.frame = NousOSLayoutEngine.frame(for: .maximize, in: workArea)
            item.isMaximized = true
        }

        onStageNeedsSync?()
        scheduleSave()
    }

    func snapWindow(_ id: UUID, to zone: NousOSSnapZone) {
        guard let item = window(id) else { return }
        if item.isMinimized {
            item.isMinimized = false
        }
        focusWindow(id)

        if zone == .maximize {
            if !item.isMaximized {
                item.preMaximizedFrame = item.frame
            }
            item.frame = NousOSLayoutEngine.frame(for: .maximize, in: workArea)
            item.isMaximized = true
        } else {
            item.isMaximized = false
            item.preMaximizedFrame = nil
            item.frame = NousOSLayoutEngine.frame(for: zone, in: workArea)
        }
        activeSnapZone = nil
        onStageNeedsSync?()
        scheduleSave()
    }

    // MARK: - Geometry, Drag & Arrangement

    func moveWindow(_ id: UUID, to origin: CGPoint) {
        guard let item = window(id), origin.x.isFinite, origin.y.isFinite else { return }
        if item.isMaximized {
            item.isMaximized = false
            item.preMaximizedFrame = nil
        }
        item.frame = NousOSLayoutEngine.clampedFrame(CGRect(origin: origin, size: item.frame.size), in: workArea)
        onStageNeedsSync?()
        scheduleSave()
    }

    func resizeWindow(_ id: UUID, to frame: CGRect) {
        guard let item = window(id) else { return }
        item.frame = NousOSLayoutEngine.clampedFrame(frame, in: workArea)
        item.isMaximized = false
        item.preMaximizedFrame = nil
        onStageNeedsSync?()
        scheduleSave()
    }

    func beginDrag(windowID: UUID) {
        guard let item = window(windowID) else { return }
        focusWindow(windowID)
        dragState = DragState(
            windowID: windowID,
            startOrigin: item.frame.origin,
            startSize: item.frame.size,
            wasMaximized: item.isMaximized,
            preMaximizedSize: item.preMaximizedFrame?.size,
            detachedFromMaximize: false
        )
        activeSnapZone = nil
    }

    func updateDrag(windowID: UUID, delta: CGSize, cursorInDesktop: CGPoint) {
        guard let item = window(windowID),
              delta.width.isFinite, delta.height.isFinite else { return }

        if dragState?.windowID != windowID {
            beginDrag(windowID: windowID)
        }
        guard var state = dragState else { return }

        // Pulling a maximized window restores its floating size smoothly under the cursor.
        if state.wasMaximized && !state.detachedFromMaximize && hypot(delta.width, delta.height) > 6 {
            let restoredSize = state.preMaximizedSize ?? NousOSLayoutEngine.defaultFrame(for: 0, in: workArea).size
            let clampedSize = NousOSLayoutEngine.clampedFrame(CGRect(origin: workArea.origin, size: restoredSize), in: workArea).size
            let fractionX = state.startSize.width > 0
                ? min(1, max(0, (cursorInDesktop.x - state.startOrigin.x) / state.startSize.width))
                : 0.5
            let newOriginX = cursorInDesktop.x - clampedSize.width * fractionX - delta.width
            let newOriginY = workArea.minY
            state.startOrigin = CGPoint(x: newOriginX, y: newOriginY)
            state.startSize = clampedSize
            state.detachedFromMaximize = true
            dragState = state
            item.isMaximized = false
            item.preMaximizedFrame = nil
        }

        let proposed = CGRect(
            x: state.startOrigin.x + delta.width,
            y: state.startOrigin.y + delta.height,
            width: state.startSize.width,
            height: state.startSize.height
        )
        item.frame = NousOSLayoutEngine.clampedFrame(proposed, in: workArea)

        if settings.edgeSnapEnabled {
            activeSnapZone = NousOSLayoutEngine.snapZone(forCursor: cursorInDesktop, in: workArea)
        } else {
            activeSnapZone = nil
        }

        onStageNeedsSync?()
    }

    func endDrag(windowID: UUID) {
        let pendingZone = activeSnapZone
        activeSnapZone = nil
        dragState = nil

        if settings.edgeSnapEnabled, let zone = pendingZone {
            snapWindow(windowID, to: zone)
        } else {
            onStageNeedsSync?()
            scheduleSave()
        }
    }

    func tileAllWindows() {
        var targets = visibleWindowsOrdered
        if targets.isEmpty && !windows.isEmpty {
            for item in windows {
                item.isMinimized = false
            }
            targets = visibleWindowsOrdered
        }
        guard !targets.isEmpty else { return }

        let frames = NousOSLayoutEngine.tiledFrames(count: targets.count, in: workArea)
        for (item, frame) in zip(targets, frames) {
            item.frame = frame
            item.isMaximized = (targets.count == 1)
            item.preMaximizedFrame = nil
        }
        if activeOverlay == .expose {
            activeOverlay = .none
        }
        onStageNeedsSync?()
        scheduleSave()
    }

    func cascadeWindows() {
        var targets = visibleWindowsOrdered
        if targets.isEmpty && !windows.isEmpty {
            for item in windows {
                item.isMinimized = false
            }
            targets = visibleWindowsOrdered
        }
        guard !targets.isEmpty else { return }

        let frames = NousOSLayoutEngine.cascadedFrames(count: targets.count, in: workArea)
        for (item, frame) in zip(targets, frames) {
            item.frame = frame
            item.isMaximized = false
            item.preMaximizedFrame = nil
        }
        if let last = targets.last {
            focusWindow(last.id)
        }
        if activeOverlay == .expose {
            activeOverlay = .none
        }
        onStageNeedsSync?()
        scheduleSave()
    }

    // MARK: - Navigation & Page Controls

    func navigateWindow(_ id: UUID, input: String) {
        guard let item = window(id) else { return }
        guard let url = BrowserModel.normalizeAddress(input, searchEngine: preferences.searchEngine) else {
            showToast(L10n.string("Enter a valid address or search."))
            return
        }
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if url == preferences.searchEngine.searchURL(query: query) {
            BrowsingInsights.shared.note(.search)
        }
        item.tab.webView.dialogPresentationWindow = hostWindow
        item.tab.load(url)
        if item.isMinimized {
            item.isMinimized = false
        }
        focusWindow(id)
        onStageNeedsSync?()
        scheduleSave()
    }

    func focusAddressBar(_ id: UUID) {
        guard let item = window(id) else { return }
        if item.isMinimized {
            restoreWindow(id)
        } else {
            focusWindow(id)
        }
        item.addressFocusToken = UUID()
    }

    func goBack(_ id: UUID) {
        window(id)?.tab.webView.goBack()
    }

    func goForward(_ id: UUID) {
        window(id)?.tab.webView.goForward()
    }

    func reload(_ id: UUID, bypassingCache: Bool = false) {
        guard let item = window(id), item.tab.hasWebContent else { return }
        let tab = item.tab
        let failed = tab.errorDescription != nil
        tab.errorDescription = nil
        if failed || tab.webView.url == nil {
            guard let url = tab.url else { return }
            tab.webView.dialogPresentationWindow = hostWindow
            tab.load(url, cachePolicy: bypassingCache ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy)
        } else if bypassingCache {
            tab.webView.reloadFromOrigin()
        } else {
            tab.webView.reload()
        }
        onStageNeedsSync?()
    }

    func stopLoading(_ id: UUID) {
        window(id)?.tab.webView.stopLoading()
    }

    func zoomIn(_ id: UUID) {
        guard let item = window(id), item.tab.hasWebContent else { return }
        let current = item.tab.webView.pageZoom
        item.tab.webView.pageZoom = Self.zoomLevels.first { $0 > current + 0.001 } ?? Self.zoomLevels.last!
    }

    func zoomOut(_ id: UUID) {
        guard let item = window(id), item.tab.hasWebContent else { return }
        let current = item.tab.webView.pageZoom
        item.tab.webView.pageZoom = Self.zoomLevels.last { $0 < current - 0.001 } ?? Self.zoomLevels.first!
    }

    func resetZoom(_ id: UUID) {
        guard let item = window(id), item.tab.hasWebContent else { return }
        item.tab.webView.pageZoom = 1
    }

    func toggleBookmark(_ id: UUID) {
        guard let item = window(id), item.tab.hasWebContent, let url = item.tab.url else { return }
        let added = LibraryStore.shared.toggleBookmark(url: url, title: item.tab.displayTitle)
        showToast(L10n.string(added ? "Bookmarked" : "Bookmark Removed"))
    }

    @discardableResult
    func copyURL(_ id: UUID, showsToast: Bool = true) -> Bool {
        guard let url = window(id)?.tab.url else { return false }
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(url.absoluteString, forType: .string)
        if copied && showsToast {
            showToast(L10n.string("Link Copied"))
        }
        return copied
    }

    // MARK: - Overlays & Exposé Snapshots

    func toggleSpotlight() {
        activeOverlay = activeOverlay == .spotlight ? .none : .spotlight
    }

    func toggleExpose() {
        activeOverlay = activeOverlay == .expose ? .none : .expose
    }

    func toggleSettings() {
        activeOverlay = activeOverlay == .settings ? .none : .settings
    }

    func dismissOverlay() {
        activeOverlay = .none
    }

    // MARK: - Screenshot & Screen Recording

    /// Launches the standard Nous interactive screenshot flow from inside Nous OS.
    func takeScreenshot() {
        let sourceTab = focusedWindow?.tab
        let needsDismiss = activeOverlay == .spotlight || activeOverlay == .windowSwitcher
        if needsDismiss {
            dismissOverlay()
            DispatchQueue.main.async {
                CaptureCoordinator.shared.takeScreenshot(from: sourceTab)
            }
        } else {
            CaptureCoordinator.shared.takeScreenshot(from: sourceTab)
        }
    }

    /// Starts or stops the standard Nous screen recording flow from inside Nous OS.
    func toggleRecording() {
        let needsDismiss = activeOverlay == .spotlight || activeOverlay == .windowSwitcher
        if needsDismiss {
            dismissOverlay()
            DispatchQueue.main.async {
                CaptureCoordinator.shared.toggleRecording()
            }
        } else {
            CaptureCoordinator.shared.toggleRecording()
        }
    }

    /// Captures the visible webpage inside the focused floating window (falling back to selection screenshot).
    func captureFocusedPage() {
        let sourceTab = focusedWindow?.tab
        let needsDismiss = activeOverlay == .spotlight || activeOverlay == .windowSwitcher
        if needsDismiss {
            dismissOverlay()
            DispatchQueue.main.async {
                CaptureCoordinator.shared.capturePage(sourceTab)
            }
        } else {
            CaptureCoordinator.shared.capturePage(sourceTab)
        }
    }

    /// Matches a key press against the user's configured `CaptureShortcuts` so screenshot,
    /// screen recording, and page capture work cleanly inside Nous OS even when Chromium has focus
    /// or another instance owns the global Carbon hotkey.
    @discardableResult
    func handleCaptureShortcut(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        shortcutProvider: (CaptureShortcuts.Action) -> CaptureShortcut? = { CaptureShortcuts.shared.shortcut($0) },
        executor: ((CaptureShortcuts.Action) -> Void)? = nil
    ) -> Bool {
        let normalized = modifierFlags.intersection(CaptureShortcut.relevant)
        guard let action = CaptureShortcuts.Action.allCases.first(where: { action in
            guard let shortcut = shortcutProvider(action) else { return false }
            return shortcut.keyCode == keyCode && shortcut.flags == normalized
        }) else {
            return false
        }
        if let executor {
            executor(action)
        } else {
            switch action {
            case .screenshot: takeScreenshot()
            case .recording: toggleRecording()
            case .capturePage: captureFocusedPage()
            }
        }
        return true
    }

    // MARK: - Command-Tab Window Switcher (MRU)

    /// Opens the macOS-style `⌘Tab` window switcher in MRU order (visible front-to-back,
    /// followed by minimized windows) or advances/decrements selection with wrap-around.
    func beginOrCycleWindowSwitcher(reverse: Bool = false) {
        if activeOverlay != .windowSwitcher {
            let mru = Array(visibleWindowsOrdered.reversed().map(\.id))
                + Array(minimizedWindows.reversed().map(\.id))
            guard !mru.isEmpty else { return }
            switcherWindowIDs = mru
            if mru.count == 1 {
                switcherSelectedIndex = 0
            } else {
                switcherSelectedIndex = reverse ? (mru.count - 1) : 1
            }
            activeOverlay = .windowSwitcher
        } else {
            guard !switcherWindowIDs.isEmpty else {
                cancelWindowSwitcher()
                return
            }
            let count = switcherWindowIDs.count
            let step = reverse ? -1 : 1
            switcherSelectedIndex = (switcherSelectedIndex + step + count) % count
        }
    }

    func selectWindowSwitcher(index: Int) {
        guard switcherWindowIDs.indices.contains(index) else { return }
        switcherSelectedIndex = index
    }

    func commitWindowSwitcher() {
        guard activeOverlay == .windowSwitcher else {
            switcherWindowIDs = []
            switcherSelectedIndex = 0
            return
        }
        let targetID = switcherWindowIDs.indices.contains(switcherSelectedIndex)
            ? switcherWindowIDs[switcherSelectedIndex]
            : nil
        switcherWindowIDs = []
        switcherSelectedIndex = 0
        activeOverlay = .none

        guard let targetID, let item = window(targetID) else { return }
        if item.isMinimized {
            restoreWindow(targetID)
        } else {
            focusWindow(targetID)
        }
    }

    func cancelWindowSwitcher() {
        switcherWindowIDs = []
        switcherSelectedIndex = 0
        if activeOverlay == .windowSwitcher {
            activeOverlay = .none
        }
    }

    func captureSnapshotsForExpose() {
        guard hostWindow != nil, !isShutDown else {
            cancelExposeSnapshotBatch()
            return
        }
        let eligible = windows.filter { item in
            !item.isMinimized
                && item.tab.hasWebContent
                && item.tab.errorDescription == nil
                && !item.tab.webView.isHidden
        }
        exposeCaptureTimeoutTask?.cancel()
        exposeCaptureTimeoutTask = nil

        guard !eligible.isEmpty else {
            isCapturingExposeSnapshots = false
            remainingExposeCaptures = 0
            return
        }

        let generation = UUID()
        exposeCaptureGeneration = generation
        remainingExposeCaptures = eligible.count
        isCapturingExposeSnapshots = true

        for item in eligible {
            captureSnapshot(for: item, exposeGeneration: generation)
        }

        exposeCaptureTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            self.finishExposeSnapshotBatch(generation: generation)
        }
    }

    private func captureSnapshot(for item: NousOSWindowItem, exposeGeneration: UUID? = nil) {
        guard hostWindow != nil, !isShutDown,
              item.tab.hasWebContent, item.tab.errorDescription == nil,
              !item.tab.webView.isHidden else {
            if let exposeGeneration {
                decrementExposeCapture(generation: exposeGeneration)
            }
            return
        }
        let id = item.id
        snapshotTasks[id]?.cancel()
        snapshotTasks[id] = Task { @MainActor [weak self, weak item] in
            guard let self else { return }
            defer {
                if self.snapshotTasks[id]?.isCancelled == false {
                    self.snapshotTasks.removeValue(forKey: id)
                }
                if let exposeGeneration {
                    self.decrementExposeCapture(generation: exposeGeneration)
                }
            }
            guard let item, !self.isShutDown,
                  let data = try? await item.tab.webView.captureImage(),
                  !Task.isCancelled, !self.isShutDown,
                  self.window(id) != nil,
                  let image = NSImage(data: data) else { return }
            self.snapshots[id] = image
        }
    }

    private func decrementExposeCapture(generation: UUID) {
        guard exposeCaptureGeneration == generation else { return }
        remainingExposeCaptures = max(0, remainingExposeCaptures - 1)
        if remainingExposeCaptures == 0 {
            finishExposeSnapshotBatch(generation: generation)
        }
    }

    private func finishExposeSnapshotBatch(generation: UUID) {
        guard exposeCaptureGeneration == generation else { return }
        exposeCaptureTimeoutTask?.cancel()
        exposeCaptureTimeoutTask = nil
        remainingExposeCaptures = 0
        guard isCapturingExposeSnapshots else { return }
        isCapturingExposeSnapshots = false
        onStageNeedsSync?()
    }

    private func cancelExposeSnapshotBatch() {
        exposeCaptureGeneration = UUID()
        exposeCaptureTimeoutTask?.cancel()
        exposeCaptureTimeoutTask = nil
        remainingExposeCaptures = 0
        isCapturingExposeSnapshots = false
    }

    // MARK: - Wallpaper, Settings, Toast & Exit

    func updateWallpaper(_ config: NousOSWallpaperConfig) {
        let clamped = config.clamped()
        guard wallpaper != clamped else { return }
        wallpaper = clamped
        scheduleSave()
    }

    func updateSettings(_ update: (inout NousOSDesktopSettings) -> Void) {
        var updated = settings
        update(&updated)
        updated.dockIconSize = NousOSDesktopSettings.clampDockIconSize(updated.dockIconSize)
        guard settings != updated else { return }
        settings = updated
        scheduleSave()
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled, let self, self.toast == message else { return }
            self.toast = nil
        }
    }

    /// Exit Nous OS intentionally — triggered ONLY from Nous OS Settings.
    func requestExit() {
        onRequestExit?()
    }

    func revealPage(_ view: NSView) -> Bool {
        guard let item = windows.first(where: { $0.tab.webView === view }) else { return false }
        activeOverlay = .none
        if item.isMinimized {
            restoreWindow(item.id)
        } else {
            focusWindow(item.id)
        }
        return true
    }

    func updateDesktopSize(_ size: CGSize, topSafeAreaInset: CGFloat? = nil) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        desktopSize = size
        if let topSafeAreaInset, topSafeAreaInset.isFinite {
            self.topSafeAreaInset = max(0, topSafeAreaInset)
        }
        workArea = NousOSLayoutEngine.workArea(in: size, topSafeAreaInset: self.topSafeAreaInset)

        for item in windows {
            if item.isMaximized {
                item.frame = NousOSLayoutEngine.frame(for: .maximize, in: workArea)
                if let preMax = item.preMaximizedFrame {
                    item.preMaximizedFrame = NousOSLayoutEngine.clampedFrame(preMax, in: workArea)
                }
            } else {
                item.frame = NousOSLayoutEngine.clampedFrame(item.frame, in: workArea)
            }
        }
        onStageNeedsSync?()
    }

    // MARK: - Persistence & Shutdown

    func persistSession() {
        guard !isRestoring, !isShutDown else { return }
        saveTask?.cancel()
        saveTask = nil

        let session = NousOSDesktopSession(
            windows: windows.map(\.record),
            windowOrder: windowOrder,
            focusedWindowID: focusedWindowID,
            wallpaper: wallpaper,
            settings: settings
        )

        do {
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(session)
            try data.write(to: sessionURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sessionURL.path)
        } catch {
            NSLog("Nous OS: Could not save desktop session: %@", error.localizedDescription)
        }
    }

    func prepareForEntry() {
        if isShutDown {
            isShutDown = false
            restoreSessionFromDisk()
        }
    }

    func shutdownAllWindows() {
        guard !isShutDown else { return }
        persistSession()
        isShutDown = true

        saveTask?.cancel()
        saveTask = nil
        toastTask?.cancel()
        toastTask = nil
        toast = nil

        cancelExposeSnapshotBatch()
        for task in snapshotTasks.values { task.cancel() }
        snapshotTasks.removeAll()
        snapshots.removeAll()

        dragState = nil
        activeSnapZone = nil

        let existing = windows
        windows.removeAll()
        windowOrder.removeAll()
        focusedWindowID = nil
        switcherWindowIDs = []
        switcherSelectedIndex = 0

        for item in existing {
            detachTabHooks(for: item)
            item.tab.shutdown()
        }
        eventObservers.removeAll()
        onStageNeedsSync?()
    }

    // MARK: - Private Helpers

    private func scheduleSave() {
        guard !isRestoring, !isShutDown else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.persistSession()
        }
    }

    private func restoreSessionFromDisk() {
        isRestoring = true
        defer { isRestoring = false }

        guard let data = try? Data(contentsOf: sessionURL),
              let session = try? JSONDecoder().decode(NousOSDesktopSession.self, from: data) else {
            return
        }

        wallpaper = session.wallpaper.clamped()
        settings = session.settings

        var seen = Set<UUID>()
        var restored: [NousOSWindowItem] = []
        for record in session.windows where seen.insert(record.id).inserted {
            let tab = BrowserTab(id: record.id, title: record.title, url: record.url, owner: nil)
            tab.webView.dialogPresentationWindow = hostWindow
            let clampedFrame = record.isMaximized
                ? NousOSLayoutEngine.frame(for: .maximize, in: workArea)
                : NousOSLayoutEngine.clampedFrame(record.frame, in: workArea)
            let preMax = record.preMaximizedFrame.map { NousOSLayoutEngine.clampedFrame($0, in: workArea) }
            let item = NousOSWindowItem(
                id: record.id,
                tab: tab,
                frame: clampedFrame,
                preMaximizedFrame: preMax,
                isMinimized: record.isMinimized,
                isMaximized: record.isMaximized
            )
            attachTabHooks(for: item)
            restored.append(item)
        }

        windows = restored
        let validIDs = Set(restored.map(\.id))
        var order: [UUID] = []
        var orderedSeen = Set<UUID>()
        for id in session.windowOrder where validIDs.contains(id) && orderedSeen.insert(id).inserted {
            order.append(id)
        }
        for item in restored where orderedSeen.insert(item.id).inserted {
            order.append(item.id)
        }
        windowOrder = order

        if let savedFocus = session.focusedWindowID,
           let item = window(savedFocus), !item.isMinimized {
            focusedWindowID = savedFocus
        } else {
            focusedWindowID = nextTopmostVisibleWindow()?.id
        }

        for item in windows {
            let active = (item.id == focusedWindowID) && !item.isMinimized
            item.tab.synchronizeNativeLifecycle(activeInWindow: active)
            if item.isMinimized {
                item.tab.webView.isHidden = true
            }
            if let url = item.tab.url {
                history.rememberExistingPage(url: url, title: item.tab.title)
            }
        }
    }

    private func handleHostWindowChanged() {
        for item in windows {
            item.tab.webView.dialogPresentationWindow = hostWindow
            guard hostWindow != nil else { continue }
            let isActive = (item.id == focusedWindowID) && !item.isMinimized
            item.tab.synchronizeNativeLifecycle(activeInWindow: isActive)
            if !item.isMinimized, item.tab.url != nil {
                item.tab.loadIfNeeded()
            }
        }
        onStageNeedsSync?()
    }

    private func nextTopmostVisibleWindow() -> NousOSWindowItem? {
        for id in windowOrder.reversed() {
            if let item = window(id), !item.isMinimized {
                return item
            }
        }
        return windows.last { !$0.isMinimized }
    }

    private func attachTabHooks(for item: NousOSWindowItem) {
        let id = item.id
        let tab = item.tab

        tab.webView.popupHandler = { [weak self] _, activate in
            MainActor.assumeIsolated {
                guard let self, !self.isShutDown else { return nil }
                let popup = self.openWindowInternal(
                    url: nil,
                    title: nil,
                    frame: nil,
                    isPopup: true,
                    activate: activate
                )
                return popup.tab.webView
            }
        }

        let token = tab.webView.addEventObserver { [weak self] event, payload in
            self?.handleChromiumEvent(event, payload: payload, windowID: id)
        }
        eventObservers[id] = token
    }

    private func detachTabHooks(for item: NousOSWindowItem) {
        if let token = eventObservers.removeValue(forKey: item.id) {
            item.tab.webView.removeEventObserver(token)
        }
        item.tab.webView.popupHandler = nil
    }

    private func handleChromiumEvent(_ event: String, payload: [String: Any], windowID: UUID) {
        guard !isShutDown, let item = window(windowID) else { return }
        switch event {
        case "open-tab", "open-window":
            let activate = payload["activate"] as? Bool ?? true
            if payload["resourceKind"] as? String == "image",
               let address = payload["url"] as? String,
               let url = URL(string: address),
               BrowserNativeImageURL.allows(url) {
                _ = openWindowInternal(url: url, title: nil, frame: nil, isPopup: false, activate: activate)
            } else if let url = Self.websiteURL(payload["url"]) {
                _ = openWindowInternal(url: url, title: nil, frame: nil, isPopup: false, activate: activate)
            }
        case "search":
            if let text = payload["text"] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    let searchURL = preferences.searchEngine.searchURL(query: trimmed)
                    BrowsingInsights.shared.note(.search)
                    _ = openWindow(url: searchURL)
                }
            }
        case "closed":
            closeWindow(windowID)
        case "download-complete":
            showToast(L10n.string("Download complete"))
        case "download-error":
            showToast(L10n.string("Download failed"))
        case "load-start", "error":
            onStageNeedsSync?()
        case "load-end":
            if item.tab.errorDescription == nil, let url = item.tab.url {
                history.recordVisit(url: url, title: item.tab.title)
                BrowsingInsights.shared.note(.visit(url))
            }
            onStageNeedsSync?()
            scheduleSave()
            captureSnapshot(for: item)
        case "state":
            if !item.tab.isLoading, item.tab.errorDescription == nil, let url = item.tab.url {
                history.updateTitle(url: url, title: item.tab.title)
            }
            onStageNeedsSync?()
            scheduleSave()
        default:
            break
        }
    }

    private static func websiteURL(_ value: Any?) -> URL? {
        guard let raw = value as? String, let url = URL(string: raw),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              !(url.host ?? "").isEmpty else { return nil }
        return url
    }
}
