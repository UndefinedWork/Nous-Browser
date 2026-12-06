import AppKit
import SwiftUI

// MARK: - Bottom Liquid Glass Dock

/// Floating bottom Liquid Glass large-capsule Dock with strictly symmetric concentric padding,
/// vertically centered pure-circle app badges, nestled bottom indicator dots, per-tile centered
/// hover tooltips, and live capsule size reporting for exact AppKit hit-testing.
///
/// NOTE: By design, there is NO Exit button in the Dock.
/// Exiting Nous OS is exclusively available inside Nous OS Settings (`NousOSSettingsView`).
struct NousOSDockView: View {
    let store: NousOSDesktopStore
    var previewHoveredTitle: String? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsQuickLinksPopover = false

    /// Equal padding on top, bottom, leading, and trailing edges of the Dock capsule
    /// so every pure-circle icon is vertically centered and concentric with the capsule ends.
    static let capsulePadding: CGFloat = 11

    private var iconSize: CGFloat {
        let clamped = NousOSDesktopSettings.clampDockIconSize(store.settings.dockIconSize)
        return CGFloat(min(56, clamped))
    }

    var body: some View {
        dockCapsule
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                store.dockCapsuleSize = newSize
            }
            .padding(.bottom, NousOSDesign.dockBottomInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(NousOSMotion.resolved(NousOSMotion.spring, reduceMotion: reduceMotion), value: store.windows.map(\.id))
    }

