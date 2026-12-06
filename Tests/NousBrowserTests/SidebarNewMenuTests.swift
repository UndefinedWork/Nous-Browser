import AppKit
import Foundation
import Testing
@testable import NousBrowser

@Suite("Sidebar Add New menu", .serialized)
@MainActor
struct SidebarNewMenuTests {
    @MainActor private struct Fixture {
        let directory: URL
        let controller: BrowserController

        func cleanUp() {
            controller.shutdown()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture(isPrivate: Bool = false) throws -> Fixture {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-sidebar-new-menu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sessionURL = directory.appendingPathComponent("session.json")
        let model = BrowserModel(sessionURL: sessionURL, restoreSession: false, loadSelectedTab: false,
                                 startWithBlankTab: true, isPrivate: isPrivate)
        let history = BrowserHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let controller = BrowserController(model: model, history: history)
        return Fixture(directory: directory, controller: controller)
    }

    private func assertCleanSeparators(_ menu: NSMenu, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(menu.items.first?.isSeparatorItem == false, sourceLocation: sourceLocation)
        #expect(menu.items.last?.isSeparatorItem == false, sourceLocation: sourceLocation)
        for index in 1..<menu.items.count {
            #expect(!(menu.items[index - 1].isSeparatorItem && menu.items[index].isSeparatorItem),
                    sourceLocation: sourceLocation)
        }
    }

    @Test("Regular window menu includes Library and Nous OS with icons, shortcuts, and clean placement")
    func regularWindowIncludesLibraryAndNousOS() throws {
        let fixture = try makeFixture(isPrivate: false)
        defer { fixture.cleanUp() }

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()

        let downloadTitle = L10n.string("Download Video")
        let nousOSTitle = L10n.string("Nous OS")
        let libraryTitle = L10n.string("Library")
        let settingsTitle = L10n.string("Settings")

        let downloadIndex = try #require(menu.items.firstIndex { $0.title == downloadTitle })
        let nousOSIndex = try #require(menu.items.firstIndex { $0.title == nousOSTitle })
        let libraryIndex = try #require(menu.items.firstIndex { $0.title == libraryTitle })
        let settingsIndex = try #require(menu.items.firstIndex { $0.title == settingsTitle })

        let nousOSItem = menu.items[nousOSIndex]
        #expect(nousOSItem.isEnabled)
        #expect(nousOSItem.image != nil)
        #expect(downloadIndex < nousOSIndex)
        #expect(nousOSIndex < libraryIndex)
        #expect(menu.items[nousOSIndex - 1].isSeparatorItem)
        #expect(menu.items[nousOSIndex + 1].isSeparatorItem)

        let libraryItem = menu.items[libraryIndex]
        #expect(libraryItem.isEnabled)
        #expect(libraryItem.image != nil)
        #expect(libraryItem.keyEquivalent == "l")
        #expect(libraryItem.keyEquivalentModifierMask == [.command, .shift])
        #expect(libraryIndex < settingsIndex)
        // Library sits right above Settings in the bottom section, separated from Nous OS above.
        #expect(menu.items[libraryIndex - 1].isSeparatorItem)
        #expect(settingsIndex == libraryIndex + 1)

        assertCleanSeparators(menu)
    }

    @Test("Selecting Library from the '+' menu dismisses the address bar and opens nous://library")
    func selectingLibraryOpensNativePage() async throws {
        let fixture = try makeFixture(isPrivate: false)
        defer { fixture.cleanUp() }

        fixture.controller.showAddress(animated: false)
        #expect(fixture.controller.isAddressPresented)

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()
        let libraryIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Library") })

        withExtendedLifetime(source) {
            menu.performActionForItem(at: libraryIndex)
        }

        try await waitForBrowserTest {
            fixture.controller.model.selectedTab?.nativePage == .library(.all)
                && !fixture.controller.isAddressPresented
        }
        #expect(fixture.controller.model.selectedTab?.url == NativePage.library(.all).url)
    }

    @Test("Selecting Library reuses an existing Library tab and navigates to the All section")
    func selectingLibraryReusesExistingLibraryTab() async throws {
        let fixture = try makeFixture(isPrivate: false)
        defer { fixture.cleanUp() }

        fixture.controller.model.openNativePage(.library(.bookmarks))
        let existingTabID = try #require(fixture.controller.model.selectedTabID)
        #expect(fixture.controller.model.selectedTab?.nativePage == .library(.bookmarks))

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()
        let libraryIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Library") })

        withExtendedLifetime(source) {
            menu.performActionForItem(at: libraryIndex)
        }

        try await waitForBrowserTest {
            fixture.controller.model.selectedTab?.nativePage == .library(.all)
        }
        #expect(fixture.controller.model.selectedTabID == existingTabID)
        #expect(fixture.controller.model.tabs.count == 1)
    }

    @Test("Selecting Nous OS from the '+' menu dismisses the address bar and invokes onEnterNousOS")
    func selectingNousOSInvokesEntryCallback() async throws {
        let fixture = try makeFixture(isPrivate: false)
        defer { fixture.cleanUp() }

        var enteredCount = 0
        fixture.controller.onEnterNousOS = { enteredCount += 1 }
        fixture.controller.showAddress(animated: false)
        #expect(fixture.controller.isAddressPresented)

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()
        let nousOSIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Nous OS") })

        withExtendedLifetime(source) {
            menu.performActionForItem(at: nousOSIndex)
        }

        try await waitForBrowserTest {
            enteredCount == 1 && !fixture.controller.isAddressPresented
        }
        #expect(enteredCount == 1)
    }

    @Test("Private window menu omits Library while keeping Nous OS and clean separators")
    func privateWindowOmitsLibraryAndKeepsNousOS() async throws {
        let fixture = try makeFixture(isPrivate: true)
        defer { fixture.cleanUp() }

        var enteredCount = 0
        fixture.controller.onEnterNousOS = { enteredCount += 1 }

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()

        #expect(menu.items.first { $0.title == L10n.string("Library") } == nil)
        #expect(menu.items.first { $0.title == L10n.string("Extensions") } == nil)
        #expect(menu.items.first { $0.title == L10n.string("Download Video") } != nil)
        #expect(menu.items.first { $0.title == L10n.string("Settings") } != nil)

        let nousOSIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Nous OS") })
        #expect(menu.items[nousOSIndex].isEnabled)
        #expect(menu.items[nousOSIndex].image != nil)
        assertCleanSeparators(menu)

        withExtendedLifetime(source) {
            menu.performActionForItem(at: nousOSIndex)
        }

        try await waitForBrowserTest { enteredCount == 1 }
        #expect(enteredCount == 1)
    }
}
