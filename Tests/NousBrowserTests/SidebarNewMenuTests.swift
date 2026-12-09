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

    /// Splits a menu into groups separated by `.separator()` items.
    private func groups(in menu: NSMenu) -> [[String]] {
        var result: [[String]] = [[]]
        for item in menu.items {
            if item.isSeparatorItem {
                result.append([])
            } else {
                result[result.count - 1].append(item.title)
            }
        }
        return result
    }

    @Test("Regular window menu groups items in user-intuitive order including OpenPencil")
    func regularWindowUsesLogicalFourGroupOrder() throws {
        let fixture = try makeFixture(isPrivate: false)
        defer { fixture.cleanUp() }

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()

        let expectedGroups: [[String]] = [
            [
                L10n.string("New Tab"),
                L10n.string("New Group"),
                L10n.string("New Window"),
                L10n.string("New Private Window")
            ],
            [
                L10n.string("Spaces"),
                L10n.string("Nous OS")
            ],
            [
                L10n.string("Design Studio"),
                L10n.string("Screenshot"),
                L10n.string("Record Screen"),
                L10n.string("Download Video")
            ],
            [
                L10n.string("Library"),
                L10n.string("Extensions"),
                L10n.string("Settings")
            ]
        ]

        #expect(groups(in: menu) == expectedGroups)
        assertCleanSeparators(menu)

        let designIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Design Studio") })
        let designItem = menu.items[designIndex]
        #expect(designItem.isEnabled)
        #expect(designItem.image != nil)

        let nousOSIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Nous OS") })
        let nousOSItem = menu.items[nousOSIndex]
        #expect(nousOSItem.isEnabled)
        #expect(nousOSItem.image != nil)

        let libraryIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Library") })
        let libraryItem = menu.items[libraryIndex]
        #expect(libraryItem.isEnabled)
        #expect(libraryItem.image != nil)
        #expect(libraryItem.keyEquivalent == "l")
        #expect(libraryItem.keyEquivalentModifierMask == [.command, .shift])

        let settingsIndex = try #require(menu.items.firstIndex { $0.title == L10n.string("Settings") })
        #expect(settingsIndex == menu.items.count - 1)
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

    @Test("Private window menu omits Library and Extensions while keeping OpenPencil, Nous OS, and clean separators")
    func privateWindowOmitsLibraryAndExtensionsCleanly() async throws {
        let fixture = try makeFixture(isPrivate: true)
        defer { fixture.cleanUp() }

        var enteredCount = 0
        fixture.controller.onEnterNousOS = { enteredCount += 1 }

        let source = SidebarNewMenu(controller: fixture.controller, newGroup: {}, newSpace: {})
        let menu = source.makeMenu()

        #expect(menu.items.first { $0.title == L10n.string("Library") } == nil)
        #expect(menu.items.first { $0.title == L10n.string("Extensions") } == nil)
        #expect(menu.items.first { $0.title == L10n.string("Design Studio") } != nil)
        #expect(menu.items.first { $0.title == L10n.string("Download Video") } != nil)
        #expect(menu.items.last?.title == L10n.string("Settings"))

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