    private var dockCapsule: some View {
        HStack(spacing: NousOSDesign.dockItemSpacing) {
            // Left group: Launcher, New Web Window, Quick Access & Built-in Nous Apps
            leftAppGroup

            if !store.windows.isEmpty {
                dockDivider
                runningWindowsGroup
            }

            dockDivider

            // Right group: Exposé + System Settings
            rightSystemGroup
        }
        .padding(Self.capsulePadding)
        .nousOSGlass(
            in: Capsule(),
            style: .regular,
            interactive: false,
            showsRim: true,
            rimOpacity: 1.05,
            rimWidth: 0.85
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.48 : 0.20),
            radius: 26,
            y: 10
        )
    }

    // MARK: - Left Group

    private var leftAppGroup: some View {
        HStack(spacing: NousOSDesign.dockItemSpacing) {
            NousOSDockCircleTile(
                title: L10n.string("Spotlight"),
                size: iconSize,
                isActive: store.activeOverlay == .spotlight,
                isRunning: false,
                isMinimized: false,
                tint: .indigo,
                forceHoverPreview: previewHoveredTitle == L10n.string("Spotlight"),
                action: { store.toggleSpotlight() }
            ) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: iconSize * 0.40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [Color.indigo.opacity(0.92), Color.cyan.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
            }

            NousOSDockCircleTile(
                title: L10n.string("New Window"),
                size: iconSize,
                isActive: false,
                isRunning: false,
                isMinimized: false,
                tint: .teal,
                forceHoverPreview: previewHoveredTitle == L10n.string("New Window"),
                action: {
                    if store.activeOverlay != .none { store.dismissOverlay() }
                    _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
                }
            ) {
                Image(systemName: "plus")
                    .font(.system(size: iconSize * 0.42, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            if !store.preferences.quickLinks.isEmpty {
                NousOSDockCircleTile(
                    title: L10n.string("Quick Access"),
                    size: iconSize,
                    isActive: showsQuickLinksPopover,
                    isRunning: false,
                    isMinimized: false,
                    tint: .blue,
                    forceHoverPreview: previewHoveredTitle == L10n.string("Quick Access"),
                    action: { showsQuickLinksPopover.toggle() }
                ) {
                    Image(systemName: "safari.fill")
                        .font(.system(size: iconSize * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.16, green: 0.62, blue: 0.98), Color(red: 0.14, green: 0.38, blue: 0.94)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Circle()
                        )
                }
                .popover(isPresented: $showsQuickLinksPopover, arrowEdge: .top) {
                    NousOSDockQuickLinksPopover(links: store.preferences.quickLinks) { link in
                        showsQuickLinksPopover = false
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        _ = store.openWindow(url: link.url, title: link.title, frame: nil, isPopup: false)
                    }
                }
            }

            NousOSDockCircleTile(
                title: L10n.string("Library"),
                size: iconSize,
                isActive: isNativePageFocused(.library(.all)),
                isRunning: hasNativePageOpen { if case .library(let sec) = $0 { return sec != .insights }; return false },
                isMinimized: false,
                tint: .purple,
                forceHoverPreview: previewHoveredTitle == L10n.string("Library"),
                action: { openOrFocusNativePage(.library(.all)) }
            ) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: iconSize * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.58, green: 0.38, blue: 0.96), Color(red: 0.36, green: 0.24, blue: 0.86)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
            }

            NousOSDockCircleTile(
                title: L10n.string("Video Downloader"),
                size: iconSize,
                isActive: isNativePageFocused(.videoDownloader),
                isRunning: hasNativePageOpen { $0 == .videoDownloader },
                isMinimized: false,
                tint: .pink,
                forceHoverPreview: previewHoveredTitle == L10n.string("Video Downloader"),
                action: { openOrFocusNativePage(.videoDownloader) }
            ) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: iconSize * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.96, green: 0.34, blue: 0.56), Color(red: 0.84, green: 0.22, blue: 0.46)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
            }

            NousOSDockCircleTile(
                title: L10n.string("Insights"),
                size: iconSize,
                isActive: isNativePageFocused(.library(.insights)),
                isRunning: hasNativePageOpen { $0 == .library(.insights) },
                isMinimized: false,
                tint: .teal,
                forceHoverPreview: previewHoveredTitle == L10n.string("Insights"),
                action: { openOrFocusNativePage(.library(.insights)) }
            ) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: iconSize * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.14, green: 0.76, blue: 0.72), Color(red: 0.08, green: 0.54, blue: 0.68)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
            }

            NousOSDockCircleTile(
                title: L10n.string("Screenshot"),
                size: iconSize,
                isActive: false,
                isRunning: false,
                isMinimized: false,
                tint: .orange,
                forceHoverPreview: previewHoveredTitle == L10n.string("Screenshot"),
                action: {
                    if store.activeOverlay != .none { store.dismissOverlay() }
                    store.takeScreenshot()
                }
            ) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: iconSize * 0.40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.98, green: 0.58, blue: 0.16), Color(red: 0.92, green: 0.36, blue: 0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
            }
        }
    }

    // MARK: - Running & Minimized Windows Group

    @ViewBuilder
    private var runningWindowsGroup: some View {
        let content = HStack(spacing: NousOSDesign.dockItemSpacing) {
            ForEach(store.windows) { item in
                dockWindowTile(item)
            }
        }

        if store.windows.count > 12 {
            ScrollView(.horizontal) {
                content
                    .padding(.horizontal, 2)
            }
            .scrollIndicators(.never)
            .frame(maxWidth: 580)
        } else {
            content
        }
    }

    private func dockWindowTile(_ item: NousOSWindowItem) -> some View {
        let isFocused = store.focusedWindowID == item.id && !item.isMinimized && store.activeOverlay == .none
        let title = item.tab.displayTitle

        return NousOSDockCircleTile(
            title: title,
            size: iconSize,
            isActive: isFocused,
            isRunning: !item.isMinimized,
            isMinimized: item.isMinimized,
            tint: nil,
            forceHoverPreview: previewHoveredTitle == title,
            action: { handleWindowTileTap(item) }
        ) {
            NousOSWindowBadgeGlyph(tab: item.tab, size: iconSize)
        }
        .contextMenu {
            Group {
                if item.isMinimized {
                    Button(L10n.string("Restore Window"), systemImage: "arrow.up.left.and.arrow.down.right") {
                        store.restoreWindow(item.id)
                    }
                } else {
                    Button(L10n.string("Focus Window"), systemImage: "macwindow") {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        store.focusWindow(item.id)
                    }
                    Button(L10n.string("Minimize"), systemImage: "minus") {
                        store.minimizeWindow(item.id)
                    }
                }
                Button(L10n.string(item.isMaximized ? "Restore Window" : "Maximize Window"), systemImage: "arrow.up.left.and.arrow.down.right") {
                    if item.isMinimized { store.restoreWindow(item.id) }
                    store.toggleMaximizeWindow(item.id)
                }
                Divider()
                Button(L10n.string("Left Half"), systemImage: "rectangle.lefthalf.filled") {
                    if item.isMinimized { store.restoreWindow(item.id) }
                    store.snapWindow(item.id, to: .leftHalf)
                }
                Button(L10n.string("Right Half"), systemImage: "rectangle.righthalf.filled") {
                    if item.isMinimized { store.restoreWindow(item.id) }
                    store.snapWindow(item.id, to: .rightHalf)
                }
                Divider()
                Button(L10n.string("Close Window"), systemImage: "xmark", role: .destructive) {
                    store.closeWindow(item.id)
                }
            }
            .labelStyle(.titleAndIcon)
        }
    }

    // MARK: - Right System Group

    private var rightSystemGroup: some View {
        HStack(spacing: NousOSDesign.dockItemSpacing) {
            NousOSDockCircleTile(
                title: L10n.string("Exposé"),
                size: iconSize,
                isActive: store.activeOverlay == .expose,
                isRunning: false,
                isMinimized: false,
                tint: .cyan,
                forceHoverPreview: previewHoveredTitle == L10n.string("Exposé"),
                action: { store.toggleExpose() }
            ) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: iconSize * 0.38, weight: .semibold))
                    .foregroundStyle(store.activeOverlay == .expose ? Color.white : Color.primary)
            }

            NousOSDockCircleTile(
                title: L10n.string("System Settings"),
                size: iconSize,
                isActive: store.activeOverlay == .settings,
                isRunning: false,
                isMinimized: false,
                tint: nil,
                forceHoverPreview: previewHoveredTitle == L10n.string("System Settings"),
                action: { store.toggleSettings() }
            ) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: iconSize * 0.40, weight: .semibold))
                    .foregroundStyle(store.activeOverlay == .settings ? Color.white : Color.primary)
            }
        }
    }

    // MARK: - Divider & Helpers

    private var dockDivider: some View {
        Capsule()
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.20 : 0.14))
            .frame(width: 1, height: iconSize * 0.56)
            .padding(.horizontal, 2)
    }

    private func handleWindowTileTap(_ item: NousOSWindowItem) {
        if item.isMinimized {
            if store.activeOverlay != .none { store.dismissOverlay() }
            store.restoreWindow(item.id)
        } else if store.focusedWindowID == item.id && store.activeOverlay == .none {
            store.minimizeWindow(item.id)
        } else {
            if store.activeOverlay != .none { store.dismissOverlay() }
            store.focusWindow(item.id)
        }
    }

    private func openOrFocusNativePage(_ page: NativePage) {
        if store.activeOverlay != .none { store.dismissOverlay() }
        _ = store.openNativePage(page)
    }

    private func isNativePageFocused(_ page: NativePage) -> Bool {
        store.activeOverlay == .none && store.focusedWindow?.tab.nativePage == page
    }

    private func hasNativePageOpen(_ predicate: (NativePage) -> Bool) -> Bool {
        store.windows.contains { item in
            guard let page = item.tab.nativePage else { return false }
            return predicate(page)
        }
    }
}

