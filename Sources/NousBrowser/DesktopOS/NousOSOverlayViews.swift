import SwiftUI

// MARK: - 1. Wallpaper Host View

/// Full-bleed root SwiftUI wrapper for `NousOSDesktopRootView.wallpaperHost`.
struct NousOSWallpaperHostView: View {
    let store: NousOSDesktopStore

    var body: some View {
        NousOSWallpaperView(config: store.wallpaper, library: store.wallpaperLibrary)
            .ignoresSafeArea()
    }
}

// MARK: - 2. Edge-Snap Zone Preview Overlay

/// Translucent Liquid Glass rounded snap zone preview rectangle rendered while dragging
/// a floating window into a screen edge or corner snap target.
struct NousOSSnapPreviewView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            if let zone = store.activeSnapZone {
                let rawRect = NousOSLayoutEngine.frame(for: zone, in: store.workArea)
                let rect = rawRect.insetBy(dx: 6, dy: 6)
                let shape = RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous)

                if rect.width > 12, rect.height > 12 {
                    ZStack {
                        shape
                            .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.12))

                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.accentColor.opacity(0.85),
                                        Color.cyan.opacity(0.65)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                    }
                    .nousOSGlass(
                        in: shape,
                        style: .tinted(Color.accentColor.opacity(0.16)),
                        interactive: false,
                        showsRim: true,
                        rimOpacity: 1.25,
                        rimWidth: 1.0
                    )
                    .shadow(
                        color: Color.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.18),
                        radius: 26,
                        y: 8
                    )
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion), value: store.activeSnapZone)
    }
}

// MARK: - 3. Modal Overlay Host (Spotlight / Exposé / Settings / Window Switcher)

/// Full-bounds modal overlay wrapper mounted above Chromium floating windows in `NousOSDesktopRootView`.
struct NousOSModalOverlayView: View {
    let store: NousOSDesktopStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch store.activeOverlay {
            case .none:
                Color.clear
            case .spotlight:
                NousOSSpotlightView(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            case .expose:
                NousOSExposeView(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            case .settings:
                NousOSSettingsView(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            case .windowSwitcher:
                NousOSWindowSwitcherView(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NousOSMotion.resolved(NousOSMotion.spring, reduceMotion: reduceMotion), value: store.activeOverlay)
    }
}

// MARK: - 4. Liquid Glass ⌘Tab Window Switcher HUD

/// Centered macOS-style Liquid Glass `⌘Tab` window switcher HUD inside Nous OS.
struct NousOSWindowSwitcherView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var switcherItems: [NousOSWindowItem] {
        store.switcherWindowIDs.compactMap { store.window($0) }
    }

    private var selectedItem: NousOSWindowItem? {
        let items = switcherItems
        guard !items.isEmpty else { return nil }
        let idx = min(max(0, store.switcherSelectedIndex), items.count - 1)
        return items[idx]
    }

    private var hudShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
    }

    var body: some View {
        GeometryReader { geometry in
            let maxHUDWidth = min(920, max(360, geometry.size.width - 72))

            ZStack {
                // Subtle translucent backdrop — tap outside to cancel switcher
                Color.black.opacity(colorScheme == .dark ? 0.28 : 0.14)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.cancelWindowSwitcher()
                    }

                VStack(spacing: 16) {
                    if switcherItems.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "macwindow.on.rectangle")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(L10n.string("No Open Windows"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 16)
                    } else {
                        switcherRow(maxWidth: maxHUDWidth - 40)

                        if let selected = selectedItem {
                            selectedCaption(for: selected)
                        }

                        shortcutHintStrip
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: maxHUDWidth)
                .environment(\.nousOSInsideGlassContainer, true)
                .background {
                    if reduceTransparency {
                        hudShape.fill(NousOSDesign.fallbackGlassFill(colorScheme: colorScheme))
                    } else {
                        ZStack {
                            hudShape.fill(.regularMaterial)
                            hudShape.fill(
                                colorScheme == .dark
                                    ? Color(white: 0.10).opacity(0.72)
                                    : Color.white.opacity(0.80)
                            )
                        }
                    }
                }
                .clipShape(hudShape)
                .overlay {
                    hudShape
                        .strokeBorder(
                            NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: 1.2),
                            lineWidth: 0.95
                        )
                        .allowsHitTesting(false)
                }
                .overlay {
                    hudShape
                        .stroke(
                            Color.black.opacity(colorScheme == .dark ? 0.44 : 0.12),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.56 : 0.24),
                    radius: 44,
                    y: 18
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .onExitCommand {
            store.cancelWindowSwitcher()
        }
    }

    @ViewBuilder
    private func switcherRow(maxWidth: CGFloat) -> some View {
        let items = switcherItems
        let rowContent = HStack(spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let isSelected = index == store.switcherSelectedIndex
                NousOSWindowSwitcherTile(
                    item: item,
                    isSelected: isSelected,
                    onTap: {
                        store.selectWindowSwitcher(index: index)
                        store.commitWindowSwitcher()
                    }
                )
                .id(item.id)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)

        if items.count > 7 {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    rowContent
                }
                .scrollIndicators(.never)
                .frame(maxWidth: maxWidth)
                .onChange(of: store.switcherSelectedIndex) { _, newIndex in
                    guard items.indices.contains(newIndex) else { return }
                    withAnimation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion)) {
                        proxy.scrollTo(items[newIndex].id, anchor: .center)
                    }
                }
            }
        } else {
            rowContent
        }
    }

    private func selectedCaption(for item: NousOSWindowItem) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(item.tab.displayTitle)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if item.isMinimized {
                    Text(L10n.string("Minimized"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), in: Capsule())
                }
            }

            Text(item.tab.url?.host ?? item.tab.url?.absoluteString ?? L10n.string("Start Page"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: 460)
    }

    private var shortcutHintStrip: some View {
        HStack(spacing: 14) {
            hintChip("⌘Tab", L10n.string("Next"))
            hintChip("⇧⌘Tab", L10n.string("Previous"))
            hintChip("Esc", L10n.string("Cancel"))
        }
        .padding(.top, 2)
    }

    private func hintChip(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: keys)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary.opacity(0.82))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), in: Capsule())
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

