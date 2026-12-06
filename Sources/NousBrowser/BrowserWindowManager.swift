import AppKit
import NousCore
import Observation
import SwiftUI

/// Owns browser windows independently of SwiftUI's Settings scene. Keeping the
/// active identity here also gives menu commands the same target as AppKit.
@MainActor
@Observable
final class BrowserWindowManager {
    let appearance: BrowserAppearanceSettings
    let preferences: BrowserPreferences
    let history: BrowserHistoryStore
    let passwordImporter = BrowserPasswordController()
    let tabDragCoordinator = BrowserTabDragCoordinator()
    /// Spaces and pinned items are shared by every window and outlive them.
    let spaceStore: BrowserSpaceStore
    private(set) var windows: [BrowserWindowContext] = []
    private(set) var activeWindowID: UUID?
    private(set) var keyWindowID: UUID?
    private(set) var nousOSController: NousOSDesktopController?
    var isNousOSActive: Bool { nousOSController?.isActive == true }
    @ObservationIgnored var onWillEnterNousOS: (() -> Void)?
    @ObservationIgnored private var hiddenWindowIDsForNousOS: [UUID] = []
    @ObservationIgnored private var previousActiveWindowIDBeforeNousOS: UUID?
    @ObservationIgnored private var lastActiveRegularWindowID: UUID?

    @ObservationIgnored private let workspace: BrowserWorkspaceStore
    @ObservationIgnored private let showsWindows: Bool
    @ObservationIgnored private var didRestoreWindows = false
    /// The last window the user closed. Its session file keeps its tabs; the
    /// next window (Dock, ⌘N, a capture, or the next launch) reopens it.
    @ObservationIgnored private var reopenableSession: BrowserWindowSession?
    var regularWindows: [BrowserWindowContext] { windows.filter { !$0.controller.model.isPrivate } }
    private var manifestWindows: [BrowserWindowSession] {
        let sessions = regularWindows.map(\.session)
        return sessions.isEmpty ? reopenableSession.map { [$0] } ?? [] : sessions
    }
    @ObservationIgnored private var isTerminating = false
    @ObservationIgnored private var terminationCallbacks: [(Bool) -> Void] = []
    @ObservationIgnored private var terminationTransaction: ChromiumCloseTransaction?

    var activeContext: BrowserWindowContext? {
        windows.first { $0.session.id == activeWindowID } ?? windows.last
    }
    var activeController: BrowserController? { activeContext?.controller }
    var activeRegularContext: BrowserWindowContext? {
        let regular = regularWindows
        return regular.first { $0.session.id == lastActiveRegularWindowID } ?? regular.last
    }
    var canOpenPrivateWindows: Bool {
        !isTerminating && NBChromiumRuntime.canOpenPrivateWindows()
    }
    /// The browser window the user is looking at: the active one when it is on
    /// the current Space, else the frontmost one there. Capture results open
    /// as a tab in it rather than pulling the user to another desktop.
    var visibleContext: BrowserWindowContext? {
        if let activeContext, activeContext.window.isOnActiveSpace, activeContext.window.isVisible,
           !activeContext.window.isMiniaturized { return activeContext }
        for window in NSApp.orderedWindows where window.isOnActiveSpace && window.isVisible {
            if let context = windows.first(where: { $0.window === window }) { return context }
        }
        return activeContext
    }
    var activeWindow: NSWindow? { activeContext?.window }
    var keyController: BrowserController? {
        windows.first { $0.session.id == keyWindowID }?.controller
    }

    init(workspace: BrowserWorkspaceStore, appearance: BrowserAppearanceSettings = BrowserAppearanceSettings(),
         preferences: BrowserPreferences = BrowserPreferences(),
         history: BrowserHistoryStore? = nil,
         showsWindows: Bool = true) {
        self.workspace = workspace
        self.appearance = appearance
        self.preferences = preferences
        self.history = history ?? BrowserHistoryStore(fileURL: workspace.legacySessionURL
            .deletingLastPathComponent().appendingPathComponent("history.json"))
        self.showsWindows = showsWindows
        spaceStore = BrowserSpaceStore(fileURL: BrowserSpaceStore.fileURL(besideSession: workspace.legacySessionURL))
    }