// MARK: - Pure-Circle Dock App Tile

private struct NousOSDockCircleTile<Content: View>: View {
    let title: String
    let size: CGFloat
    let isActive: Bool
    let isRunning: Bool
    let isMinimized: Bool
    let tint: Color?
    var forceHoverPreview: Bool = false
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var effectiveHovered: Bool {
        isHovered || forceHoverPreview
    }

    private var glassStyle: NousOSGlassStyle {
        if isActive {
            return .tinted((tint ?? .accentColor).opacity(0.28))
        }
        if let tint, effectiveHovered {
            return .tinted(tint.opacity(0.18))
        }
        return .regular
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                content()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .opacity(isMinimized ? 0.68 : 1.0)
            }
            .frame(width: size, height: size)
            .nousOSGlass(
                in: Circle(),
                style: glassStyle,
                interactive: true,
                showsRim: true,
                rimOpacity: isActive ? 1.35 : (effectiveHovered ? 1.18 : 0.85),
                rimWidth: isActive ? 1.1 : 0.75
            )
            .overlay(alignment: .bottomTrailing) {
                if isMinimized {
                    Image(systemName: "minus")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.black.opacity(0.8))
                        .frame(width: 14, height: 14)
                        .background(Color(red: 0.996, green: 0.737, blue: 0.180), in: Circle())
                        .overlay {
                            Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.7)
                        }
                        .offset(x: 1, y: 1)
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? (effectiveHovered ? 0.38 : 0.22) : (effectiveHovered ? 0.18 : 0.10)),
                radius: effectiveHovered ? 12 : 6,
                y: effectiveHovered ? 5 : 2
            )
            .scaleEffect(effectiveHovered && !reduceMotion ? 1.10 : 1.0)
            .offset(y: effectiveHovered && !reduceMotion ? -2.5 : 0)
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Running / Focused / Minimized indicator dot nestled symmetrically inside the 11pt bottom capsule padding
        .overlay(alignment: .bottom) {
            indicatorDot
                .offset(y: 7.5)
                .allowsHitTesting(false)
        }
        // Per-tile hover tooltip pixel-centered directly above THIS exact button
        .overlay(alignment: .top) {
            if effectiveHovered {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .nousOSGlass(in: Capsule(), style: .regular, showsRim: true, rimOpacity: 1.08)
                    .environment(\.nousOSInsideGlassContainer, false)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 10, y: 4)
                    .offset(y: -44)
                    .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(20)
            }
        }
        .zIndex(effectiveHovered ? 10 : 0)
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.dockBounce, reduceMotion: reduceMotion), value: effectiveHovered)
        .animation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion), value: isActive)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    @ViewBuilder
    private var indicatorDot: some View {
        if isActive {
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 12, height: 3.5)
        } else if isRunning {
            Circle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.65 : 0.52))
                .frame(width: 4, height: 4)
        } else if isMinimized {
            Circle()
                .strokeBorder(Color.primary.opacity(0.38), lineWidth: 1)
                .frame(width: 4.5, height: 4.5)
        }
    }
}

