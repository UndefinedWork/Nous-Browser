import AppKit
import SwiftUI

// MARK: - Window Chrome View

/// Floating Nous OS window frame chrome: 44pt Liquid Glass titlebar with drag handle,
/// pure-circle controls, pure-capsule address bar, snap/tiling popover, loading accent,
/// plus New Tab launcher start page, native Nous pages, and page error overlay.
struct NousOSWindowChromeView: View {
    let store: NousOSDesktopStore
    let windowID: UUID

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isEditingAddress = false
    @State private var addressDraft = ""
    @State private var addressEditToken = UUID()
    @State private var showsSnapPopover = false
    @State private var isAddressHovered = false

    private var item: NousOSWindowItem? {
        store.windows.first { $0.id == windowID }
    }

    private var isWindowActive: Bool {
        store.focusedWindowID == windowID && store.activeOverlay == .none
    }

    var body: some View {
        if let item {
            let tab = item.tab
            VStack(spacing: 0) {
                titleBar(item: item, tab: tab)
                windowBody(item: item, tab: tab)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: item.addressFocusToken) { _, _ in
                beginEditingAddress(tab: tab)
            }
            .onChange(of: store.focusedWindowID) { _, newFocused in
                if newFocused != windowID && isEditingAddress {
                    isEditingAddress = false
                }
            }
            .onChange(of: store.activeOverlay) { _, newOverlay in
                if newOverlay != .none {
                    isEditingAddress = false
                    showsSnapPopover = false
                }
            }
        } else {
            Color.clear
        }
    }

    // MARK: - Window Backdrop