private struct NousOSWindowSwitcherTile: View {
    let item: NousOSWindowItem
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private let tileSize: CGFloat = 68

    var body: some View {
        Button(action: onTap) {
            ZStack {
                Circle()
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
                            : Color.primary.opacity(colorScheme == .dark ? (isHovered ? 0.14 : 0.08) : (isHovered ? 0.08 : 0.04))
                    )

                NousOSWindowBadgeGlyph(tab: item.tab, size: tileSize)
                    .frame(width: tileSize, height: tileSize)
                    .clipShape(Circle())
                    .opacity(item.isMinimized ? 0.72 : 1.0)
            }
            .frame(width: tileSize, height: tileSize)
            .overlay {
                Circle()
                    .strokeBorder(
                        isSelected
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(
                                NousOSDesign.glassRimGradient(
                                    colorScheme: colorScheme,
                                    emphasis: isHovered ? 1.2 : 0.75
                                )
                            ),
                        lineWidth: isSelected ? 2.5 : 0.85
                    )
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomTrailing) {
                if item.isMinimized {
                    Image(systemName: "minus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.black.opacity(0.82))
                        .frame(width: 18, height: 18)
                        .background(Color(red: 0.996, green: 0.737, blue: 0.180), in: Circle())
                        .overlay {
                            Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                        }
                        .offset(x: 1, y: 1)
                }
            }
            .shadow(
                color: isSelected
                    ? Color.accentColor.opacity(colorScheme == .dark ? 0.42 : 0.28)
                    : Color.black.opacity(colorScheme == .dark ? 0.26 : 0.10),
                radius: isSelected ? 16 : 6,
                y: isSelected ? 4 : 2
            )
            .scaleEffect(reduceMotion ? 1.0 : (isSelected ? 1.08 : (isHovered ? 1.03 : 1.0)))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isSelected)
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityLabel(item.tab.displayTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 5. Floating Toast Banner

/// Non-interactive floating Liquid Glass capsule toast rendered above all desktop layers.
struct NousOSToastView: View {
    let store: NousOSDesktopStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let message = store.toast {
                NousOSCapsulePill(
                    style: .regular,
                    horizontalPadding: 16,
                    verticalPadding: 10,
                    shadowRadius: 18
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(message)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, max(60, store.workArea.minY + 8))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .animation(NousOSMotion.resolved(NousOSMotion.spring, reduceMotion: reduceMotion), value: store.toast)
    }
}