// MARK: - Window Badge Glyph (Favicon / Native Symbol / Gradient Monogram)

struct NousOSWindowBadgeGlyph: View {
    let tab: BrowserTab
    let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let nativePage = tab.nativePage {
            Image(systemName: nativePage.symbol)
                .font(.system(size: size * 0.40, weight: .semibold))
                .foregroundStyle(Color.primary)
        } else if let favicon = tab.favicon {
            Image(nsImage: favicon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size * 0.54, height: size * 0.54)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        } else if let url = tab.url {
            let letter = Self.monogramLetter(title: tab.displayTitle, url: url)
            let pair = Self.gradientPair(for: url.host ?? tab.displayTitle)
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [pair.0.opacity(colorScheme == .dark ? 0.78 : 0.88), pair.1.opacity(colorScheme == .dark ? 0.62 : 0.76)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .padding(4)
                Text(letter)
                    .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.92))
        }
    }

    private static func monogramLetter(title: String, url: URL) -> String {
        let host = (url.host ?? "").replacingOccurrences(of: "www.", with: "")
        let source = !host.isEmpty ? host : title
        if let scalar = source.first(where: { $0.isLetter || $0.isNumber }) {
            return String(scalar).uppercased()
        }
        return "W"
    }

    private static func gradientPair(for key: String) -> (Color, Color) {
        let palettes: [(Color, Color)] = [
            (.blue, .cyan),
            (.indigo, .purple),
            (.teal, .mint),
            (.orange, .pink),
            (.pink, .purple),
            (.green, .teal)
        ]
        var hash: UInt64 = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return palettes[Int(hash % UInt64(palettes.count))]
    }
}

// MARK: - Dock Quick Links Popover

private struct NousOSDockQuickLinksPopover: View {
    let links: [BrowserQuickLink]
    let onSelect: (BrowserQuickLink) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("Quick Access"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 74, maximum: 92), spacing: 10)],
                spacing: 10
            ) {
                ForEach(links) { link in
                    Button {
                        onSelect(link)
                    } label: {
                        VStack(spacing: 6) {
                            QuickLinkIcon(link: link)
                                .frame(width: 40, height: 40)
                                .nousOSGlass(in: Circle(), style: .regular, interactive: true)
                            Text(link.title)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .help(link.url.absoluteString)
                }
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}
