import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NousBrowser

// MARK: - Layout Engine Tests

@Suite("Nous OS Layout Engine")
struct NousOSLayoutEngineTests {
    private let desktop = CGSize(width: 1440, height: 900)

    @Test("workArea reserves top bar, dock, and horizontal margins")
    func workAreaReservesChromeMargins() {
        let area = NousOSLayoutEngine.workArea(in: desktop)
        #expect(area.minX == NousOSLayoutEngine.horizontalInset)
        #expect(area.minY == NousOSLayoutEngine.topBarReservedHeight)
        #expect(area.maxX == desktop.width - NousOSLayoutEngine.horizontalInset)
        #expect(area.maxY == desktop.height - NousOSLayoutEngine.dockReservedHeight)
        #expect(area.width > NousOSLayoutEngine.minimumWindowSize.width)
        #expect(area.height > NousOSLayoutEngine.minimumWindowSize.height)

        let fallback = NousOSLayoutEngine.workArea(in: .zero)
        #expect(fallback.width > 0 && fallback.height > 0)

        // MacBook camera notch displays keep floating windows strictly below both top bar and notch.
        let notched37 = NousOSLayoutEngine.workArea(in: desktop, topSafeAreaInset: 37)
        #expect(notched37.minY >= 57)
        let tallNotch = NousOSLayoutEngine.workArea(in: desktop, topSafeAreaInset: 50)
        #expect(tallNotch.minY == 70)
        #expect(tallNotch.maxY == desktop.height - NousOSLayoutEngine.dockReservedHeight)
    }

    @Test("defaultFrame centers index 0 and cascades subsequent windows within workArea")
    func defaultFrameCenteringAndCascade() {
        let work = NousOSLayoutEngine.workArea(in: desktop)
        let first = NousOSLayoutEngine.defaultFrame(for: 0, in: work)
        let second = NousOSLayoutEngine.defaultFrame(for: 1, in: work)
        let third = NousOSLayoutEngine.defaultFrame(for: 2, in: work)

        #expect(work.contains(first))
        #expect(work.contains(second))
        #expect(work.contains(third))
        #expect(first.width >= NousOSLayoutEngine.minimumWindowSize.width)
        #expect(first.height >= NousOSLayoutEngine.minimumWindowSize.height)
        #expect(abs(first.midX - work.midX) <= 1)
        #expect(abs(first.midY - work.midY) <= 1)
        #expect(first.origin != second.origin)
        #expect(second.origin != third.origin)
    }

    @Test("clampedFrame enforces minimum size, maximum workArea bounds, and finite geometry")
    func clampedFrameEnforcesBounds() {
        let work = NousOSLayoutEngine.workArea(in: desktop)

        let tooSmall = NousOSLayoutEngine.clampedFrame(CGRect(x: 100, y: 100, width: 100, height: 80), in: work)
        #expect(tooSmall.width == NousOSLayoutEngine.minimumWindowSize.width)
        #expect(tooSmall.height == NousOSLayoutEngine.minimumWindowSize.height)
        #expect(work.contains(tooSmall))

        let tooBig = NousOSLayoutEngine.clampedFrame(CGRect(x: -500, y: -500, width: 4000, height: 3000), in: work)
        #expect(tooBig == work)

        let offBottomRight = NousOSLayoutEngine.clampedFrame(CGRect(x: 3000, y: 3000, width: 600, height: 420), in: work)
        #expect(offBottomRight.maxX == work.maxX)
        #expect(offBottomRight.maxY == work.maxY)
        #expect(work.contains(offBottomRight))

        let nanFrame = NousOSLayoutEngine.clampedFrame(
            CGRect(x: CGFloat.nan, y: CGFloat.infinity, width: CGFloat.nan, height: CGFloat(500)),
            in: work
        )
        #expect(work.contains(nanFrame))
        #expect(nanFrame.width >= NousOSLayoutEngine.minimumWindowSize.width)
    }