    func restoreWindows() {
        guard !didRestoreWindows, !isTerminating else { return }
        didRestoreWindows = true
        // A URL-open event can arrive before didFinishLaunching. Never restore
        // a second copy of the workspace after routing that first event.
        guard windows.isEmpty else { return }
        for session in workspace.restoredWindows {
            _ = makeWindow(session: session, restoring: true)
        }
        guard !windows.isEmpty else {
            newWindow()
            return
        }
        activeWindowID = windows.contains { $0.session.id == workspace.restoredActiveWindowID }
            ? workspace.restoredActiveWindowID : windows.last?.session.id
        lastActiveRegularWindowID = activeWindowID
        if showsWindows {
            for context in windows where context.session.id != activeWindowID {
                context.window.orderFront(nil)
            }
        }
        if let activeContext { activate(activeContext) }
        saveWorkspace()
    }

    @discardableResult
    func newWindow() -> BrowserWindowContext? {
        guard !isTerminating else { return nil }
        if let nousOS = nousOSController, nousOS.isActive {
            nousOS.openNewWindowOrSpotlight()
            return nil
        }
        if regularWindows.isEmpty, let session = reopenableSession {
            reopenableSession = nil
            let context = makeWindow(session: session, restoring: true)
            activate(context)
            saveWorkspace()
            return context
        }
        reopenableSession = nil
        let context = makeWindow(session: workspace.makeWindowSession(), restoring: false)
        context.controller.showAddress(animated: false)
        activate(context)
        saveWorkspace()
        return context
    }

    @discardableResult
    func newPrivateWindow() -> BrowserWindowContext? {
        guard !isNousOSActive else { return nil }
        return openPrivateWindow()
    }

    private func openPrivateWindow(url: URL? = nil) -> BrowserWindowContext? {
        guard canOpenPrivateWindows, NBChromiumRuntime.beginPrivateBrowsing() else { return nil }
        let context = makeWindow(session: BrowserWindowSession(), restoring: false, isPrivate: true)
        if let url { context.controller.model.selectedTab?.load(url) }
        activate(context)
        return context
    }

    @discardableResult
    func openLinkInNewWindow(_ url: URL, from sourceID: UUID) -> BrowserWindowContext? {
        guard !isTerminating, BrowserModel.canOpenExternalURL(url),
              let source = windows.first(where: { $0.session.id == sourceID }) else { return nil }
        let context = makeWindow(session: workspace.makeWindowSession(), restoring: false,
                                 isPrivate: source.controller.model.isPrivate)
        context.controller.model.selectedTab?.load(url)
        context.controller.model.persistSession()
        activate(context)
        return context
    }

    /// Move the existing page, including its DOM, navigation history and media,
    /// before shutting down an emptied source window.
    @discardableResult
    func moveTabToNewWindow(_ id: UUID, from sourceID: UUID, at screenPoint: NSPoint? = nil) -> BrowserWindowContext? {
        guard !isTerminating,
              let source = windows.first(where: { $0.session.id == sourceID }),
              let tab = source.controller.model.tabs.first(where: { $0.id == id }),
              tab.webView.fullscreenState == .notInFullscreen else { return nil }
        let sourceModel = source.controller.model
        source.controller.find.dismiss()
        source.controller.passwords.dismiss()
        guard let transferred = sourceModel.takeTabForTransfer(id) else { return nil }
        let destination = makeWindow(session: workspace.makeWindowSession(), restoring: false,
                                     initialTab: transferred, isPrivate: sourceModel.isPrivate)
        destination.controller.model.isSidebarVisible = sourceModel.isSidebarVisible
        destination.controller.model.isSidebarCompact = sourceModel.isSidebarCompact
        destination.controller.model.resizeSidebar(to: sourceModel.sidebarWidth)
        destination.controller.model.persistSession()
        sourceModel.persistSession()

        positionTransferredWindow(destination.window, from: source.window, at: screenPoint)
        if sourceModel.tabs.isEmpty { closeWindow(sourceID) }
        activate(destination)
        transferred.prepareAfterTransfer()
        focusTransferredTab(transferred, in: destination)
        tabDragCoordinator.completeTransfer(to: destination.controller, index: 0)
        return destination
    }