    @ViewBuilder
    private var glassBodyBackdrop: some View {
        if reduceTransparency {
            NousOSDesign.fallbackGlassFill(colorScheme: colorScheme)
        } else {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                (colorScheme == .dark ? Color(white: 0.08).opacity(0.42) : Color.white.opacity(0.46))
            }
        }
    }

    // MARK: - 44pt Liquid Glass Titlebar

    private func titleBar(item: NousOSWindowItem, tab: BrowserTab) -> some View {
        ZStack(alignment: .bottom) {
            // Luminous translucent titlebar base
            titleBarMaterial

            // AppKit screen-space drag handle behind interactive controls
            NousOSDragHandleView(store: store, windowID: windowID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 8) {
                // Left: Pure-circle traffic dots + pure-circle navigation controls
                HStack(spacing: 10) {
                    NousOSTrafficLights(
                        isWindowActive: isWindowActive,
                        isMaximized: item.isMaximized,
                        onClose: { store.closeWindow(windowID) },
                        onMinimize: { store.minimizeWindow(windowID) },
                        onMaximize: { store.toggleMaximizeWindow(windowID) }
                    )

                    HStack(spacing: 4) {
                        NousOSCircleButton(
                            "chevron.left",
                            label: L10n.string("Back"),
                            size: NousOSDesign.circleButtonSmall,
                            symbolSize: 11,
                            symbolWeight: .semibold
                        ) {
                            store.focusWindow(windowID)
                            store.goBack(windowID)
                        }
                        .disabled(!tab.canGoBack)

                        NousOSCircleButton(
                            "chevron.right",
                            label: L10n.string("Forward"),
                            size: NousOSDesign.circleButtonSmall,
                            symbolSize: 11,
                            symbolWeight: .semibold
                        ) {
                            store.focusWindow(windowID)
                            store.goForward(windowID)
                        }
                        .disabled(!tab.canGoForward)

                        NousOSCircleButton(
                            tab.isLoading ? "xmark" : "arrow.clockwise",
                            label: L10n.string(tab.isLoading ? "Stop Loading" : "Reload"),
                            size: NousOSDesign.circleButtonSmall,
                            symbolSize: 10.5,
                            symbolWeight: .semibold
                        ) {
                            store.focusWindow(windowID)
                            if tab.isLoading {
                                store.stopLoading(windowID)
                            } else {
                                store.reload(windowID)
                            }
                        }
                        .disabled(!tab.hasWebContent)
                    }
                }
                .fixedSize()

                Spacer(minLength: 4)

                // Center: Pure-capsule glass Address / URL Pill (generous drag space on both sides)
                addressCapsule(item: item, tab: tab)
                    .frame(maxWidth: 380)
                    .layoutPriority(1)

                Spacer(minLength: 4)

                // Right: Bookmark circle (when browsing) + Snap/Tiling Popover circle
                HStack(spacing: 5) {
                    if tab.hasWebContent, let url = tab.url {
                        let bookmarked = LibraryStore.shared.isBookmarked(url)
                        NousOSCircleButton(
                            bookmarked ? "star.fill" : "star",
                            label: L10n.string(bookmarked ? "Remove Bookmark" : "Add Bookmark"),
                            size: NousOSDesign.circleButtonSmall,
                            symbolSize: 11,
                            isActive: bookmarked,
                            tint: bookmarked ? .yellow : nil
                        ) {
                            store.focusWindow(windowID)
                            store.toggleBookmark(windowID)
                        }
                    }

                    NousOSCircleButton(
                        "uiwindow.split.2x1",
                        label: L10n.string("Window Layout"),
                        help: L10n.string("Snap & Tile Window"),
                        size: NousOSDesign.circleButtonSmall,
                        symbolSize: 11.5,
                        isActive: showsSnapPopover
                    ) {
                        store.focusWindow(windowID)
                        showsSnapPopover.toggle()
                    }
                    .popover(isPresented: $showsSnapPopover, arrowEdge: .bottom) {
                        NousOSWindowSnapPopover(
                            isMaximized: item.isMaximized,
                            onSnap: { zone in
                                showsSnapPopover = false
                                if zone == .maximize && item.isMaximized {
                                    store.toggleMaximizeWindow(windowID)
                                } else {
                                    store.snapWindow(windowID, to: zone)
                                }
                            },
                            onTileAll: {
                                showsSnapPopover = false
                                store.tileAllWindows()
                            },
                            onCascade: {
                                showsSnapPopover = false
                                store.cascadeWindows()
                            }
                        )
                    }
                }
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(height: NousOSDesign.windowTitleBarHeight)
            .environment(\.nousOSInsideGlassContainer, true)

            // Bottom hairline divider
            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08))
                .frame(height: 0.5)
                .allowsHitTesting(false)

            // Subtle loading progress accent pinned to bottom of 44pt titlebar (always above webContainer)
            if tab.isLoading {
                GeometryReader { proxy in
                    let progress = max(0.08, min(1.0, tab.estimatedProgress))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.cyan.opacity(0.95)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(28, proxy.size.width * progress), height: 2)
                        .shadow(color: Color.accentColor.opacity(0.55), radius: 4, y: 0)
                        .animation(NousOSMotion.resolved(NousOSMotion.spring, reduceMotion: reduceMotion), value: progress)
                }
                .frame(height: 2)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(height: NousOSDesign.windowTitleBarHeight)
        .clipped()
    }

    @ViewBuilder
    private var titleBarMaterial: some View {
        if reduceTransparency {
            NousOSDesign.fallbackGlassFill(colorScheme: colorScheme)
        } else {
            ZStack {
                Rectangle()
                    .fill(.thinMaterial)
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color.white.opacity(isWindowActive ? 0.07 : 0.03), Color.black.opacity(0.18)]
                        : [Color.white.opacity(isWindowActive ? 0.56 : 0.34), Color.white.opacity(0.16)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Pure-Capsule Address Bar

    @ViewBuilder
    private func addressCapsule(item: NousOSWindowItem, tab: BrowserTab) -> some View {
        let capsuleStyle: NousOSGlassStyle = isEditingAddress
            ? .tinted(Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.10))
            : (isWindowActive ? .regular : .clear)

        HStack(spacing: 7) {
            if isEditingAddress {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                NousOSInlineAddressField(
                    text: $addressDraft,
                    placeholder: L10n.string("Search or enter URL"),
                    onSubmit: { submitAddressEdit(tab: tab) },
                    onCancel: { cancelAddressEdit(tab: tab) }
                )
                .id(addressEditToken)
                .frame(height: 20)

                if !addressDraft.isEmpty {
                    Button {
                        addressDraft = ""
                        addressEditToken = UUID()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("Clear"))
                }
            } else {
                Button {
                    beginEditingAddress(tab: tab)
                } label: {
                    HStack(spacing: 7) {
                        addressLeadingIcon(tab: tab)

                        Text(addressDisplayText(tab: tab))
                            .font(.system(size: 12, weight: tab.url != nil ? .medium : .regular))
                            .foregroundStyle(tab.url != nil ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if let host = secondaryHostText(tab: tab) {
                            Text(host)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("Address Bar"))
                .help(tab.url?.absoluteString ?? L10n.string("Search or enter URL"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .frame(minWidth: 150, maxWidth: .infinity)
        .nousOSGlass(
            in: Capsule(),
            style: capsuleStyle,
            interactive: true,
            showsRim: true,
            rimOpacity: isEditingAddress ? 1.35 : (isAddressHovered ? 1.05 : 0.72),
            rimWidth: isEditingAddress ? 1.0 : 0.65
        )
        .onHover { isAddressHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isEditingAddress)
    }

    @ViewBuilder
    private func addressLeadingIcon(tab: BrowserTab) -> some View {
        if let nativePage = tab.nativePage {
            Image(systemName: nativePage.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.78))
        } else if let favicon = tab.favicon {
            Image(nsImage: favicon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 14, height: 14)
                .clipShape(Circle())
        } else if tab.isLoading {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.75)
                .frame(width: 14, height: 14)
        } else if tab.url != nil {
            Image(systemName: "globe")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.78))
        } else {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.78))
        }
    }

    private func addressDisplayText(tab: BrowserTab) -> String {
        if let nativePage = tab.nativePage {
            return nativePage.title(fallback: tab.title)
        }
        guard let url = tab.url else {
            return L10n.string("Search or enter URL")
        }
        let cleanTitle = tab.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty, cleanTitle != L10n.string("New Tab") {
            return cleanTitle
        }
        return Self.cleanHost(for: url) ?? url.absoluteString
    }

    private func secondaryHostText(tab: BrowserTab) -> String? {
        guard tab.nativePage == nil, let url = tab.url,
              let host = Self.cleanHost(for: url) else { return nil }
        let primary = addressDisplayText(tab: tab).lowercased()
        if primary == host.lowercased() || primary.contains(host.lowercased()) {
            return nil
        }
        return host
    }

    private static func cleanHost(for url: URL) -> String? {
        guard let host = url.host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func beginEditingAddress(tab: BrowserTab) {
        store.focusWindow(windowID)
        addressDraft = tab.url?.absoluteString ?? ""
        addressEditToken = UUID()
        isEditingAddress = true
    }

    private func submitAddressEdit(tab: BrowserTab) {
        let trimmed = addressDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        isEditingAddress = false
        guard !trimmed.isEmpty else { return }
        store.navigateWindow(windowID, input: trimmed)
    }

    private func cancelAddressEdit(tab: BrowserTab) {
        isEditingAddress = false
        if tab.hasWebContent {
            store.hostWindow?.makeFirstResponder(tab.webView)
        }
    }

    // MARK: - Window Body

    @ViewBuilder
    private func windowBody(item: NousOSWindowItem, tab: BrowserTab) -> some View {
        ZStack {
            if tab.hasWebContent {
                if let error = tab.errorDescription {
                    NousOSPageErrorView(
                        message: error,
                        url: tab.url,
                        onReload: { store.reload(windowID) },
                        onCopyLink: { _ = store.copyURL(windowID) }
                    )
                    .background(glassBodyBackdrop)
                } else {
                    // Covered by AppKit webContainer hosting tab.webView
                    Color(nsColor: .textBackgroundColor)
                }
            } else if let nativePage = tab.nativePage {
                nativePageHost(page: nativePage)
                    .background(glassBodyBackdrop)
            } else {
                NousOSStartPageView(store: store, windowID: windowID)
                    .background(glassBodyBackdrop)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.nousOSInsideGlassContainer, true)
    }

    @ViewBuilder
    private func nativePageHost(page: NativePage) -> some View {
        switch page {
        case .library(let section):
            NousOSNativeLibraryView(store: store, windowID: windowID, initialSection: section)
        case .screenshot, .recording:
            if let capture = LibraryStore.shared.capture(for: page) {
                if capture.kind == .screenshot {
                    ScreenshotEditorView(capture: capture)
                } else {
                    RecordingEditorView(capture: capture)
                }
            } else {
                CaptureUnavailableView(name: page.title(fallback: ""))
            }
        case .videoDownloader:
            NousOSNativeVideoDownloaderView(store: store)
        }
    }
}

// MARK: - Window Snap & Tiling Popover

private struct NousOSWindowSnapPopover: View {
    let isMaximized: Bool
    let onSnap: (NousOSSnapZone) -> Void
    let onTileAll: () -> Void
    let onCascade: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.string("Snap Window"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            // Primary Fill + Halves
            HStack(spacing: 8) {
                snapTile(
                    zone: .leftHalf,
                    symbol: NousOSSnapZone.leftHalf.symbolName,
                    label: NousOSSnapZone.leftHalf.displayName
                )
                snapTile(
                    zone: .maximize,
                    symbol: isMaximized ? "arrow.down.right.and.arrow.up.left" : NousOSSnapZone.maximize.symbolName,
                    label: L10n.string(isMaximized ? "Restore Window" : "Fill Screen")
                )
                snapTile(
                    zone: .rightHalf,
                    symbol: NousOSSnapZone.rightHalf.symbolName,
                    label: NousOSSnapZone.rightHalf.displayName
                )
            }

            // 2x2 Corners Grid
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    snapTile(zone: .topLeft, symbol: NousOSSnapZone.topLeft.symbolName, label: NousOSSnapZone.topLeft.displayName)
                    snapTile(zone: .topRight, symbol: NousOSSnapZone.topRight.symbolName, label: NousOSSnapZone.topRight.displayName)
                }
                HStack(spacing: 6) {
                    snapTile(zone: .bottomLeft, symbol: NousOSSnapZone.bottomLeft.symbolName, label: NousOSSnapZone.bottomLeft.displayName)
                    snapTile(zone: .bottomRight, symbol: NousOSSnapZone.bottomRight.symbolName, label: NousOSSnapZone.bottomRight.displayName)
                }
            }

            Divider().opacity(0.4)

            // Multi-window Arrange pills
            HStack(spacing: 8) {
                Button {
                    onTileAll()
                } label: {
                    Label(L10n.string("Tile All"), systemImage: "square.grid.2x2")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NousOSCapsuleButtonStyle(height: 30, horizontalPadding: 12))

                Button {
                    onCascade()
                } label: {
                    Label(L10n.string("Cascade"), systemImage: "square.stack.3d.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NousOSCapsuleButtonStyle(height: 30, horizontalPadding: 12))
            }
        }
        .padding(14)
        .frame(width: 264)
    }

    private func snapTile(zone: NousOSSnapZone, symbol: String, label: String) -> some View {
        Button {
            onSnap(zone)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .nousOSGlass(
                in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                style: .regular,
                interactive: true,
                rimOpacity: 0.75
            )
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

// MARK: - Liquid Glass Start Page (New Floating Window)

private struct NousOSStartPageView: View {
    let store: NousOSDesktopStore
    let windowID: UUID

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""

    private static let brandLogo: NSImage? = Bundle.main.url(forResource: "NewTabLogo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    private var recentBookmarks: [LibraryBookmark] {
        Array(LibraryStore.shared.bookmarks.prefix(6))
    }

    private var recentHistory: [BrowserHistoryEntry] {
        Array(store.history.entries.prefix(6))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                brandHeader
                searchCapsule
                quickAccessSection
                builtInAppsSection
                if !recentBookmarks.isEmpty {
                    savedBookmarksSection
                } else if !recentHistory.isEmpty {
                    recentlyVisitedSection
                }
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 28)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private var brandHeader: some View {
        VStack(spacing: 12) {
            ZStack {
                if let logo = Self.brandLogo {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 58, height: 58)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.cyan],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 58, height: 58)
                    Image(systemName: "sparkles")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: 1.1), lineWidth: 0.85)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.accentColor.opacity(colorScheme == .dark ? 0.36 : 0.22), radius: 16, y: 6)

            Text(L10n.string("Nous OS"))
                .font(.custom("InstrumentSerif-Regular", size: 32))
                .foregroundStyle(.primary)

            Text(L10n.string("More room for the web."))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
    }

    private var searchCapsule: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            TextField(L10n.string("Search or enter URL"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit {
                    submitSearch()
                }

            if !query.isEmpty {
                NousOSCircleButton(
                    "arrow.right",
                    label: L10n.string("Open"),
                    size: 28,
                    symbolSize: 12,
                    symbolWeight: .semibold,
                    isActive: true,
                    tint: .accentColor
                ) {
                    submitSearch()
                }
            } else {
                Text(verbatim: "⌘L")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06), in: Capsule())
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 46)
        .frame(maxWidth: 480)
        .nousOSGlass(
            in: Capsule(),
            style: .regular,
            interactive: true,
            showsRim: true,
            rimOpacity: 1.15
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 18, y: 8)
    }

    @ViewBuilder
    private var quickAccessSection: some View {
        if !store.preferences.quickLinks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel(L10n.string("Quick Access"))
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 94, maximum: 124), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(store.preferences.quickLinks) { link in
                        StartPageQuickLinkButton(link: link) {
                            store.navigateWindow(windowID, input: link.url.absoluteString)
                        }
                    }
                }
            }
        }
    }

    private var builtInAppsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel(L10n.string("Nous Apps"))
            HStack(spacing: 10) {
                builtInAppPill(
                    title: L10n.string("Library"),
                    symbol: "books.vertical",
                    tint: .indigo
                ) {
                    store.navigateWindow(windowID, input: NativePage.library(.all).url.absoluteString)
                }

                builtInAppPill(
                    title: L10n.string("Video Downloader"),
                    symbol: "arrow.down.square",
                    tint: .pink
                ) {
                    store.navigateWindow(windowID, input: NativePage.videoDownloader.url.absoluteString)
                }

                builtInAppPill(
                    title: L10n.string("Insights"),
                    symbol: "chart.bar.xaxis",
                    tint: .teal
                ) {
                    store.navigateWindow(windowID, input: NativePage.library(.insights).url.absoluteString)
                }

                builtInAppPill(
                    title: L10n.string("Wallpaper"),
                    symbol: "photo.on.rectangle.angled",
                    tint: .cyan
                ) {
                    NousOSSettingsNavigation.shared.selectedTab = .wallpaper
                    if store.activeOverlay != .settings {
                        store.toggleSettings()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var savedBookmarksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(L10n.string("Bookmarks"))
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 10)],
                spacing: 10
            ) {
                ForEach(recentBookmarks) { bookmark in
                    Button {
                        store.navigateWindow(windowID, input: bookmark.url.absoluteString)
                    } label: {
                        HStack(spacing: 10) {
                            QuickLinkIcon(url: bookmark.url)
                                .frame(width: 20, height: 20)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bookmark.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(bookmark.url.host ?? bookmark.url.absoluteString)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .nousOSGlass(in: Capsule(), style: .regular, interactive: true, rimOpacity: 0.78)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentlyVisitedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(L10n.string("Recently Visited"))
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 10)],
                spacing: 10
            ) {
                ForEach(recentHistory) { entry in
                    Button {
                        store.navigateWindow(windowID, input: entry.url.absoluteString)
                    } label: {
                        HStack(spacing: 10) {
                            QuickLinkIcon(url: entry.url)
                                .frame(width: 20, height: 20)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(entry.url.host ?? entry.url.absoluteString)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .nousOSGlass(in: Capsule(), style: .regular, interactive: true, rimOpacity: 0.78)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func builtInAppPill(
        title: String,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.88), in: Circle())
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.leading, 6)
            .padding(.trailing, 13)
            .frame(height: 36)
            .nousOSGlass(in: Capsule(), style: .regular, interactive: true, rimOpacity: 0.85)
        }
        .buttonStyle(.plain)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    private func submitSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.navigateWindow(windowID, input: trimmed)
        query = ""
    }
}