    @Test("snapZone detects all 7 edge/corner targets and returns nil in desktop interior")
    func snapZoneDetectionCoversAllSevenZones() {
        let work = NousOSLayoutEngine.workArea(in: desktop)

        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.minX + 4, y: work.minY + 10), in: work) == .topLeft)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.minX + 4, y: work.maxY - 10), in: work) == .bottomLeft)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.minX + 4, y: work.midY), in: work) == .leftHalf)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.maxX - 4, y: work.minY + 10), in: work) == .topRight)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.maxX - 4, y: work.maxY - 10), in: work) == .bottomRight)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.maxX - 4, y: work.midY), in: work) == .rightHalf)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.midX, y: work.minY + 4), in: work) == .maximize)
        #expect(NousOSLayoutEngine.snapZone(forCursor: CGPoint(x: work.midX, y: work.midY), in: work) == nil)
    }

    @Test("frame(for:) produces non-overlapping geometries inside workArea for all 7 snap zones")
    func snapZoneFramesAreValidAndNonOverlapping() {
        let work = NousOSLayoutEngine.workArea(in: desktop)
        #expect(NousOSSnapZone.allCases.count == 7)

        for zone in NousOSSnapZone.allCases {
            let rect = NousOSLayoutEngine.frame(for: zone, in: work)
            #expect(work.contains(rect))
            #expect(rect.width > 0 && rect.height > 0)
        }

        let left = NousOSLayoutEngine.frame(for: .leftHalf, in: work)
        let right = NousOSLayoutEngine.frame(for: .rightHalf, in: work)
        #expect(!left.intersects(right))
        #expect(left.minX == work.minX)
        #expect(right.maxX == work.maxX)

        let tl = NousOSLayoutEngine.frame(for: .topLeft, in: work)
        let tr = NousOSLayoutEngine.frame(for: .topRight, in: work)
        let bl = NousOSLayoutEngine.frame(for: .bottomLeft, in: work)
        let br = NousOSLayoutEngine.frame(for: .bottomRight, in: work)
        let quarters = [tl, tr, bl, br]
        for i in 0..<quarters.count {
            for j in (i + 1)..<quarters.count {
                #expect(!quarters[i].intersects(quarters[j]))
            }
        }

        #expect(NousOSLayoutEngine.frame(for: .maximize, in: work) == work)
    }

    @Test("tiledFrames generates non-overlapping layouts inside workArea for 0 through 5 windows")
    func tiledFramesAreDisjointAndContained() {
        let work = NousOSLayoutEngine.workArea(in: desktop)
        #expect(NousOSLayoutEngine.tiledFrames(count: 0, in: work).isEmpty)
        #expect(NousOSLayoutEngine.tiledFrames(count: 1, in: work) == [work])

        for count in 2...5 {
            let frames = NousOSLayoutEngine.tiledFrames(count: count, in: work)
            #expect(frames.count == count)
            for frame in frames {
                #expect(work.contains(frame))
                #expect(frame.width > 0 && frame.height > 0)
            }
            for i in 0..<frames.count {
                for j in (i + 1)..<frames.count {
                    #expect(!frames[i].intersects(frames[j]))
                }
            }
        }
    }

    @Test("cascadedFrames produces stepped frames strictly contained in workArea")
    func cascadedFramesStepCleanlyInsideWorkArea() {
        let work = NousOSLayoutEngine.workArea(in: desktop)
        #expect(NousOSLayoutEngine.cascadedFrames(count: 0, in: work).isEmpty)

        let frames = NousOSLayoutEngine.cascadedFrames(count: 4, in: work)
        #expect(frames.count == 4)
        for frame in frames {
            #expect(work.contains(frame))
            #expect(frame.width >= NousOSLayoutEngine.minimumWindowSize.width)
            #expect(frame.height >= NousOSLayoutEngine.minimumWindowSize.height)
        }
        #expect(frames[1].minX > frames[0].minX)
        #expect(frames[1].minY > frames[0].minY)
        #expect(frames[2].minX > frames[1].minX)
        #expect(frames[2].minY > frames[1].minY)
    }
}

// MARK: - Wallpaper Config Codable Tests

@Suite("Nous OS Wallpaper Config Codable")
struct NousOSWallpaperConfigCodableTests {
    @Test("NousOSWallpaperConfig round-trips dynamic, custom image, and custom video sources")
    func wallpaperConfigCodableRoundTrip() throws {
        let samples: [NousOSWallpaperConfig] = [
            NousOSWallpaperConfig(
                source: .dynamic(.prismaticGlass),
                dimAmount: 0.25,
                blurRadius: 12,
                fillMode: .fill,
                isAnimated: true
            ),
            NousOSWallpaperConfig(
                source: .customImage(filename: "mountain-1234abcd.heic"),
                dimAmount: 0.42,
                blurRadius: 6,
                fillMode: .fit,
                isAnimated: false
            ),
            NousOSWallpaperConfig(
                source: .customVideo(filename: "ocean-loop-9876ef01.mp4"),
                dimAmount: 0.0,
                blurRadius: 28,
                fillMode: .fill,
                isAnimated: true
            )
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for original in samples {
            let data = try encoder.encode(original)
            let decoded = try decoder.decode(NousOSWallpaperConfig.self, from: data)
            #expect(decoded == original)
        }
    }

    @Test("NousOSWallpaperConfig clamps out-of-range dim and blur values on init and decode")
    func wallpaperConfigClampsOutOfRangeValues() throws {
        let high = NousOSWallpaperConfig(source: .dynamic(.deepNebula), dimAmount: 4.0, blurRadius: 120)
        #expect(high.dimAmount == NousOSWallpaperConfig.dimRange.upperBound)
        #expect(high.blurRadius == NousOSWallpaperConfig.blurRange.upperBound)

        let low = NousOSWallpaperConfig(source: .dynamic(.monochromeSilk), dimAmount: -1.0, blurRadius: -5.0)
        #expect(low.dimAmount == NousOSWallpaperConfig.dimRange.lowerBound)
        #expect(low.blurRadius == NousOSWallpaperConfig.blurRange.lowerBound)

        let rawJSON = """
        {
          "source": { "kind": "dynamic", "preset": "solarHorizon" },
          "dimAmount": 9.5,
          "blurRadius": -20.0,
          "fillMode": "fit",
          "isAnimated": false
        }
        """
        let decoded = try JSONDecoder().decode(NousOSWallpaperConfig.self, from: Data(rawJSON.utf8))
        #expect(decoded.source == .dynamic(.solarHorizon))
        #expect(decoded.dimAmount == NousOSWallpaperConfig.dimRange.upperBound)
        #expect(decoded.blurRadius == NousOSWallpaperConfig.blurRange.lowerBound)
        #expect(decoded.fillMode == .fit)
        #expect(decoded.isAnimated == false)
    }
}

// MARK: - Desktop Store & Window Host Tests

@Suite("Nous OS Desktop Store & Window Host", .serialized)
@MainActor
struct NousOSDesktopStoreTests {
    @MainActor private struct Fixture {
        let directory: URL
        let defaultsDomain: String
        let defaults: UserDefaults
        let appearance: BrowserAppearanceSettings
        let preferences: BrowserPreferences
        let history: BrowserHistoryStore
        let store: NousOSDesktopStore