    /// Insert the existing tab into another window, preserving its Chromium
    /// instance, history and pin status. The slot precedes destination tabs.
    @discardableResult
    func moveTab(_ id: UUID, from sourceID: UUID, to destinationID: UUID, at index: Int) -> Bool {
        guard !isTerminating, sourceID != destinationID,
              let source = windows.first(where: { $0.session.id == sourceID }),
              let destination = windows.first(where: { $0.session.id == destinationID }),
              source.controller.model.isPrivate == destination.controller.model.isPrivate,
              let sourceIndex = source.controller.model.tabs.firstIndex(where: { $0.id == id }),
              destination.controller.model.canAdoptTransferredTab(withID: id) else { return false }
        let sourceModel = source.controller.model
        let destinationModel = destination.controller.model
        let previousSelection = sourceModel.selectedTabID
        let tab = sourceModel.tabs[sourceIndex]
        guard tab.isOwned(by: sourceModel), tab.webView.fullscreenState == .notInFullscreen else { return false }

        if previousSelection == id {
            source.controller.find.dismiss()
            source.controller.passwords.dismiss()
        }
        guard let transferred = sourceModel.takeTabForTransfer(id) else { return false }
        guard destinationModel.adoptTransferredTab(transferred, at: index) else {
            // Defensive rollback; there is no suspension between the preflight
            // and adoption, so a healthy destination cannot change underneath us.
            _ = sourceModel.adoptTransferredTab(transferred, at: sourceIndex)
            if let previousSelection { sourceModel.selectTab(previousSelection) }
            return false
        }
        destination.controller.find.dismiss()
        destination.controller.passwords.dismiss()
        destination.controller.dismissAddress()
        sourceModel.persistSession()
        if sourceModel.tabs.isEmpty { closeWindow(sourceID) }
        activate(destination)
        transferred.prepareAfterTransfer()
        focusTransferredTab(transferred, in: destination)
        tabDragCoordinator.completeTransfer(to: destination.controller,
            index: destinationModel.tabs.firstIndex(where: { $0.id == id }) ?? 0)
        return true
    }

    private func focusTransferredTab(_ tab: BrowserTab, in destination: BrowserWindowContext) {
        guard showsWindows, tab.hasWebContent else { return }
        tab.webView.requestTransferredFocus(in: destination.window) { [weak tab, weak destination] in
            guard let tab, let destination else { return false }
            let model = destination.controller.model
            return tab.isOwned(by: model) && model.selectedTabID == tab.id
                && !destination.controller.isAddressPresented
        }
    }