private struct StartPageQuickLinkButton: View {
    let link: BrowserQuickLink
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    QuickLinkIcon(link: link)
                }
                .frame(width: 52, height: 52)
                .nousOSGlass(
                    in: Circle(),
                    style: .regular,
                    interactive: true,
                    rimOpacity: isHovered ? 1.25 : 0.88
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.06 : 1.0)

                Text(link.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
        .help(link.url.absoluteString)
    }
}

// MARK: - Page Error Overlay

private struct NousOSPageErrorView: View {
    let message: String
    let url: URL?
    let onReload: () -> Void
    let onCopyLink: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .nousOSGlass(in: Circle(), style: .regular)

            Text(L10n.string("Unable to Open This Page"))
                .font(.system(size: 19, weight: .semibold))

            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 10) {
                Button(action: onReload) {
                    Label(L10n.string("Reload"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(prominent: true))

                if url != nil {
                    Button(action: onCopyLink) {
                        Label(L10n.string("Copy Link"), systemImage: "link")
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle())
                }
            }
            .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Native AppKit Inline Address Field (IME & Chromium Focus Safe)

private struct NousOSInlineAddressField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void
    let onCancel: () -> Void

    final class FocusField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
                self.selectText(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NousOSInlineAddressField
        private var didFinish = false

        init(_ parent: NousOSInlineAddressField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                didFinish = true
                parent.onSubmit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                didFinish = true
                parent.onCancel()
                return true
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard !didFinish else { return }
            didFinish = true
            parent.onCancel()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusField {
        let field = FocusField()
        field.stringValue = text
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 12.5)
        field.textColor = .labelColor
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingHead
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(placeholder)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: FocusField, context: Context) {
        context.coordinator.parent = self
        field.textColor = .labelColor
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() != true,
           field.stringValue != text {
            field.stringValue = text
        }
    }
}

// MARK: - Nous OS Native Library View

private struct NousOSNativeLibraryView: View {
    let store: NousOSDesktopStore
    let windowID: UUID
    let initialSection: LibrarySection

    @State private var selectedSection: LibrarySection
    @State private var searchQuery = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var library: LibraryStore { .shared }
    private let supportedSections: [LibrarySection] = [.all, .bookmarks, .history, .screenshots, .recordings, .downloads, .insights]

    init(store: NousOSDesktopStore, windowID: UUID, initialSection: LibrarySection) {
        self.store = store
        self.windowID = windowID
        self.initialSection = initialSection
        _selectedSection = State(initialValue: initialSection)
    }

    private var mergedHistory: [BrowserHistoryEntry] {
        let all = library.mergedHistory(local: store.history.entries)
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q) }
    }

    private var filteredBookmarks: [LibraryBookmark] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return library.bookmarks }
        return library.bookmarks.filter { $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q) }
    }

    private var filteredCaptures: [LibraryCapture] {
        let base: [LibraryCapture] = switch selectedSection {
        case .screenshots: library.captures.filter { $0.kind == .screenshot }
        case .recordings: library.captures.filter { $0.kind == .recording }
        default: library.captures
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.35)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sectionContent
                }
                .padding(24)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear { library.refresh() }
        .onChange(of: initialSection) { _, newValue in
            selectedSection = newValue
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(L10n.string("Library"))
                    .font(.custom("InstrumentSerif-Regular", size: 30))

                Spacer(minLength: 8)

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField(L10n.string("Search"), text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 170)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .nousOSGlass(in: Capsule(), style: .regular, interactive: true, rimOpacity: 0.8)
            }

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(supportedSections) { sec in
                        let selected = selectedSection == sec
                        Button {
                            withAnimation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion)) {
                                selectedSection = sec
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: sec.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(sec.title)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background {
                                if selected {
                                    Capsule().fill(Color.accentColor)
                                }
                            }
                            .nousOSGlass(
                                in: Capsule(),
                                style: selected ? .clear : .regular,
                                interactive: true,
                                rimOpacity: selected ? 1.2 : 0.75
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .all:
            if !filteredBookmarks.isEmpty {
                bookmarksList(Array(filteredBookmarks.prefix(8)), title: L10n.string("Bookmarks"))
            }
            if !filteredCaptures.isEmpty {
                capturesGrid(Array(filteredCaptures.prefix(8)), title: L10n.string("Recent Captures"))
            }
            historyList(Array(mergedHistory.prefix(12)), title: L10n.string("History"))
        case .bookmarks:
            bookmarksList(filteredBookmarks, title: L10n.string("Bookmarks"))
        case .history:
            historyList(Array(mergedHistory.prefix(60)), title: L10n.string("History"))
        case .screenshots, .recordings:
            capturesGrid(filteredCaptures, title: selectedSection.title)
        case .downloads:
            downloadsList
        case .insights:
            insightsOverview
        case .extensions, .updates:
            emptyCard(symbol: selectedSection.symbol, text: selectedSection.title)
        }
    }

    private func bookmarksList(_ items: [LibraryBookmark], title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if items.isEmpty {
                emptyCard(symbol: "star", text: L10n.string("No Bookmarks"))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(items) { bookmark in
                        HStack(spacing: 10) {
                            QuickLinkIcon(url: bookmark.url)
                                .frame(width: 22, height: 22)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bookmark.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(bookmark.url.host ?? bookmark.url.absoluteString)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            NousOSCircleButton("xmark", label: L10n.string("Remove"), size: 22, symbolSize: 9) {
                                library.removeBookmark(bookmark.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .nousOSGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                        .onTapGesture {
                            _ = store.openWindow(url: bookmark.url, title: bookmark.title, frame: nil, isPopup: false)
                        }
                    }
                }
            }
        }
    }

    private func historyList(_ items: [BrowserHistoryEntry], title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if items.isEmpty {
                emptyCard(symbol: "clock", text: L10n.string("No history yet"))
            } else {
                VStack(spacing: 6) {
                    ForEach(items) { entry in
                        Button {
                            _ = store.openWindow(url: entry.url, title: entry.title, frame: nil, isPopup: false)
                        } label: {
                            HStack(spacing: 10) {
                                QuickLinkIcon(url: entry.url)
                                    .frame(width: 20, height: 20)
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Text(entry.url.absoluteString)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(entry.lastVisited.formatted(.relative(presentation: .named)))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .nousOSGlass(in: Capsule(), style: .regular, interactive: true, rimOpacity: 0.7)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func capturesGrid(_ items: [LibraryCapture], title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if items.isEmpty {
                emptyCard(
                    symbol: selectedSection == .recordings ? "video" : "photo",
                    text: L10n.string(selectedSection == .recordings ? "No Recordings" : "No Screenshots")
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    ForEach(items) { capture in
                        Button {
                            store.navigateWindow(windowID, input: capture.page.url.absoluteString)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: capture.kind == .screenshot ? "camera.viewfinder" : "record.circle")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 34, height: 34)
                                    .nousOSGlass(in: Circle(), style: .clear)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(capture.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(capture.created.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .nousOSGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var downloadsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("Downloads"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if library.downloads.isEmpty {
                emptyCard(symbol: "arrow.down.circle", text: L10n.string("No downloads yet"))
            } else {
                VStack(spacing: 8) {
                    ForEach(library.downloads) { download in
                        HStack(spacing: 12) {
                            Image(systemName: "doc.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 30)
                                .nousOSGlass(in: Circle(), style: .clear)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(download.filename)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(download.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let path = download.path, FileManager.default.fileExists(atPath: path) {
                                Button(L10n.string("Show in Finder")) {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                }
                                .buttonStyle(NousOSCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .nousOSGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }

    private var insightsOverview: some View {
        let report = InsightsReport.make(log: BrowsingInsights.shared.log, scope: .week, anchor: Date())
        return VStack(alignment: .leading, spacing: 14) {
            Text(L10n.string("Insights"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            if !report.hasAnyData {
                emptyCard(symbol: "chart.bar.xaxis", text: L10n.string("Insights start now"))
            } else {
                HStack(spacing: 12) {
                    insightMetricCard(
                        title: L10n.string("Browsing Time"),
                        value: Self.formatDuration(report.total),
                        symbol: "clock.fill"
                    )
                    insightMetricCard(
                        title: L10n.string("Pages Visited"),
                        value: "\(report.counters.visits)",
                        symbol: "globe"
                    )
                    insightMetricCard(
                        title: L10n.string("Sessions"),
                        value: "\(report.counters.sessions)",
                        symbol: "sparkles"
                    )
                }

                if !report.sites.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.string("Top Sites"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(report.sites.prefix(6)) { site in
                            HStack {
                                Text(site.site)
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                Text(Self.formatDuration(site.seconds))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .nousOSGlass(in: Capsule(), style: .regular, rimOpacity: 0.7)
                        }
                    }
                }
            }
        }
    }

    private func insightMetricCard(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func emptyCard(symbol: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), style: .clear)
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(max(1, minutes))m"
    }
}

// MARK: - Nous OS Native Video Downloader View

private struct NousOSNativeVideoDownloaderView: View {
    let store: NousOSDesktopStore
    @State private var manager = VideoDownloadManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text(L10n.string("Video Downloader"))
                        .font(.custom("InstrumentSerif-Regular", size: 30))
                    Spacer()
                    Button {
                        manager.chooseOutputDirectory()
                    } label: {
                        Label(manager.outputDirectory.lastPathComponent, systemImage: "folder")
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle(height: 30, horizontalPadding: 12))
                }

                if (!manager.toolchain.isReady && !manager.isCheckingToolchain) || manager.isInstallingToolchain {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.string("Install Local Download Engine"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(manager.isInstallingToolchain ? manager.toolchainStatusText : L10n.string("Install the local yt-dlp engine to analyze and download web videos."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if manager.isInstallingToolchain {
                            ProgressView(value: manager.toolchainInstallProgress)
                                .frame(width: 110)
                        } else {
                            Button(L10n.string("Install Engine")) {
                                manager.installOrUpdateEngine()
                            }
                            .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 32, horizontalPadding: 14))
                        }
                    }
                    .padding(16)
                    .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                // URL Composer Capsule
                HStack(spacing: 10) {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                    TextField(L10n.string("Paste a video link from X, YouTube, Bilibili, TikTok…"), text: $manager.inputURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onSubmit { manager.analyzeInput() }
                    Button(L10n.string("Paste")) {
                        manager.pasteFromClipboard()
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                    Button(L10n.string("Analyze")) {
                        manager.analyzeInput()
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 30, horizontalPadding: 14))
                    .disabled(manager.inputURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .nousOSGlass(in: Capsule(), style: .regular, interactive: true)

                // Probe status
                switch manager.probeState {
                case .idle:
                    EmptyView()
                case .probing:
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L10n.string("Analyzing video link…"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                case .loaded(let info):
                    VStack(alignment: .leading, spacing: 12) {
                        Text(info.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2)
                        HStack(spacing: 10) {
                            Picker(L10n.string("Format"), selection: $manager.selectedFormat) {
                                ForEach(VideoOutputFormat.allCases) { format in
                                    Text(format.displayName).tag(format)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: 190)

                            Picker(L10n.string("Quality"), selection: $manager.selectedQuality) {
                                ForEach(VideoQualityOption.allCases) { quality in
                                    Text(quality.displayName).tag(quality)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: 170)

                            Spacer()

                            Button(L10n.string("Download")) {
                                manager.startProbedDownload()
                            }
                            .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 34, horizontalPadding: 18))
                        }
                    }
                    .padding(16)
                    .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                case .failed(let error, _):
                    Text(error.localizedDescription)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.red)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .nousOSGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), style: .tinted(.red.opacity(0.14)))
                }

                // Tasks list
                if manager.tasks.isEmpty {
                    Text(L10n.string("No video downloads yet"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), style: .clear)
                } else {
                    VStack(spacing: 10) {
                        ForEach(manager.tasks) { task in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(task.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    Text(task.statusText ?? task.phase.label)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    if task.phase.isActive, let fraction = task.progressFraction {
                                        ProgressView(value: fraction)
                                            .tint(.accentColor)
                                    }
                                }
                                Spacer(minLength: 8)
                                if task.phase == .completed, task.savedFileExists {
                                    Button(L10n.string("Open File")) {
                                        manager.openFile(task.id)
                                    }
                                    .buttonStyle(NousOSCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                                    NousOSCircleButton("folder", label: L10n.string("Show in Finder"), size: 28, symbolSize: 11) {
                                        manager.revealInFinder(task.id)
                                    }
                                } else if task.phase == .failed {
                                    Button(L10n.string("Retry")) {
                                        manager.retryTask(task.id)
                                    }
                                    .buttonStyle(NousOSCapsuleButtonStyle(height: 28, horizontalPadding: 12))
                                } else if task.phase.isActive {
                                    NousOSCircleButton("xmark", label: L10n.string("Cancel"), size: 28, symbolSize: 10) {
                                        manager.cancelTask(task.id)
                                    }
                                }
                                if let url = task.sourceURL {
                                    NousOSCircleButton("arrow.up.right", label: L10n.string("Open Page"), size: 28, symbolSize: 10) {
                                        _ = store.openWindow(url: url, title: task.title, frame: nil, isPopup: false)
                                    }
                                }
                            }
                            .padding(14)
                            .nousOSGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .onAppear { manager.refreshToolchain() }
    }
}