        func cleanUp() {
            store.shutdownAllWindows()
            defaults.removePersistentDomain(forName: defaultsDomain)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture(restoreSession: Bool = false) throws -> Fixture {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-os-core-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let domain = "NousOSCoreTests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        let appearance = BrowserAppearanceSettings(defaults: defaults)
        let preferences = BrowserPreferences(defaults: defaults)
        let history = BrowserHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let store = NousOSDesktopStore(
            appearance: appearance,
            preferences: preferences,
            history: history,
            storageDirectory: directory.appendingPathComponent("DesktopOS", isDirectory: true),
            restoreSession: restoreSession
        )
        store.updateDesktopSize(CGSize(width: 1440, height: 900), topSafeAreaInset: 0)
        return Fixture(
            directory: directory,
            defaultsDomain: domain,
            defaults: defaults,
            appearance: appearance,
            preferences: preferences,
            history: history,
            store: store
        )
    }

    @Test("Window lifecycle, focus ordering, and closing promote next topmost visible window")
    func windowLifecycleAndZOrder() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        #expect(store.windows.isEmpty)
        #expect(store.focusedWindow == nil)

        let first = store.openWindow(url: URL(string: "https://example.com"), title: "Example")
        let second = store.openWindow(url: URL(string: "https://apple.com"), title: "Apple")
        let third = store.openWindow(url: nil, title: nil)

        #expect(store.windows.count == 3)
        #expect(store.windowOrder == [first.id, second.id, third.id])
        #expect(store.focusedWindowID == third.id)

        store.focusWindow(first.id)
        #expect(store.windowOrder == [second.id, third.id, first.id])
        #expect(store.visibleWindowsOrdered.map(\.id) == [second.id, third.id, first.id])
        #expect(store.focusedWindowID == first.id)

        store.closeFocusedWindow()
        #expect(store.windows.count == 2)
        #expect(store.windowOrder == [second.id, third.id])
        #expect(store.focusedWindowID == third.id)

        store.closeWindow(second.id)
        store.closeWindow(third.id)
        #expect(store.windows.isEmpty)
        #expect(store.windowOrder.isEmpty)
        #expect(store.focusedWindowID == nil)
    }

    @Test("Minimize hides window and promotes fallback focus; restore brings it back on top")
    func minimizeAndRestoreBehavior() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let first = store.openWindow(url: URL(string: "https://example.com"))
        let second = store.openWindow(url: URL(string: "https://wikipedia.org"))
        #expect(store.focusedWindowID == second.id)

        store.minimizeFocusedWindow()
        #expect(second.isMinimized)
        #expect(second.tab.webView.isHidden)
        #expect(store.minimizedWindows.map(\.id) == [second.id])
        #expect(store.visibleWindowsOrdered.map(\.id) == [first.id])
        #expect(store.focusedWindowID == first.id)

        store.restoreWindow(second.id)
        #expect(!second.isMinimized)
        #expect(store.minimizedWindows.isEmpty)
        #expect(store.focusedWindowID == second.id)
        #expect(store.windowOrder.last == second.id)
    }

    @Test("Maximize saves preMaximizedFrame and toggling restores exact previous geometry")
    func maximizeAndUnmaximizeRoundTrip() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let initialFrame = CGRect(x: 120, y: 110, width: 640, height: 480)
        let win = store.openWindow(url: nil, frame: initialFrame)
        let clampedInitial = win.frame

        store.toggleMaximizeWindow(win.id)
        #expect(win.isMaximized)
        #expect(win.preMaximizedFrame == clampedInitial)
        #expect(win.frame == store.workArea)

        store.toggleMaximizeWindow(win.id)
        #expect(!win.isMaximized)
        #expect(win.preMaximizedFrame == nil)
        #expect(win.frame == clampedInitial)
    }

    @Test("Drag updates position, previews edge snap zone, and commits snap on endDrag")
    func dragAndEdgeSnapWorkflow() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let startFrame = CGRect(x: 200, y: 140, width: 620, height: 440)
        let win = store.openWindow(url: nil, frame: startFrame)