    private func positionTransferredWindow(_ window: NSWindow, from source: NSWindow, at point: NSPoint?) {
        var frame = source.styleMask.contains(.fullScreen) ? window.frame : source.frame
        guard let point, point.x.isFinite, point.y.isFinite else {
            frame.origin.x += 24
            frame.origin.y -= 24
            window.setFrame(frame, display: false)
            return
        }
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? source.screen ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = min(max(visible.minX, point.x - 120), visible.maxX - frame.width)
            frame.origin.y = min(max(visible.minY, point.y + 90 - frame.height), visible.maxY - frame.height)
        }
        window.setFrame(frame, display: false)
    }

    /// With no open windows, Cmd-T is equivalent to Cmd-N, rather than making
    /// an empty window and adding a second empty tab to it.
    func newTab() {
        guard !isTerminating else { return }
        if let nousOS = nousOSController, nousOS.isActive {
            nousOS.openNewWindowOrSpotlight()
            return
        }
        if let controller = activeController { controller.newTab() }
        else if reopenableSession != nil { newWindow()?.controller.newTab() }
        else { newWindow() }
    }

    /// Picture-in-Picture's "back to page": select the video's tab and bring
    /// its window forward.
    func revealPage(_ view: NSView) {
        if let nousOS = nousOSController, nousOS.isActive, nousOS.revealPage(view) {
            nousOS.bringToFront()
            NSApp.activate()
            return
        }
        guard let context = windows.first(where: { context in
            context.controller.model.tabs.contains { $0.webView === view }
        }), let tab = context.controller.model.tabs.first(where: { $0.webView === view }) else { return }
        context.controller.model.selectTab(tab.id)
        activate(context)
        NSApp.activate()
    }

    func showWindow() {
        guard !isTerminating else { return }
        if let nousOS = nousOSController, nousOS.isActive {
            nousOS.bringToFront()
            return
        }
        if !didRestoreWindows { restoreWindows() }
        if let activeContext { activate(activeContext) }
        else { newWindow() }
    }

    func enterNousOS(from sourceWindow: NSWindow? = nil) {
        guard !isTerminating else { return }
        if let existing = nousOSController, existing.isActive {
            existing.bringToFront()
            return
        }
        let originWindow = sourceWindow ?? activeWindow ?? NSApp.keyWindow
        previousActiveWindowIDBeforeNousOS = activeWindowID
        let orderedNSWindows = NSApp.orderedWindows
        let visibleContexts = windows.filter { $0.window.isVisible && !$0.window.isMiniaturized }
        hiddenWindowIDsForNousOS = visibleContexts.sorted { lhs, rhs in
            let leftIndex = orderedNSWindows.firstIndex(of: lhs.window) ?? Int.max
            let rightIndex = orderedNSWindows.firstIndex(of: rhs.window) ?? Int.max
            return leftIndex > rightIndex
        }.map(\.session.id)

        passwordImporter.dismiss()
        onWillEnterNousOS?()

        let controller = NousOSDesktopController(appearance: appearance, preferences: preferences, history: history)
        controller.onDidExit = { [weak self] in
            self?.handleNousOSDidExit()
        }
        nousOSController = controller
        controller.enter(from: originWindow)
        guard controller.isActive else {
            handleNousOSDidExit()
            return
        }
        if showsWindows {
            for context in visibleContexts {
                context.window.orderOut(nil)
            }
            controller.bringToFront()
        }
    }

    private func handleNousOSDidExit() {
        nousOSController = nil
        let restoreIDs = hiddenWindowIDsForNousOS
        let previousActiveID = previousActiveWindowIDBeforeNousOS
        hiddenWindowIDsForNousOS = []
        previousActiveWindowIDBeforeNousOS = nil

        guard !isTerminating, showsWindows else { return }
        var restoredAny = false
        for id in restoreIDs {
            guard let context = windows.first(where: { $0.session.id == id }) else { continue }
            if id != previousActiveID {
                context.window.orderFront(nil)
            }
            restoredAny = true
        }
        if let previousActiveID,
           let active = windows.first(where: { $0.session.id == previousActiveID }),
           restoreIDs.contains(previousActiveID) || !active.window.isMiniaturized {
            activate(active)
            restoredAny = true
        } else if let fallback = activeContext {
            activate(fallback)
            restoredAny = true
        } else if !restoredAny {
            showWindow()
        }
    }

    func shutdownNousOSForTermination() {
        let controller = nousOSController
        nousOSController = nil
        hiddenWindowIDsForNousOS = []
        previousActiveWindowIDBeforeNousOS = nil
        controller?.shutdownForTermination()
    }

    func open(_ urls: [URL]) {
        let urls = urls.filter(BrowserModel.canOpenExternalURL)
        guard !urls.isEmpty, !isTerminating else { return }
        if let nousOS = nousOSController, nousOS.isActive {
            nousOS.openExternalURLs(urls)
            nousOS.bringToFront()
            return
        }
        if !didRestoreWindows {
            if workspace.restoredWindows.contains(where: {
                FileManager.default.fileExists(atPath: workspace.sessionURL(for: $0).path)
            }) {
                restoreWindows()
            } else {
                // On a first-ever launch from a link there is no prior page to
                // restore. Open the requested page without a default Apple tab.
                didRestoreWindows = true
            }
        }
        if let context = activeRegularContext {
            // When every window was closed, the first incoming URL occupies
            // the one fresh blank tab instead of leaving an extra blank page.
            if context.controller.model.tabs.count == 1,
               let first = context.controller.model.selectedTab, !first.hasWebContent, first.url == nil {
                first.load(urls[0])
                for url in urls.dropFirst() { context.controller.model.newTab(url: url) }
                context.controller.model.persistSession()
            } else {
                for url in urls { context.controller.model.newTab(url: url) }
            }
            context.controller.dismissAddress()
            activate(context)
        } else {
            let context = makeWindow(session: workspace.makeWindowSession(), restoring: false)
            context.controller.model.selectedTab?.load(urls[0])
            for url in urls.dropFirst() { context.controller.model.newTab(url: url) }
            context.controller.model.persistSession()
            activate(context)
        }
        saveWorkspace()
    }

    func closeActiveWindow() {
        guard let id = activeContext?.session.id else { return }
        closeWindow(id)
    }

    func closeWindow(_ id: UUID) {
        guard let context = windows.first(where: { $0.session.id == id }) else { return }
        context.requestClose { _ in }
    }

    func activate(_ context: BrowserWindowContext) {
        guard !isNousOSActive, windows.contains(where: { $0 === context }), !isTerminating else { return }
        setActiveWindow(context.session.id)
        if showsWindows {
            if context.window.isMiniaturized { context.window.deminiaturize(nil) }
            context.window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        saveWorkspace()
    }

    func prepareForTermination() {
        guard !isTerminating else { return }
        // Persist before shutdown and before AppKit can close individual
        // windows. Those close callbacks must not erase the restore manifest.
        saveWorkspace()
        isTerminating = true
        shutdownNousOSForTermination()
        passwordImporter.dismiss()
        BrowserPopupWindow.closeAll()
        windows.forEach { $0.shutdown() }
        if windows.contains(where: { $0.controller.model.isPrivate }) { endPrivateSession() }
        history.flush()
        spaceStore.save()
    }

    /// Save every live window before publishing the workspace manifest. No
    /// window or page is closed here; a caller must abort restart on any error.
    /// This is also callable from Chromium's final approval phase, where the
    /// normal best-effort saveWorkspace() intentionally does nothing.
    func persistForRestart() throws {
        for context in regularWindows { try context.controller.model.persistForRestart() }
        try workspace.save(windows: manifestWindows, activeWindowID: lastActiveRegularWindowID)
    }

    /// All windows participate in ONE approval phase. Canceling any native
    /// beforeunload preserves every other page and window instance.
    func requestTermination(beforeCommit: (() throws -> Void)? = nil,
                            completion: @escaping (Bool) -> Void) {
        if !terminationCallbacks.isEmpty {
            // A late restart request cannot attach a save requirement to a
            // close that may already have committed. Plain quit still coalesces.
            guard beforeCommit == nil else { completion(false); return }
            terminationCallbacks.append(completion)
            return
        }
        guard !isTerminating else { completion(beforeCommit == nil); return }
        saveWorkspace()
        terminationCallbacks = [completion]
        isTerminating = true
        let transactionID = UUID()
        var participants: [BrowserWindowContext] = []
        var restoredWindows: [BrowserWindowSession] = []
        let restoredActiveID = lastActiveRegularWindowID
        let transaction = ChromiumCloseTransaction(id: transactionID, targets: { [weak self] in
            guard let self else { return nil }
            var targets: [ChromiumCloseTransaction.Target] = []
            for context in self.windows {
                guard let windowTargets = context.controller.model.targetsForWindowClose(transactionID) else { return nil }
                if !participants.contains(where: { $0 === context }) { participants.append(context) }
                // Pinned tabs keep the same ID in every window; the one
                // transaction needs one ID per page, or Quit with two windows
                // was refused as a duplicate.
                let window = context.session.id
                targets.append(contentsOf: windowTargets.map { target in
                    .init(id: Self.pageID(target.id, in: window), prepare: target.prepare,
                          validate: target.validate, cancel: target.cancel, commit: target.commit)
                })
            }
            return targets
        }, willCommit: { [weak self] in
            guard let self else { throw CancellationError() }
            try beforeCommit?()
            // Includes any tabs opened while a native sheet was present.
            restoredWindows = self.manifestWindows
            for context in participants { context.controller.model.approveWindowClose(transactionID) }
        }, completion: { [weak self] accepted in
            guard let self else { return }
            for context in participants {
                context.controller.model.finishWindowClose(transactionID, committed: accepted)
            }
            self.terminationTransaction = nil
            if accepted {
                self.shutdownNousOSForTermination()
                BrowserPopupWindow.closeAll()
                for context in participants { context.closeAfterPreparedPages() }
                do { try self.workspace.save(windows: restoredWindows, activeWindowID: restoredActiveID) }
                catch { NSLog("Nous Browser: Could not preserve window workspace on quit: %@", error.localizedDescription) }
                self.passwordImporter.dismiss()
                self.history.flush()
                self.spaceStore.save()
            } else {
                self.isTerminating = false
                self.saveWorkspace()
            }
            self.finishTerminationRequest(accepted: accepted)
        })
        terminationTransaction = transaction
        transaction.start()
    }

    /// A per-window identity for a page (tab ID XOR window ID).
    nonisolated static func pageID(_ tab: UUID, in window: UUID) -> UUID {
        var a = tab.uuid, b = window.uuid
        return withUnsafeMutableBytes(of: &a) { left in
            withUnsafeBytes(of: &b) { right in
                for index in 0..<16 { left[index] ^= right[index] }
            }
            return UUID(uuid: left.load(as: uuid_t.self))
        }
    }

    private func finishTerminationRequest(accepted: Bool) {
        let callbacks = terminationCallbacks
        terminationCallbacks.removeAll()
        for callback in callbacks { callback(accepted) }
    }

    private func makeWindow(session: BrowserWindowSession, restoring: Bool, initialTab: BrowserTab? = nil,
                            isPrivate: Bool = false) -> BrowserWindowContext {
        let model = BrowserModel(sessionURL: workspace.sessionURL(for: session), restoreSession: restoring,
                                 startWithBlankTab: !restoring || !session.usesLegacySession, initialTab: initialTab,
                                 spaceStore: spaceStore, isPrivate: isPrivate)
        if !isPrivate {
            model.onVisit = { [weak self] url, title in
                self?.history.recordVisit(url: url, title: title)
                BrowsingInsights.shared.note(.visit(url))
            }
            model.onInsight = { BrowsingInsights.shared.note($0) }
            model.onPageTitleChanged = { [weak self] url, title in self?.history.updateTitle(url: url, title: title) }
        }
        if restoring {
            for tab in model.tabs {
                if let url = tab.url { history.rememberExistingPage(url: url, title: tab.title) }
            }
        }
        let controller = BrowserController(model: model, appearance: appearance, preferences: preferences, history: history)
        controller.tabDragCoordinator = tabDragCoordinator
        let context = BrowserWindowContext(session: session, controller: controller,
                                           cascadeFrom: activeWindow)
        context.onBecomeKey = { [weak self, weak context] in
            guard let self, let context, !self.isTerminating else { return }
            self.setActiveWindow(context.session.id)
            self.keyWindowID = context.session.id
            self.saveWorkspace()
        }
        context.onResignKey = { [weak self, weak context] in
            guard let self, let context, !self.isTerminating else { return }
            if self.keyWindowID == context.session.id { self.keyWindowID = nil }
        }
        context.onClose = { [weak self, weak context] in
            guard let self, let context else { return }
            self.didClose(context)
        }
        controller.onNewWindow = { [weak self] in _ = self?.newWindow() }
        controller.onNewPrivateWindow = { [weak self] in _ = self?.newPrivateWindow() }
        controller.privateWindowAvailability = { [weak self] in self?.canOpenPrivateWindows == true }
        controller.onCloseWindow = { [weak self] in self?.closeWindow(session.id) }
        controller.onEnterNousOS = { [weak self, weak context] in
            self?.enterNousOS(from: context?.window)
        }
        // Closing the last tab is closing that tab: this window does not come back.
        model.onLastTabClosed = { [weak self, weak context] in
            context?.closesWithLastTab = true
            self?.closeWindow(session.id)
        }
        model.onOpenLinkInNewWindow = { [weak self] url in _ = self?.openLinkInNewWindow(url, from: session.id) }
        if !isPrivate {
            model.onOpenLinkInPrivateWindow = { [weak self] url in _ = self?.openPrivateWindow(url: url) }
        }
        model.onLastChromiumTabClose = { [weak context] completion in
            guard let context else { completion(false); return }
            context.closesWithLastTab = true
            context.requestClose { [weak context] accepted in
                if !accepted { context?.closesWithLastTab = false }
                completion(accepted)
            }
        }
        model.onOpenChromiumImageWindow = { [weak self] url in
            guard let self, !self.isTerminating, BrowserNativeImageURL.allows(url),
                  self.windows.contains(where: { $0.session.id == session.id }) else { return }
            let destination = self.makeWindow(session: self.workspace.makeWindowSession(), restoring: false,
                                              isPrivate: isPrivate)
            destination.controller.model.selectedTab?.load(url)
            destination.controller.model.persistSession()
            self.activate(destination)
        }
        model.onDownloadNotice = { [weak controller, weak context] message, isError in
            guard let controller else { return }
            if isError {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = message
                alert.addButton(withTitle: L10n.string("OK"))
                if let window = context?.window, window.isVisible, window.attachedSheet == nil {
                    alert.beginSheetModal(for: window)
                } else { alert.runModal() }
            } else { controller.showToast(message) }
        }
        model.onCreateChromiumPopupWindow = { [weak self, weak context] in
            guard let self, !self.isTerminating else { return nil }
            return BrowserPopupWindow.make(over: context?.window, isPrivate: isPrivate)
        }
        controller.onMoveTabToNewWindow = { [weak self] id, point in
            self?.moveTabToNewWindow(id, from: session.id, at: point) != nil
        }
        controller.onMoveTabToWindow = { [weak self] id, target, index in
            guard let self, let destination = self.windows.first(where: { $0.controller === target }) else { return false }
            return self.moveTab(id, from: session.id, to: destination.session.id, at: index)
        }
        windows.append(context)
        model.persistSession()
        return context
    }

    private func didClose(_ context: BrowserWindowContext) {
        guard let index = windows.firstIndex(where: { $0 === context }) else { return }
        context.shutdown()
        windows.remove(at: index)
        if keyWindowID == context.session.id { keyWindowID = nil }
        if activeWindowID == context.session.id { activeWindowID = windows.last?.session.id }
        if context.controller.model.isPrivate {
            if !windows.contains(where: { $0.controller.model.isPrivate }) {
                endPrivateSession()
            }
        } else if !isTerminating, regularWindows.isEmpty, !context.closesWithLastTab {
            reopenableSession = context.session
            if windows.isEmpty { activeWindowID = context.session.id }
        }
        if !isTerminating { saveWorkspace() }
    }

    private func setActiveWindow(_ id: UUID) {
        guard activeWindowID != id else { return }
        // A device-auth prompt may temporarily take key status. Cancel only
        // when another browser window becomes active, so an authorization can
        // never finish by filling a page left in a different window.
        activeController?.passwords.dismiss()
        activeWindowID = id
        if regularWindows.contains(where: { $0.session.id == id }) { lastActiveRegularWindowID = id }
    }

    private func endPrivateSession() {
        BrowserPopupWindow.closePrivateWindows()
        ChromiumDownloadCoordinator.shared.endPrivateSession()
        NBChromiumRuntime.endPrivateBrowsing()
    }

    private func saveWorkspace() {
        guard !isTerminating else { return }
        do { try workspace.save(windows: manifestWindows, activeWindowID: lastActiveRegularWindowID) }
        catch { NSLog("Nous Browser: Could not save window workspace: %@", error.localizedDescription) }
    }
}

