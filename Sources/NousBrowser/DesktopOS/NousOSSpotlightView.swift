import AppKit
import SwiftUI

// MARK: - Spotlight Command Launcher

/// Floating centered large-radius Liquid Glass command launcher (`⌘K`) for jumping
/// to open windows, opening URLs or web searches as new floating windows, accessing
/// quick links / bookmarks / history, and running Nous OS desktop actions.
struct NousOSSpotlightView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var query = ""
    @State private var highlightedIndex = 0
    @State private var focusToken = UUID()

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var results: [SpotlightEntry] {
        buildResults()
    }

    var body: some View {
        GeometryReader { geometry in
            let panelShape = RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous)

            ZStack(alignment: .top) {
                // Backdrop scrim — click outside to dismiss
                Color.black.opacity(colorScheme == .dark ? 0.42 : 0.20)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.dismissOverlay()
                    }

                // Centered Large-Radius Liquid Glass Launcher Card
                VStack(spacing: 0) {
                    searchHeader
                    Divider().opacity(0.32).padding(.horizontal, 18)

                    if trimmedQuery.isEmpty {
                        emptyQueryContent(maxHeight: min(440, geometry.size.height * 0.56))
                    } else {
                        searchResultsList(maxHeight: min(440, geometry.size.height * 0.56))
                    }

                    Divider().opacity(0.28).padding(.horizontal, 18)
                    footerHintBar
                }
                .environment(\.nousOSInsideGlassContainer, true)
                .frame(width: min(640, max(380, geometry.size.width - 48)))
                .background {
                    if reduceTransparency {
                        panelShape.fill(NousOSDesign.fallbackGlassFill(colorScheme: colorScheme))
                    } else {
                        ZStack {
                            panelShape.fill(.regularMaterial)
                            panelShape.fill(
                                colorScheme == .dark
                                    ? Color(white: 0.10).opacity(0.70)
                                    : Color.white.opacity(0.78)
                            )
                        }
                    }
                }
                .clipShape(panelShape)
                .overlay {
                    panelShape
                        .strokeBorder(
                            NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: 1.15),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                }
                .overlay {
                    panelShape
                        .stroke(
                            Color.black.opacity(colorScheme == .dark ? 0.42 : 0.12),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.54 : 0.22),
                    radius: 44,
                    y: 18
                )
                .padding(.top, max(store.workArea.minY + 18, min(116, geometry.size.height * 0.13)))
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .onExitCommand {
            store.dismissOverlay()
        }
        .onChange(of: query) { _, _ in
            highlightedIndex = 0
        }
        .onChange(of: results.map(\.id)) { _, newIDs in
            if newIDs.isEmpty {
                highlightedIndex = 0
            } else {
                highlightedIndex = min(highlightedIndex, newIDs.count - 1)
            }
        }
    }

    // MARK: - Search Capsule Header

    private var searchHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.secondary)

            NousOSSpotlightField(
                text: $query,
                placeholder: L10n.string("Search windows, websites, or Nous OS actions…"),
                onSubmit: executeHighlighted,
                onCancel: { store.dismissOverlay() },
                onMove: moveHighlight
            )
            .id(focusToken)
            .frame(height: 26)

            if !query.isEmpty {
                NousOSCircleButton(
                    "xmark",
                    label: L10n.string("Clear"),
                    size: 24,
                    symbolSize: 9.5,
                    symbolWeight: .bold
                ) {
                    query = ""
                    focusToken = UUID()
                }
            }

            Text(verbatim: "ESC")
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), in: Capsule())
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .nousOSGlass(in: Capsule(), style: .clear, interactive: true, showsRim: true, rimOpacity: 0.9)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    // MARK: - Empty Query Content

    private func emptyQueryContent(maxHeight: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Quick Action Capsules (balanced 2x4 grid — never clips on right edge)
                VStack(alignment: .leading, spacing: 9) {
                    sectionTitle(L10n.string("Quick Actions"))
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        quickActionChip(L10n.string("New Window"), symbol: "plus", tint: .teal) {
                            store.dismissOverlay()
                            _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
                        }
                        quickActionChip(L10n.string("Exposé"), symbol: "rectangle.3.group", tint: .cyan) {
                            store.toggleExpose()
                        }
                        quickActionChip(L10n.string("Tile All"), symbol: "square.grid.2x2", tint: .blue) {
                            store.tileAllWindows()
                            store.dismissOverlay()
                        }
                        quickActionChip(L10n.string("Cascade"), symbol: "square.stack.3d.up", tint: .indigo) {
                            store.cascadeWindows()
                            store.dismissOverlay()
                        }
                        quickActionChip(L10n.string("Screenshot"), symbol: "camera.viewfinder", tint: .orange) {
                            store.dismissOverlay()
                            store.takeScreenshot()
                        }
                        let isRecording = CaptureCoordinator.shared.isRecording
                        quickActionChip(
                            L10n.string(isRecording ? "Stop Recording" : "Record Screen"),
                            symbol: isRecording ? "stop.circle.fill" : "record.circle",
                            tint: .red
                        ) {
                            store.dismissOverlay()
                            store.toggleRecording()
                        }
                        quickActionChip(L10n.string("Wallpaper"), symbol: "photo.on.rectangle.angled", tint: .pink) {
                            NousOSSettingsNavigation.shared.selectedTab = .wallpaper
                            store.toggleSettings()
                        }
                        quickActionChip(L10n.string("Settings"), symbol: "gearshape", tint: nil) {
                            store.toggleSettings()
                        }
                    }
                }

                // Open Windows Jump List
                if !store.windows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle(L10n.string("Open Windows"))
                        ForEach(store.windows.prefix(6)) { item in
                            Button {
                                activateWindow(item)
                            } label: {
                                HStack(spacing: 11) {
                                    NousOSWindowBadgeGlyph(tab: item.tab, size: 30)
                                        .frame(width: 30, height: 30)
                                        .nousOSGlass(in: Circle(), style: .clear)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.tab.displayTitle)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1)
                                        Text(item.tab.url?.host ?? item.tab.url?.absoluteString ?? L10n.string("New Window"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 8)

                                    if item.isMinimized {
                                        Text(L10n.string("Minimized"))
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.primary.opacity(0.08), in: Capsule())
                                    } else if store.focusedWindowID == item.id {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 7, height: 7)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(SpotlightRowButtonStyle(isSelected: false))
                        }
                    }
                }

                // Quick Access Favorites
                if !store.preferences.quickLinks.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        sectionTitle(L10n.string("Quick Access"))
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                            spacing: 10
                        ) {
                            ForEach(store.preferences.quickLinks) { link in
                                Button {
                                    store.dismissOverlay()
                                    _ = store.openWindow(url: link.url, title: link.title, frame: nil, isPopup: false)
                                } label: {
                                    VStack(spacing: 7) {
                                        QuickLinkIcon(link: link)
                                            .frame(width: 40, height: 40)
                                            .nousOSGlass(in: Circle(), style: .clear, interactive: true)
                                        Text(link.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(SpotlightRowButtonStyle(isSelected: false))
                                .help(link.url.absoluteString)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: maxHeight)
    }

    // MARK: - Search Results List

    private func searchResultsList(maxHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                        let selected = index == highlightedIndex
                        Button {
                            execute(entry)
                        } label: {
                            HStack(spacing: 12) {
                                entryLeadingIcon(entry)
                                    .frame(width: 32, height: 32)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    Text(entry.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                if let badge = entry.badge {
                                    Text(badge)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }

                                if selected {
                                    Image(systemName: "return")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(SpotlightRowButtonStyle(isSelected: selected))
                        .id(index)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: maxHeight)
            .onChange(of: highlightedIndex) { _, value in
                withAnimation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion)) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func entryLeadingIcon(_ entry: SpotlightEntry) -> some View {
        switch entry.kind {
        case .window(let item):
            NousOSWindowBadgeGlyph(tab: item.tab, size: 32)
                .frame(width: 32, height: 32)
                .nousOSGlass(in: Circle(), style: .clear)
        case .openURL(let url):
            QuickLinkIcon(url: url)
                .frame(width: 32, height: 32)
                .nousOSGlass(in: Circle(), style: .clear)
        case .webSearch:
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color.accentColor, in: Circle())
        case .action(_, let symbol, let tint):
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint ?? .primary)
                .frame(width: 32, height: 32)
                .nousOSGlass(in: Circle(), style: tint.map { .tinted($0.opacity(0.18)) } ?? .clear)
        }
    }

    // MARK: - Footer Bar

    private var footerHintBar: some View {
        HStack(spacing: 14) {
            hintItem(keys: "↑↓", label: L10n.string("Navigate"))
            hintItem(keys: "↩", label: L10n.string("Open"))
            hintItem(keys: "Esc", label: L10n.string("Close"))
            Spacer()
            Text(L10n.string("Nous OS"))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func hintItem(keys: String, label: String) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: keys)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06), in: Capsule())
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func quickActionChip(_ title: String, symbol: String, tint: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint ?? .primary)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .nousOSGlass(
                in: Capsule(),
                style: tint.map { .tinted($0.opacity(0.16)) } ?? .regular,
                interactive: true,
                rimOpacity: 0.85
            )
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    // MARK: - Search Engine & Action Logic

    private func buildResults() -> [SpotlightEntry] {
        let raw = trimmedQuery
        guard !raw.isEmpty else { return [] }

        var entries: [SpotlightEntry] = []
        let lowered = raw.lowercased()
        let tokens = lowered.split(whereSeparator: \.isWhitespace).map(String.init)

        // 1. Primary Web URL / Search in New Floating Window
        if let navURL = BrowserAddressPrimarySuggestion.navigationURL(for: raw) {
            entries.append(
                SpotlightEntry(
                    id: "primary-url",
                    title: navURL.absoluteString,
                    subtitle: L10n.string("Open in New Window"),
                    badge: L10n.string("Website"),
                    kind: .openURL(navURL)
                )
            )
        } else {
            entries.append(
                SpotlightEntry(
                    id: "primary-search",
                    title: raw,
                    subtitle: L10n.format("Search with %@", store.preferences.searchEngine.title),
                    badge: L10n.string("New Window"),
                    kind: .webSearch(raw)
                )
            )
        }

        // 2. Matching Open Windows
        for item in store.windows {
            let haystack = (item.tab.displayTitle + " " + (item.tab.url?.absoluteString ?? "")).lowercased()
            guard tokens.allSatisfy({ haystack.contains($0) }) else { continue }
            entries.append(
                SpotlightEntry(
                    id: "window-\(item.id.uuidString)",
                    title: item.tab.displayTitle,
                    subtitle: item.tab.url?.host ?? L10n.string("Open Window"),
                    badge: item.isMinimized ? L10n.string("Minimized") : L10n.string("Switch"),
                    kind: .window(item)
                )
            )
        }

        // 3. Matching OS Actions & Built-in Nous Apps
        let isRecording = CaptureCoordinator.shared.isRecording
        let screenshotSubtitle = CaptureShortcuts.shared.shortcut(.screenshot).map {
            L10n.format("Press %@ to take a screenshot.", $0.display)
        } ?? L10n.string("Capture")
        let recordingSubtitle = CaptureShortcuts.shared.shortcut(.recording).map {
            L10n.format("Press %@ to record your screen.", $0.display)
        } ?? L10n.string("Capture")

        let actions: [(id: String, title: String, subtitle: String, keywords: String, symbol: String, tint: Color?, action: SpotlightAction)] = [
            ("act-new", L10n.string("New Window"), L10n.string("Open a new floating web window"), "new window blank tab", "plus", .teal, .newWindow),
            ("act-expose", L10n.string("Exposé"), L10n.string("View all open desktop windows"), "expose mission control overview all windows", "rectangle.3.group", .cyan, .expose),
            ("act-tile", L10n.string("Tile All Windows"), L10n.string("Arrange visible windows in a grid"), "tile grid arrange layout", "square.grid.2x2", .blue, .tileAll),
            ("act-cascade", L10n.string("Cascade Windows"), L10n.string("Stack visible windows cleanly"), "cascade stack arrange", "square.stack.3d.up", .indigo, .cascade),
            ("act-design-studio", L10n.string("Design Studio"), L10n.string("Built-in vector and UI design studio (.fig, .pen, .sketch)"), "design studio figma sketch pen canvas vector ui", "square.on.circle", .blue, .openPencil),
            ("act-screenshot", L10n.string("Take Screenshot"), screenshotSubtitle, "screenshot capture screen snap photo", "camera.viewfinder", .orange, .takeScreenshot),
            ("act-record", L10n.string(isRecording ? "Stop Recording" : "Record Screen"), recordingSubtitle, "record screen video capture recording stop", isRecording ? "stop.circle.fill" : "record.circle", .red, .toggleRecording),
            ("act-wallpaper", L10n.string("Change Wallpaper…"), L10n.string("Choose dynamic, image, or video wallpapers"), "wallpaper background theme video image", "photo.on.rectangle.angled", .pink, .wallpaper),
            ("act-settings", L10n.string("System Settings"), L10n.string("Configure Nous OS wallpaper, desktop, and system"), "settings preferences desktop system", "gearshape", nil, .settings),
            ("act-library", L10n.string("Library"), L10n.string("Bookmarks, history, captures, and downloads"), "library bookmarks history captures downloads", "books.vertical.fill", .purple, .nativePage(.library(.all))),
            ("act-video", L10n.string("Video Downloader"), L10n.string("Analyze and download web videos"), "video downloader download yt", "arrow.down.circle.fill", .pink, .nativePage(.videoDownloader)),
            ("act-insights", L10n.string("Insights"), L10n.string("Browsing time and focus overview"), "insights stats time focus", "chart.bar.xaxis", .teal, .nativePage(.library(.insights)))
        ]

        for act in actions {
            let haystack = (act.title + " " + act.subtitle + " " + act.keywords).lowercased()
            guard tokens.allSatisfy({ haystack.contains($0) }) else { continue }
            entries.append(
                SpotlightEntry(
                    id: act.id,
                    title: act.title,
                    subtitle: act.subtitle,
                    badge: L10n.string("Action"),
                    kind: .action(act.action, symbol: act.symbol, tint: act.tint)
                )
            )
        }

        // 4. Matching Quick Links, Bookmarks, History (deduplicated)
        var seenURLs = Set<String>()
        for link in store.preferences.quickLinks {
            let haystack = (link.title + " " + link.url.absoluteString).lowercased()
            guard tokens.allSatisfy({ haystack.contains($0) }),
                  seenURLs.insert(link.url.absoluteString).inserted else { continue }
            entries.append(
                SpotlightEntry(
                    id: "quick-\(link.id.uuidString)",
                    title: link.title,
                    subtitle: link.url.absoluteString,
                    badge: L10n.string("Quick Access"),
                    kind: .openURL(link.url)
                )
            )
        }

        for bookmark in LibraryStore.shared.bookmarks(matching: raw, limit: 4) {
            guard seenURLs.insert(bookmark.url.absoluteString).inserted else { continue }
            entries.append(
                SpotlightEntry(
                    id: "bookmark-\(bookmark.id)",
                    title: bookmark.title,
                    subtitle: bookmark.url.absoluteString,
                    badge: L10n.string("Bookmarks"),
                    kind: .openURL(bookmark.url)
                )
            )
        }

        for historyEntry in store.history.matches(query: raw, limit: 5) {
            guard seenURLs.insert(historyEntry.url.absoluteString).inserted else { continue }
            entries.append(
                SpotlightEntry(
                    id: "history-\(historyEntry.id)",
                    title: historyEntry.title,
                    subtitle: historyEntry.url.absoluteString,
                    badge: L10n.string("History"),
                    kind: .openURL(historyEntry.url)
                )
            )
        }

        return entries
    }

    private func moveHighlight(_ delta: Int) {
        let count = results.count
        guard count > 0 else { return }
        highlightedIndex = min(max(0, highlightedIndex + delta), count - 1)
    }

    private func executeHighlighted() {
        let current = results
        if current.indices.contains(highlightedIndex) {
            execute(current[highlightedIndex])
        } else if !trimmedQuery.isEmpty {
            store.dismissOverlay()
            let win = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
            store.navigateWindow(win.id, input: trimmedQuery)
        }
    }

    private func execute(_ entry: SpotlightEntry) {
        switch entry.kind {
        case .window(let item):
            activateWindow(item)
        case .openURL(let url):
            store.dismissOverlay()
            _ = store.openWindow(url: url, title: nil, frame: nil, isPopup: false)
        case .webSearch(let searchText):
            store.dismissOverlay()
            let win = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
            store.navigateWindow(win.id, input: searchText)
        case .action(let action, _, _):
            switch action {
            case .newWindow:
                store.dismissOverlay()
                _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
            case .expose:
                store.toggleExpose()
            case .tileAll:
                store.tileAllWindows()
                store.dismissOverlay()
            case .cascade:
                store.cascadeWindows()
                store.dismissOverlay()
            case .openPencil:
                store.dismissOverlay()
                OpenPencilManager.shared.open(in: nil)
            case .takeScreenshot:
                store.dismissOverlay()
                store.takeScreenshot()
            case .toggleRecording:
                store.dismissOverlay()
                store.toggleRecording()
            case .wallpaper:
                NousOSSettingsNavigation.shared.selectedTab = .wallpaper
                store.toggleSettings()
            case .settings:
                store.toggleSettings()
            case .nativePage(let page):
                store.dismissOverlay()
                _ = store.openNativePage(page)
            }
        }
    }

    private func activateWindow(_ item: NousOSWindowItem) {
        store.dismissOverlay()
        if item.isMinimized {
            store.restoreWindow(item.id)
        } else {
            store.focusWindow(item.id)
        }
    }
}

// MARK: - Supporting Types

private enum SpotlightAction {
    case newWindow
    case expose
    case tileAll
    case cascade
    case openPencil
    case takeScreenshot
    case toggleRecording
    case wallpaper
    case settings
    case nativePage(NativePage)
}

@MainActor
private struct SpotlightEntry: Identifiable {
    enum Kind {
        case window(NousOSWindowItem)
        case openURL(URL)
        case webSearch(String)
        case action(SpotlightAction, symbol: String, tint: Color?)
    }

    let id: String
    let title: String
    let subtitle: String
    let badge: String?
    let kind: Kind
}

private struct SpotlightRowButtonStyle: ButtonStyle {
    let isSelected: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let fillOpacity: Double = {
            if isSelected { return colorScheme == .dark ? 0.16 : 0.62 }
            if isHovered { return colorScheme == .dark ? 0.09 : 0.36 }
            return 0
        }()

        configuration.label
            .background(
                Color.white.opacity(fillOpacity),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.85)
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .onHover { isHovered = $0 }
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

// MARK: - AppKit Focusable Spotlight Text Field

private struct NousOSSpotlightField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void
    let onCancel: () -> Void
    let onMove: (Int) -> Void

    final class Field: NSTextField {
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
        var parent: NousOSSpotlightField
        init(_ parent: NousOSSpotlightField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMove(1)
                return true
            case #selector(NSResponder.moveUp(_:)):
                parent.onMove(-1)
                return true
            default:
                return false
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.stringValue = text
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 16, weight: .regular)
        field.textColor = .labelColor
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(placeholder)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.textColor = .labelColor
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() != true,
           field.stringValue != text {
            field.stringValue = text
        }
    }
}