        // Interior drag moves without triggering snap preview.
        store.beginDrag(windowID: win.id)
        store.updateDrag(
            windowID: win.id,
            delta: CGSize(width: 40, height: 30),
            cursorInDesktop: CGPoint(x: store.workArea.midX, y: store.workArea.midY)
        )
        #expect(win.frame.origin == CGPoint(x: 240, y: 170))
        #expect(store.activeSnapZone == nil)
        store.endDrag(windowID: win.id)
        #expect(win.frame.origin == CGPoint(x: 240, y: 170))

        // Dragging cursor to left edge previews and commits .leftHalf.
        store.beginDrag(windowID: win.id)
        store.updateDrag(
            windowID: win.id,
            delta: CGSize(width: -100, height: 0),
            cursorInDesktop: CGPoint(x: store.workArea.minX + 4, y: store.workArea.midY)
        )
        #expect(store.activeSnapZone == .leftHalf)
        store.endDrag(windowID: win.id)
        #expect(store.activeSnapZone == nil)
        #expect(win.frame == NousOSLayoutEngine.frame(for: .leftHalf, in: store.workArea))

        // Disabling edgeSnapEnabled suppresses snap preview and commit.
        store.updateSettings { $0.edgeSnapEnabled = false }
        store.beginDrag(windowID: win.id)
        store.updateDrag(
            windowID: win.id,
            delta: CGSize(width: 20, height: 10),
            cursorInDesktop: CGPoint(x: store.workArea.maxX - 2, y: store.workArea.midY)
        )
        #expect(store.activeSnapZone == nil)
        store.endDrag(windowID: win.id)
        #expect(win.frame != NousOSLayoutEngine.frame(for: .rightHalf, in: store.workArea))
    }

    @Test("Tile and cascade arrange all floating windows cleanly inside workArea")
    func tileAndCascadeArrangement() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let w1 = store.openWindow()
        let w2 = store.openWindow()
        let w3 = store.openWindow()

        store.tileAllWindows()
        let tiled = [w1.frame, w2.frame, w3.frame]
        for rect in tiled { #expect(store.workArea.contains(rect)) }
        #expect(!w1.frame.intersects(w2.frame))
        #expect(!w2.frame.intersects(w3.frame))
        #expect(!w1.frame.intersects(w3.frame))

        store.cascadeWindows()
        #expect(store.workArea.contains(w1.frame))
        #expect(store.workArea.contains(w2.frame))
        #expect(store.workArea.contains(w3.frame))
        #expect(w2.frame.minX > w1.frame.minX && w2.frame.minY > w1.frame.minY)
    }

    @Test("Overlay transitions toggle cleanly and exit callback fires exclusively on requestExit")
    func overlayTransitionsAndExitCallback() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        var exitCalls = 0
        store.onRequestExit = { exitCalls += 1 }

        #expect(store.activeOverlay == .none)
        store.toggleSpotlight()
        #expect(store.activeOverlay == .spotlight)
        store.toggleSpotlight()
        #expect(store.activeOverlay == .none)

        store.toggleExpose()
        #expect(store.activeOverlay == .expose)
        store.toggleSettings()
        #expect(store.activeOverlay == .settings)
        store.dismissOverlay()
        #expect(store.activeOverlay == .none)
        #expect(exitCalls == 0)

        store.requestExit()
        #expect(exitCalls == 1)
    }

    @Test("Native pages open and reuse Library window seamlessly inside Nous OS")
    func nativePagesOpenInFloatingWindows() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let library = store.openNativePage(.library(.all))
        #expect(library.tab.nativePage == .library(.all))
        #expect(!library.tab.hasWebContent)

        let insights = store.openNativePage(.library(.insights))
        #expect(insights.id == library.id)
        #expect(insights.tab.nativePage == .library(.insights))
        #expect(store.windows.count == 1)

        let downloader = store.openNativePage(.videoDownloader)
        #expect(downloader.id != library.id)
        #expect(downloader.tab.nativePage == .videoDownloader)
        #expect(store.windows.count == 2)
    }

    @Test("Session persists to temp storageDirectory and restores windows, order, wallpaper, and settings")
    func sessionPersistenceRoundTrip() throws {
        let fixture = try makeFixture(restoreSession: false)
        defer { fixture.cleanUp() }
        let store = fixture.store

        let w1 = store.openWindow(
            url: URL(string: "https://user:secret@example.com/articles"),
            title: "Example",
            frame: CGRect(x: 80, y: 90, width: 580, height: 420)
        )
        let w2 = store.openWindow(
            url: URL(string: "https://developer.apple.com"),
            title: "Apple Developer",
            frame: CGRect(x: 320, y: 120, width: 640, height: 460)
        )
        store.toggleMaximizeWindow(w2.id)
        store.minimizeWindow(w1.id)
        store.updateWallpaper(NousOSWallpaperConfig(
            source: .dynamic(.deepNebula),
            dimAmount: 0.35,
            blurRadius: 10,
            fillMode: .fit,
            isAnimated: false
        ))
        store.updateSettings {
            $0.showsClock = false
            $0.edgeSnapEnabled = false
            $0.dockIconSize = 54
        }

        store.persistSession()
        let savedID1 = w1.id
        let savedID2 = w2.id
        let savedPreMax = w2.preMaximizedFrame
        store.shutdownAllWindows()

        // Verify JSON session Codable round-trip directly on disk.
        let data = try Data(contentsOf: store.sessionURL)
        let decodedSession = try JSONDecoder().decode(NousOSDesktopSession.self, from: data)
        #expect(decodedSession.windows.count == 2)
        #expect(decodedSession.wallpaper.source == .dynamic(.deepNebula))
        #expect(decodedSession.settings.showsClock == false)
        #expect(decodedSession.settings.dockIconSize == 54)

        // Restore into a fresh store pointing at the same temp directory.
        let restored = NousOSDesktopStore(
            appearance: fixture.appearance,
            preferences: fixture.preferences,
            history: fixture.history,
            storageDirectory: store.storageDirectory,
            restoreSession: true
        )
        defer { restored.shutdownAllWindows() }
        restored.updateDesktopSize(CGSize(width: 1440, height: 900))

        #expect(restored.windows.count == 2)
        #expect(restored.windowOrder == [savedID1, savedID2])
        #expect(restored.focusedWindowID == savedID2)

        let restored1 = try #require(restored.window(savedID1))
        let restored2 = try #require(restored.window(savedID2))
        // Credentials must be stripped from persisted URLs.
        #expect(restored1.tab.url?.absoluteString == "https://example.com/articles")
        #expect(restored1.isMinimized)
        #expect(restored2.isMaximized)
        #expect(restored2.preMaximizedFrame == savedPreMax)
        #expect(restored.wallpaper == NousOSWallpaperConfig(
            source: .dynamic(.deepNebula),
            dimAmount: 0.35,
            blurRadius: 10,
            fillMode: .fit,
            isAnimated: false
        ))
        #expect(restored.settings == NousOSDesktopSettings(
            showsClock: false,
            edgeSnapEnabled: false,
            dockIconSize: 54
        ))
    }

    @Test("hostWindow sets dialogPresentationWindow on existing and newly opened windows")
    func hostWindowPropagatesDialogPresentationWindow() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let existing = store.openWindow(url: URL(string: "https://example.com"))
        #expect(existing.tab.webView.dialogPresentationWindow == nil)

        let host = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        host.isReleasedWhenClosed = false
        defer { host.close() }

        store.hostWindow = host
        #expect(existing.tab.webView.dialogPresentationWindow === host)

        let created = store.openWindow(url: URL(string: "https://apple.com"))
        #expect(created.tab.webView.dialogPresentationWindow === host)
    }

    @Test("NousOSDesktopWindow blocks accidental closes and keeps normal level and unclamped frames")
    func desktopWindowImmersiveGuards() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let controller = NousOSDesktopController(
            appearance: fixture.appearance,
            preferences: fixture.preferences,
            history: fixture.history,
            storageDirectory: fixture.store.storageDirectory,
            restoreSession: false
        )
        defer { controller.store.shutdownAllWindows() }

        let desktopWindow = NousOSDesktopWindow(screen: screen, store: controller.store)
        desktopWindow.delegate = controller
        defer {
            desktopWindow.isExitingIntentionally = true
            desktopWindow.delegate = nil
            desktopWindow.close()
        }

        #expect(desktopWindow.styleMask == [.borderless])
        #expect(desktopWindow.level == .normal)
        #expect(desktopWindow.canBecomeKey)
        #expect(desktopWindow.canBecomeMain)
        #expect(desktopWindow.constrainFrameRect(screen.frame, to: screen) == screen.frame)

        // Closing is strictly refused unless isExitingIntentionally == true.
        #expect(controller.windowShouldClose(desktopWindow) == false)
        desktopWindow.performClose(nil)
        desktopWindow.performMiniaturize(nil)
        desktopWindow.toggleFullScreen(nil)
        desktopWindow.cancelOperation(nil)
        #expect(!desktopWindow.isMiniaturized)

        desktopWindow.isExitingIntentionally = true
        #expect(controller.windowShouldClose(desktopWindow) == true)

        // Appearance sync stays unified with BrowserAppearanceSettings.
        let savedAppAppearance = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = savedAppAppearance }
        fixture.appearance.select(.dark)
        desktopWindow.syncAppearance(with: fixture.appearance)
        #expect(desktopWindow.appearance?.name == .darkAqua)
        fixture.appearance.select(.light)
        desktopWindow.syncAppearance(with: fixture.appearance)
        #expect(desktopWindow.appearance?.name == .aqua)
        fixture.appearance.select(.system)
        desktopWindow.syncAppearance(with: fixture.appearance)
        #expect(desktopWindow.appearance == nil)
    }

    @Test("Floating window clippedSurface is flipped so webContainer sits at y=44 flush to bottom without covering titlebar")
    func floatingWindowFlippedCoordinatesAndWebContainerFrame() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let frame = CGRect(x: 100, y: 80, width: 820, height: 560)
        let item = store.openWindow(url: URL(string: "https://example.com"), title: "Example", frame: frame)
        #expect(item.tab.hasWebContent)

        let host = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        host.isReleasedWhenClosed = false
        let stage = NousOSWindowStageView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900), store: store)
        host.contentView = stage
        defer {
            stage.tearDown()
            host.close()
        }

        let floatingView = NousOSFloatingWindowView(store: store, item: item)
        stage.addSubview(floatingView)
        defer {
            floatingView.detach()
            floatingView.removeFromSuperview()
        }
        floatingView.layoutSubtreeIfNeeded()

        #expect(floatingView.isFlipped)
        #expect(floatingView.shadowContainer.isFlipped)
        #expect(floatingView.clippedSurface.isFlipped)
        #expect(floatingView.webContainer.isFlipped)
        #expect(!floatingView.webContainer.isHidden)

        let titleHeight = NousOSLayoutEngine.titleBarHeight
        let webInFloating = floatingView.webContainer.convert(floatingView.webContainer.bounds, to: floatingView)
        #expect(webInFloating.minX == 0)
        #expect(webInFloating.minY == titleHeight)
        #expect(webInFloating.maxY == floatingView.bounds.height)
        #expect(webInFloating.width == floatingView.bounds.width)
        #expect(webInFloating.height == floatingView.bounds.height - titleHeight)
        #expect(item.tab.webView.superview === floatingView.webContainer)
        #expect(item.tab.webView.frame == floatingView.webContainer.bounds)

        // Points inside the top 44pt titlebar (traffic lights & drag strip) must NEVER hit webContainer.
        for titlebarPoint in [NSPoint(x: 24, y: 22), NSPoint(x: 180, y: 22), NSPoint(x: frame.width - 40, y: 22)] {
            let pointInStage = floatingView.convert(titlebarPoint, to: stage)
            let hit = floatingView.hitTest(pointInStage)
            let hitsWeb = hit.map { $0 === floatingView.webContainer || $0.isDescendant(of: floatingView.webContainer) } ?? false
            #expect(!hitsWeb)
        }

        // Resizing keeps webContainer strictly below y=44 and flush to bottom.
        store.resizeWindow(item.id, to: CGRect(x: 100, y: 80, width: 960, height: 640))
        floatingView.apply(item: item, isActive: true)
        floatingView.layoutSubtreeIfNeeded()
        let resizedWeb = floatingView.webContainer.convert(floatingView.webContainer.bounds, to: floatingView)
        #expect(resizedWeb.minY == titleHeight)
        #expect(resizedWeb.maxY == 640)
        #expect(item.tab.webView.frame == floatingView.webContainer.bounds)
    }

    @Test("Command-Tab window switcher builds MRU order, cycles forward/reverse with wrap, restores minimized, and cancels cleanly")
    func windowSwitcherLifecycle() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        // Empty desktop ignores switcher trigger.
        store.beginOrCycleWindowSwitcher()
        #expect(store.activeOverlay == .none)
        #expect(store.switcherWindowIDs.isEmpty)

        // Single window opens switcher highlighting index 0.
        let winA = store.openWindow(url: URL(string: "https://example.com"), title: "A")
        store.beginOrCycleWindowSwitcher()
        #expect(store.activeOverlay == .windowSwitcher)
        #expect(store.switcherWindowIDs == [winA.id])
        #expect(store.switcherSelectedIndex == 0)
        store.commitWindowSwitcher()
        #expect(store.activeOverlay == .none)
        #expect(store.switcherWindowIDs.isEmpty)
        #expect(store.focusedWindowID == winA.id)

        // Multi-window MRU: visible front-to-back [C, B] followed by minimized [A].
        let winB = store.openWindow(url: URL(string: "https://apple.com"), title: "B")
        let winC = store.openWindow(url: URL(string: "https://wikipedia.org"), title: "C")
        store.minimizeWindow(winA.id)
        #expect(store.focusedWindowID == winC.id)

        store.beginOrCycleWindowSwitcher(reverse: false)
        #expect(store.activeOverlay == .windowSwitcher)
        #expect(store.switcherWindowIDs == [winC.id, winB.id, winA.id])
        #expect(store.switcherSelectedIndex == 1)

        // Forward cycling wraps around 1 -> 2 -> 0 -> 1.
        store.beginOrCycleWindowSwitcher(reverse: false)
        #expect(store.switcherSelectedIndex == 2)
        store.beginOrCycleWindowSwitcher(reverse: false)
        #expect(store.switcherSelectedIndex == 0)
        store.beginOrCycleWindowSwitcher(reverse: false)
        #expect(store.switcherSelectedIndex == 1)

        // Reverse cycling wraps around 1 -> 0 -> 2.
        store.beginOrCycleWindowSwitcher(reverse: true)
        #expect(store.switcherSelectedIndex == 0)
        store.beginOrCycleWindowSwitcher(reverse: true)
        #expect(store.switcherSelectedIndex == 2)

        // Explicit selection respects bounds.
        store.selectWindowSwitcher(index: 99)
        #expect(store.switcherSelectedIndex == 2)
        store.selectWindowSwitcher(index: -1)
        #expect(store.switcherSelectedIndex == 2)

        // Committing minimized window A restores and focuses it.
        store.commitWindowSwitcher()
        #expect(store.activeOverlay == .none)
        #expect(store.switcherWindowIDs.isEmpty)
        #expect(store.switcherSelectedIndex == 0)
        #expect(!winA.isMinimized)
        #expect(store.focusedWindowID == winA.id)

        // Reverse entry starts on last MRU window; cancel preserves current focus.
        store.beginOrCycleWindowSwitcher(reverse: true)
        #expect(store.activeOverlay == .windowSwitcher)
        #expect(store.switcherWindowIDs == [winA.id, winC.id, winB.id])
        #expect(store.switcherSelectedIndex == 2)

        // Closing highlighted window inside switcher removes it and clamps selection.
        store.closeWindow(winB.id)
        #expect(store.switcherWindowIDs == [winA.id, winC.id])
        #expect(store.switcherSelectedIndex == 1)

        store.cancelWindowSwitcher()
        #expect(store.activeOverlay == .none)
        #expect(store.switcherWindowIDs.isEmpty)
        #expect(store.focusedWindowID == winA.id)
    }

    @Test("Full-width dockHost hit-tests leftmost, center, and rightmost Dock buttons while passing outside clicks through")
    func dockHostHitTestingCoversFullCapsuleAndPassesOutsideThrough() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let desktopSize = CGSize(width: 1440, height: 900)
        store.updateDesktopSize(desktopSize, topSafeAreaInset: 0)

        let host = NSWindow(
            contentRect: NSRect(origin: .zero, size: desktopSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        host.isReleasedWhenClosed = false
        let rootView = NousOSDesktopRootView(frame: NSRect(origin: .zero, size: desktopSize), store: store)
        host.contentView = rootView
        defer {
            rootView.tearDown()
            host.contentView = nil
            host.close()
        }

        let dockHost = rootView.dockHost

        func verifyDockHitTesting() -> CGRect {
            rootView.needsLayout = true
            rootView.layoutSubtreeIfNeeded()
            dockHost.layoutSubtreeIfNeeded()

            #expect(dockHost.frame.minX == 0)
            #expect(dockHost.frame.width == desktopSize.width)
            #expect(dockHost.frame.maxY == desktopSize.height)

            let capsule = dockHost.interactiveCapsuleRectInBounds()
            let expectedHeight = CGFloat(NousOSDesktopSettings.clampDockIconSize(store.settings.dockIconSize)) + 22
            #expect(capsule.width > 300)
            #expect(abs(capsule.height - expectedHeight) <= 2)
            #expect(abs(capsule.midX - dockHost.bounds.midX) < 1.0)

            // Far-left (Spotlight), middle, and far-right (Settings) buttons must all hit-test inside dockHost.
            let interactiveLocalPoints = [
                NSPoint(x: capsule.minX + 18, y: capsule.midY),
                NSPoint(x: capsule.midX, y: capsule.midY),
                NSPoint(x: capsule.maxX - 18, y: capsule.midY)
            ]
            for local in interactiveLocalPoints {
                let pointInRoot = dockHost.convert(local, to: rootView)
                #expect(dockHost.isPointInInteractiveDockArea(local))
                #expect(dockHost.hitTest(pointInRoot) != nil)
                #expect(rootView.isPointInSystemChrome(pointInRoot))
            }

            // Tooltip strip above capsule, left/right empty desktop margins, and bottom margin below capsule pass through.
            let aboveCapsuleY = dockHost.isFlipped ? (capsule.minY - 14) : (capsule.maxY + 14)
            let belowCapsuleY = dockHost.isFlipped ? (dockHost.bounds.height - 2) : 2
            let passthroughLocalPoints = [
                NSPoint(x: capsule.midX, y: aboveCapsuleY),
                NSPoint(x: capsule.minX - 24, y: capsule.midY),
                NSPoint(x: capsule.maxX + 24, y: capsule.midY),
                NSPoint(x: capsule.midX, y: belowCapsuleY)
            ]
            for local in passthroughLocalPoints {
                let pointInRoot = dockHost.convert(local, to: rootView)
                #expect(!dockHost.isPointInInteractiveDockArea(local))
                #expect(dockHost.hitTest(pointInRoot) == nil)
                #expect(!rootView.isPointInSystemChrome(pointInRoot))
            }
            return capsule
        }

        // Measure compact Dock with 0 open windows first.
        let compactCapsule = verifyDockHitTesting()

        // Open 4 windows to grow the Dock dynamically and verify real .onGeometryChange expansion.
        for index in 0..<4 {
            _ = store.openWindow(url: URL(string: "https://example\(index).com"), title: "Page \(index)")
        }
        let expandedCapsule = verifyDockHitTesting()
        #expect(expandedCapsule.width > compactCapsule.width)
    }

    @Test("Capture shortcuts dispatch Screenshot, Record Screen, and Capture Page inside Nous OS and open editors as floating windows")
    func captureShortcutsDispatchInsideNousOS() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let store = fixture.store

        let defaultProvider: (CaptureShortcuts.Action) -> CaptureShortcut? = { $0.defaultShortcut }

        var triggered: [CaptureShortcuts.Action] = []
        for action in CaptureShortcuts.Action.allCases {
            let shortcut = action.defaultShortcut
            let handled = store.handleCaptureShortcut(
                keyCode: shortcut.keyCode,
                modifierFlags: shortcut.flags,
                shortcutProvider: defaultProvider
            ) { triggered.append($0) }
            #expect(handled)
        }
        #expect(triggered == CaptureShortcuts.Action.allCases)

        // Custom user shortcut dispatches cleanly; disabled (nil) shortcut does not fire.
        let customShot = CaptureShortcut(
            keyCode: 12,
            modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue
        )
        var customTriggered: [CaptureShortcuts.Action] = []
        let customProvider: (CaptureShortcuts.Action) -> CaptureShortcut? = { action in
            action == .screenshot ? customShot : nil
        }
        #expect(store.handleCaptureShortcut(
            keyCode: customShot.keyCode,
            modifierFlags: customShot.flags,
            shortcutProvider: customProvider
        ) { customTriggered.append($0) })
        #expect(customTriggered == [.screenshot])
        #expect(!store.handleCaptureShortcut(
            keyCode: CaptureShortcuts.Action.recording.defaultShortcut.keyCode,
            modifierFlags: CaptureShortcuts.Action.recording.defaultShortcut.flags,
            shortcutProvider: customProvider
        ) { _ in Issue.record("Disabled recording shortcut should not fire") })

        // Non-matching shortcut is not consumed.
        let unmatched = store.handleCaptureShortcut(
            keyCode: 0,
            modifierFlags: [.command],
            shortcutProvider: defaultProvider
        ) { _ in Issue.record("Unexpected capture action triggered") }
        #expect(!unmatched)

        // Screenshot and Recording editors open cleanly as floating native windows inside Nous OS.
        let shotWin = store.openNativePage(.screenshot("capture-test.png"))
        #expect(shotWin.tab.nativePage == .screenshot("capture-test.png"))
        #expect(!shotWin.tab.hasWebContent)

        let recWin = store.openNativePage(.recording("recording-test.mp4"))
        #expect(recWin.tab.nativePage == .recording("recording-test.mp4"))
        #expect(!recWin.tab.hasWebContent)
        #expect(store.windows.count == 2)
    }
}