@MainActor
final class BrowserWindowContext: NSObject, NSWindowDelegate {
    let session: BrowserWindowSession
    let controller: BrowserController
    let window: NSWindow
    var onBecomeKey: (() -> Void)?
    var onResignKey: (() -> Void)?
    var onClose: (() -> Void)?
    private var isShutDown = false
    private var closeRequestPending = false
    private var closeApproved = false
    private var closeCallbacks: [(Bool) -> Void] = []

    init(session: BrowserWindowSession, controller: BrowserController, cascadeFrom: NSWindow?) {
        self.session = session
        self.controller = controller
        window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        (window as? BrowserWindow)?.browserController = controller
        window.title = "Nous Browser"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbar = nil
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 540, height: 400)
        window.isReleasedWhenClosed = false
        if controller.model.isPrivate {
            window.isRestorable = false
            window.appearance = NSAppearance(named: .darkAqua)
        }
        window.collectionBehavior = [.fullScreenPrimary]
        window.tabbingMode = .disallowed
        window.delegate = self
        controller.model.chromiumPresentationWindow = window
        window.contentView = NSHostingView(rootView: BrowserShell(controller: controller))
        let frameName = session.usesLegacySession ? "NousBrowserMainWindow" : "NousBrowserWindow-" + session.id.uuidString
        if !controller.model.isPrivate { window.setFrameAutosaveName(frameName) }
        if controller.model.isPrivate || !window.setFrameUsingName(frameName) {
            if let cascadeFrom {
                window.cascadeTopLeft(from: NSPoint(x: cascadeFrom.frame.minX + 24, y: cascadeFrom.frame.maxY - 24))
            } else { window.center() }
        }
        hideWindowButtons()
        observeWindowTitle()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        hideWindowButtons()
        onBecomeKey?()
    }

    func windowDidResignKey(_ notification: Notification) { onResignKey?() }

    func windowWillClose(_ notification: Notification) {
        let callbacks = closeCallbacks
        closeCallbacks.removeAll()
        onClose?()
        for callback in callbacks { callback(true) }
    }

    /// Called only after the global transaction observed every native page close.
    func closeAfterPreparedPages() {
        guard !isShutDown else { return }
        closeApproved = true
        closeRequestPending = false
        window.close()
    }

    /// Set when the window closes because its last tab closed.
    var closesWithLastTab = false

    func requestClose(completion: @escaping (Bool) -> Void) {
        guard !isShutDown else { completion(true); return }
        closeCallbacks.append(completion)
        beginCloseRequest()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isShutDown || closeApproved { return true }
        beginCloseRequest()
        return false
    }

    private func beginCloseRequest() {
        if ProcessInfo.processInfo.environment["NOUS_CHROMIUM_TRACE"] != nil {
            NSLog("Nous Chromium: close window request, pending=%d approved=%d tabs=%ld delegate=%@", closeRequestPending, closeApproved, controller.model.tabs.count, String(describing: window.delegate))
        }
        // Programmatic quit/close must not depend on performClose dispatching
        // another delegate message while AppKit is waiting for terminateLater.
        if closeApproved { window.close(); return }
        guard !closeRequestPending else { return }
        closeRequestPending = true
        controller.model.requestWindowClose { [weak self] accepted in
            // The model may answer immediately for an empty window. Defer so
            // NSWindow's original shouldClose call always returns before retry.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isShutDown else { return }
                if ProcessInfo.processInfo.environment["NOUS_CHROMIUM_TRACE"] != nil {
                    NSLog("Nous Chromium: window close outcome, accepted=%d", accepted)
                }
                self.closeRequestPending = false
                if accepted {
                    self.closeApproved = true
                    self.window.close()
                } else {
                    let callbacks = self.closeCallbacks
                    self.closeCallbacks.removeAll()
                    for callback in callbacks { callback(false) }
                }
            }
        }
    }

    func windowWillUseStandardFrame(_ sender: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        sender.screen?.visibleFrame ?? newFrame
    }

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        let callbacks = closeCallbacks
        closeCallbacks.removeAll()
        if !callbacks.isEmpty {
            DispatchQueue.main.async { for callback in callbacks { callback(true) } }
        }
        controller.shutdown()
        if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .abort) }
        window.contentView = nil
        window.delegate = nil
        onBecomeKey = nil
        onResignKey = nil
        onClose = nil
    }

    private func observeWindowTitle() {
        guard !isShutDown else { return }
        withObservationTracking {
            window.title = controller.model.isPrivate ? L10n.string("Private Browsing")
                : controller.model.selectedTab?.displayTitle ?? "Nous Browser"
        } onChange: { [weak self] in
            // Observation notifies before a setter completes. Resume on the
            // main actor to read the final selected tab/title and subscribe again.
            Task { @MainActor [weak self] in self?.observeWindowTitle() }
        }
    }

    /// The title bar's own buttons stay hidden; the sidebar shows its own
    /// set of system buttons when its window-buttons setting is on.
    private func hideWindowButtons() {
        for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind),
                  button.superview?.identifier != NativeWindowButtons.HostView.identifier else { continue }
            button.isHidden = true
        }
    }
}