// MARK: - Four-Finger Trackpad Gesture Tests

@Suite("Nous OS Four-Finger Trackpad Gesture Tracker")
struct NousOSFourFingerGestureTrackerTests {
    private func cluster(centerX: CGFloat, centerY: CGFloat, count: Int) -> [CGPoint] {
        (0..<count).map { index in
            CGPoint(x: centerX + CGFloat(index) * 0.04, y: centerY)
        }
    }

    @Test("Four-finger swipe up and down fire once per gesture and reset on finger lift")
    func fourFingerSwipeUpAndDownLatchAndReset() {
        var tracker = NousOSFourFingerGestureTracker()

        // Touch down with 4 fingers establishes baseline centroid.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.4, centerY: 0.30, count: 4)) == nil)
        // Below vertical threshold does not fire.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.41, centerY: 0.38, count: 4)) == nil)
        // Crossing vertical threshold (>= 0.12) fires .swipeUp once.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.42, centerY: 0.44, count: 4)) == .swipeUp)
        // Continued upward drag stays latched (does not re-trigger).
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.42, centerY: 0.72, count: 4)) == nil)

        // Lifting a finger resets latch.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.42, centerY: 0.72, count: 3)) == nil)

        // New 4-finger swipe down triggers .swipeDown once.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.5, centerY: 0.70, count: 4)) == nil)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.49, centerY: 0.55, count: 4)) == .swipeDown)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.48, centerY: 0.20, count: 4)) == nil)

        // Complete lift resets cleanly.
        #expect(tracker.process(normalizedTouches: []) == nil)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.5, centerY: 0.30, count: 4)) == nil)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.5, centerY: 0.45, count: 4)) == .swipeUp)
    }

    @Test("Non-four-finger touches and horizontal four-finger swipes are ignored")
    func ignoresWrongFingerCountAndHorizontalSwipes() {
        var tracker = NousOSFourFingerGestureTracker()

        for count in [1, 2, 3, 5] {
            #expect(tracker.process(normalizedTouches: cluster(centerX: 0.4, centerY: 0.20, count: count)) == nil)
            #expect(tracker.process(normalizedTouches: cluster(centerX: 0.4, centerY: 0.65, count: count)) == nil)
        }

        // Horizontal-dominant 4-finger swipe (abs(dy) <= abs(dx) * 1.35) must be ignored.
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.25, centerY: 0.40, count: 4)) == nil)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.50, centerY: 0.54, count: 4)) == nil)
        #expect(tracker.process(normalizedTouches: cluster(centerX: 0.70, centerY: 0.25, count: 4)) == nil)
    }
}
