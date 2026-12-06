import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings Navigation State

nonisolated enum NousOSSettingsTab: String, CaseIterable, Identifiable, Sendable {
    case wallpaper
    case desktop
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wallpaper: L10n.string("Wallpaper")
        case .desktop: L10n.string("Desktop & Windows")
        case .system: L10n.string("System")
        }
    }

    var symbol: String {
        switch self {
        case .wallpaper: "photo.on.rectangle.angled"
        case .desktop: "macwindow.on.rectangle"
        case .system: "sparkles"
        }
    }
}

@MainActor
@Observable
final class NousOSSettingsNavigation {
    static let shared = NousOSSettingsNavigation()
    var selectedTab: NousOSSettingsTab = .wallpaper

    private init() {}
}

// MARK: - Nous OS System Settings View

/// Floating large-radius Liquid Glass System Settings window inside Nous OS.
/// Hosts Wallpaper gallery & custom image/video import, Desktop & Window settings,
/// and the SOLE dedicated "Exit Nous OS" ("Return to Standard Browser") control.
struct NousOSSettingsView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var navigation = NousOSSettingsNavigation.shared
    @State private var customWallpapers: [NousOSWallpaperLibrary.ImportedWallpaper] = []
    @State private var importErrorMessage: String?
    @Namespace private var tabNamespace

    private var wallpaperLibrary: NousOSWallpaperLibrary {
        store.wallpaperLibrary
    }

    var body: some View {
        GeometryReader { geometry in
            let cardWidth = min(760, max(520, geometry.size.width - 72))
            let cardHeight = min(640, max(440, geometry.size.height - 130))
            let panelShape = RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous)

            ZStack {
                // Backdrop scrim — tap outside to dismiss Settings
                Color.black.opacity(colorScheme == .dark ? 0.44 : 0.22)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.dismissOverlay()
                    }

                VStack(spacing: 0) {
                    headerBar
                    Divider().opacity(0.32).padding(.horizontal, 20)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            switch navigation.selectedTab {
                            case .wallpaper:
                                wallpaperTabContent
                            case .desktop:
                                desktopTabContent
                            case .system:
                                systemTabContent
                            }
                        }
                        .padding(24)
                    }
                    .scrollIndicators(.hidden)
                }
                .environment(\.nousOSInsideGlassContainer, true)
                .frame(width: cardWidth, height: cardHeight)
                .background {
                    if reduceTransparency {
                        panelShape.fill(NousOSDesign.fallbackGlassFill(colorScheme: colorScheme))
                    } else {
                        ZStack {
                            panelShape.fill(.regularMaterial)
                            panelShape.fill(
                                colorScheme == .dark
                                    ? Color(white: 0.10).opacity(0.68)
                                    : Color.white.opacity(0.76)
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
                    color: Color.black.opacity(colorScheme == .dark ? 0.56 : 0.24),
                    radius: 46,
                    y: 20
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .onAppear {
            reloadCustomWallpapers()
        }
        .onExitCommand {
            store.dismissOverlay()
        }
    }

    // MARK: - Header & Segmented Capsule Tabs

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .nousOSGlass(in: Circle(), style: .tinted(Color.accentColor.opacity(0.18)))

                Text(L10n.string("System Settings"))
                    .font(.system(size: 15, weight: .semibold))
            }

            Spacer(minLength: 8)

            // Capsule Segmented Control
            HStack(spacing: 4) {
                ForEach(NousOSSettingsTab.allCases) { tab in
                    let isSelected = navigation.selectedTab == tab
                    Button {
                        withAnimation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion)) {
                            navigation.selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(tab.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.86))
                        .padding(.horizontal, 13)
                        .frame(height: 30)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.accentColor)
                                    .matchedGeometryEffect(id: "settings-tab-pill", in: tabNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .nousOSGlass(in: Capsule(), style: .clear, showsRim: true, rimOpacity: 0.8)

            Spacer(minLength: 8)

            NousOSCircleButton(
                "xmark",
                label: L10n.string("Close"),
                size: 30,
                symbolSize: 11,
                symbolWeight: .semibold
            ) {
                store.dismissOverlay()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    // MARK: - Tab 1: Wallpaper

    private var wallpaperTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Live Wallpaper Preview Hero + Import Controls
            VStack(spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    NousOSWallpaperView(
                        config: store.wallpaper,
                        isPreview: true,
                        library: wallpaperLibrary
                    )
                    .frame(height: 172)
                    .clipShape(RoundedRectangle(cornerRadius: NousOSDesign.cardCornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: NousOSDesign.cardCornerRadius, style: .continuous)
                            .strokeBorder(NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: 1.0), lineWidth: 0.85)
                            .allowsHitTesting(false)
                    }

                    HStack(spacing: 8) {
                        NousOSCapsulePill(style: .regular, horizontalPadding: 12, height: 28, shadowRadius: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: activeWallpaperSymbol)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                Text(store.wallpaper.source.displayName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }

                        NousOSCapsulePill(style: .clear, horizontalPadding: 10, height: 26, shadowRadius: 0) {
                            Text(activeWallpaperKindLabel)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                }

                // Custom Image & Video Import Action Pills
                HStack(spacing: 10) {
                    Button {
                        presentWallpaperPicker(kind: .image)
                    } label: {
                        Label(L10n.string("Choose Image…"), systemImage: "photo.badge.plus")
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 36, horizontalPadding: 16))

                    Button {
                        presentWallpaperPicker(kind: .video)
                    } label: {
                        Label(L10n.string("Choose Video…"), systemImage: "film.stack")
                    }
                    .buttonStyle(NousOSCapsuleButtonStyle(prominent: false, height: 36, horizontalPadding: 16))

                    Spacer()

                    if store.wallpaper != .default {
                        Button(L10n.string("Reset")) {
                            store.updateWallpaper(.default)
                            store.showToast(L10n.string("Wallpaper Reset"))
                        }
                        .buttonStyle(NousOSCapsuleButtonStyle(height: 32, horizontalPadding: 13))
                    }
                }

                if let importErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(importErrorMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button { self.importErrorMessage = nil } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .nousOSGlass(in: Capsule(), style: .tinted(.orange.opacity(0.14)))
                }
            }

            // Built-in Dynamic Wallpapers Grid (All 5 Presets)
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader(
                    title: L10n.string("Dynamic Wallpapers"),
                    subtitle: L10n.string("GPU-accelerated Liquid Glass motion backgrounds.")
                )

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 126, maximum: 168), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(NousOSDynamicWallpaper.allCases) { preset in
                        let source = NousOSWallpaperSource.dynamic(preset)
                        Button {
                            var updated = store.wallpaper
                            updated.source = source
                            store.updateWallpaper(updated)
                        } label: {
                            NousOSWallpaperThumbnail(
                                source: source,
                                isSelected: store.wallpaper.source == source,
                                title: preset.displayName,
                                library: wallpaperLibrary
                            )
                            .aspectRatio(16.0 / 10.0, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                        .help("\(preset.displayName) — \(preset.subtitle)")
                    }
                }
            }

            // User-Imported Custom Wallpapers
            if !customWallpapers.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader(
                        title: L10n.string("Custom Wallpapers"),
                        subtitle: L10n.string("Your imported static images and looping videos.")
                    )

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 126, maximum: 168), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(customWallpapers) { item in
                            CustomWallpaperCard(
                                item: item,
                                isSelected: store.wallpaper.source == item.source,
                                library: wallpaperLibrary,
                                onSelect: {
                                    var updated = store.wallpaper
                                    updated.source = item.source
                                    store.updateWallpaper(updated)
                                },
                                onDelete: {
                                    deleteCustomWallpaper(item)
                                }
                            )
                        }
                    }
                }
            }

            // Wallpaper Fine-Tuning Controls Card
            NousOSGlassSurface(cornerRadius: NousOSDesign.cardCornerRadius, style: .clear) {
                VStack(alignment: .leading, spacing: 16) {
                    // Dim Slider
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.string("Dim"))
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            Text("\(Int((store.wallpaper.clampedDimAmount * 100).rounded()))%")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { store.wallpaper.clampedDimAmount },
                                set: { newValue in
                                    var updated = store.wallpaper
                                    updated.dimAmount = newValue
                                    store.updateWallpaper(updated)
                                }
                            ),
                            in: NousOSWallpaperConfig.dimRange
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().opacity(0.3)

                    // Blur Slider
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.string("Blur"))
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            Text("\(Int(store.wallpaper.clampedBlurRadius.rounded())) pt")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { store.wallpaper.clampedBlurRadius },
                                set: { newValue in
                                    var updated = store.wallpaper
                                    updated.blurRadius = newValue
                                    store.updateWallpaper(updated)
                                }
                            ),
                            in: NousOSWallpaperConfig.blurRange
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().opacity(0.3)

                    // Fill / Fit Mode Capsule Picker
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("Wallpaper Scaling"))
                                .font(.system(size: 13.5, weight: .medium))
                            Text(L10n.string("Applies to custom image and video wallpapers."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 4) {
                            ForEach(NousOSWallpaperFillMode.allCases) { mode in
                                let selected = store.wallpaper.fillMode == mode
                                Button {
                                    var updated = store.wallpaper
                                    updated.fillMode = mode
                                    store.updateWallpaper(updated)
                                } label: {
                                    Text(mode.displayName)
                                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? .white : .primary)
                                        .padding(.horizontal, 12)
                                        .frame(height: 28)
                                        .background(selected ? Color.accentColor : Color.clear, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .nousOSGlass(in: Capsule(), style: .clear, rimOpacity: 0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().opacity(0.3)

                    // Animate Dynamic Wallpaper Toggle
                    settingsToggleRow(
                        title: L10n.string("Animate Dynamic Wallpaper"),
                        subtitle: L10n.string("Smoothly animates dynamic presets and plays looping video wallpapers."),
                        isOn: Binding(
                            get: { store.wallpaper.isAnimated },
                            set: { newValue in
                                var updated = store.wallpaper
                                updated.isAnimated = newValue
                                store.updateWallpaper(updated)
                            }
                        )
                    )
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Tab 2: Desktop & Windows

    private var desktopTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            NousOSGlassSurface(cornerRadius: NousOSDesign.cardCornerRadius, style: .clear) {
                VStack(alignment: .leading, spacing: 16) {
                    settingsToggleRow(
                        title: L10n.string("Edge Snap"),
                        subtitle: L10n.string("Snap floating windows to halves or corners when dragging near screen edges."),
                        isOn: Binding(
                            get: { store.settings.edgeSnapEnabled },
                            set: { enabled in
                                store.updateSettings { $0.edgeSnapEnabled = enabled }
                            }
                        )
                    )

                    Divider().opacity(0.3)

                    settingsToggleRow(
                        title: L10n.string("Show Clock"),
                        subtitle: L10n.string("Display the date and live clock capsule in the top bar."),
                        isOn: Binding(
                            get: { store.settings.showsClock },
                            set: { shows in
                                store.updateSettings { $0.showsClock = shows }
                            }
                        )
                    )

                    Divider().opacity(0.3)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L10n.string("Dock Icon Size"))
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            Text("\(Int(store.settings.dockIconSize.rounded())) pt")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { store.settings.dockIconSize },
                                set: { size in
                                    store.updateSettings { $0.dockIconSize = size }
                                }
                            ),
                            in: 36...56,
                            step: 2
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Divider().opacity(0.3)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("Appearance"))
                                .font(.system(size: 13.5, weight: .medium))
                            Text(L10n.string("Choose how Nous Browser looks."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 4) {
                            ForEach(BrowserAppearanceMode.allCases) { mode in
                                let selected = store.appearance.mode == mode
                                Button {
                                    store.appearance.select(mode)
                                } label: {
                                    Text(mode.title)
                                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? .white : .primary)
                                        .padding(.horizontal, 11)
                                        .frame(height: 28)
                                        .background(selected ? Color.accentColor : Color.clear, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .nousOSGlass(in: Capsule(), style: .clear, rimOpacity: 0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Quick Window Arrangement Actions
            NousOSGlassSurface(cornerRadius: NousOSDesign.cardCornerRadius, style: .clear) {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(
                        title: L10n.string("Arrange Windows"),
                        subtitle: L10n.string("Quickly organize open desktop windows across your workspace.")
                    )

                    HStack(spacing: 10) {
                        Button {
                            store.tileAllWindows()
                            store.dismissOverlay()
                        } label: {
                            Label(L10n.string("Tile All"), systemImage: "square.grid.2x2")
                        }
                        .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 36, horizontalPadding: 16))
                        .disabled(store.visibleWindowsOrdered.isEmpty)

                        Button {
                            store.cascadeWindows()
                            store.dismissOverlay()
                        } label: {
                            Label(L10n.string("Cascade"), systemImage: "square.stack.3d.up")
                        }
                        .buttonStyle(NousOSCapsuleButtonStyle(height: 36, horizontalPadding: 16))
                        .disabled(store.visibleWindowsOrdered.isEmpty)

                        Button {
                            store.toggleExpose()
                        } label: {
                            Label(L10n.string("Exposé"), systemImage: "rectangle.3.group")
                        }
                        .buttonStyle(NousOSCapsuleButtonStyle(height: 36, horizontalPadding: 16))
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Tab 3: System (Includes the SOLE "Exit Nous OS" Action)

    private var systemTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Nous OS Immersive Fullscreen Information Card
            NousOSGlassSurface(cornerRadius: NousOSDesign.cardCornerRadius, style: .clear) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.accentColor, Color.cyan],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 48, height: 48)
                            Image(systemName: "sparkles")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: Color.accentColor.opacity(0.34), radius: 10, y: 4)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.string("Nous OS"))
                                .font(.custom("InstrumentSerif-Regular", size: 24))
                            Text(L10n.string("Immersive Fullscreen Desktop Mode"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        NousOSCapsulePill(style: .clear, horizontalPadding: 12, height: 28, shadowRadius: 0) {
                            Text(appVersionLabel)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(L10n.string("Nous OS replaces the standard browser chrome with a full-screen Liquid Glass desktop where every website runs in its own floating, resizable window. The macOS Menu Bar and Dock stay hidden while Nous OS is active."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider().opacity(0.3)

                    // Keyboard Shortcuts Reference
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.string("Keyboard Shortcuts"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                            spacing: 8
                        ) {
                            shortcutBadge("⌘K", L10n.string("Spotlight"))
                            shortcutBadge("⌘Tab", L10n.string("Switch Windows"))
                            shortcutBadge(L10n.string("4-Finger ↑"), L10n.string("Exposé"))
                            shortcutBadge("⌘N", L10n.string("New Window"))
                            shortcutBadge("⌘L", L10n.string("Address Bar"))
                            shortcutBadge("⌘,", L10n.string("System Settings"))
                            shortcutBadge("⌘W", L10n.string("Close Window"))
                            shortcutBadge("⌘M", L10n.string("Minimize"))
                        }
                    }
                }
                .padding(18)
            }

            // SOLE Dedicated "Exit Nous OS" Section
            NousOSGlassSurface(
                cornerRadius: NousOSDesign.cardCornerRadius,
                style: .tinted(Color.red.opacity(colorScheme == .dark ? 0.16 : 0.08))
            ) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.string("Exit Nous OS"))
                            .font(.system(size: 15, weight: .semibold))
                        Text(L10n.string("Return to Standard Browser and restore your regular browser windows, macOS Menu Bar, and Dock."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 12)

                    Button {
                        store.requestExit()
                    } label: {
                        Label(L10n.string("Exit Nous OS"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .buttonStyle(
                        NousOSCapsuleButtonStyle(
                            prominent: true,
                            tint: Color(red: 0.88, green: 0.24, blue: 0.22),
                            height: 42,
                            horizontalPadding: 20
                        )
                    )
                    .help(L10n.string("Return to Standard Browser"))
                    .accessibilityLabel(L10n.string("Exit Nous OS"))
                }
                .padding(18)
            }
        }
    }

    // MARK: - Helpers

    private var activeWallpaperSymbol: String {
        switch store.wallpaper.source {
        case .dynamic: "sparkles"
        case .customImage: "photo"
        case .customVideo: "film"
        }
    }

    private var activeWallpaperKindLabel: String {
        switch store.wallpaper.source {
        case .dynamic: L10n.string("Dynamic")
        case .customImage: L10n.string("Image")
        case .customVideo: L10n.string("Video")
        }
    }

    private var appVersionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "v\(version)"
    }

    private func settingsToggleRow(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func shortcutBadge(_ keys: String, _ label: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.9))
            Spacer()
            Text(verbatim: keys)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .nousOSGlass(in: Capsule(), style: .clear, rimOpacity: 0.6)
    }

    private func reloadCustomWallpapers() {
        customWallpapers = wallpaperLibrary.listCustomWallpapers()
    }

    private func presentWallpaperPicker(kind: NousOSWallpaperLibrary.MediaKind) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.allowedContentTypes = kind == .image
            ? NousOSWallpaperLibrary.supportedImageTypes
            : NousOSWallpaperLibrary.supportedVideoTypes
        panel.prompt = L10n.string("Use")
        panel.message = kind == .image
            ? L10n.string("Choose an image to use as your Nous OS wallpaper.")
            : L10n.string("Choose a video to loop silently as your Nous OS wallpaper.")

        let completion: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let selectedURL = panel.url else { return }
            importWallpaper(from: selectedURL)
        }

        if let hostWindow = store.hostWindow {
            panel.beginSheetModal(for: hostWindow) { response in
                MainActor.assumeIsolated {
                    completion(response)
                }
            }
        } else {
            panel.begin { response in
                MainActor.assumeIsolated {
                    completion(response)
                }
            }
        }
    }

    private func importWallpaper(from url: URL) {
        do {
            let importedSource = try wallpaperLibrary.importWallpaper(from: url)
            var updated = store.wallpaper
            updated.source = importedSource
            store.updateWallpaper(updated)
            importErrorMessage = nil
            reloadCustomWallpapers()
            store.showToast(L10n.string("Wallpaper Updated"))
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private func deleteCustomWallpaper(_ item: NousOSWallpaperLibrary.ImportedWallpaper) {
        do {
            try wallpaperLibrary.deleteWallpaper(filename: item.filename)
            if store.wallpaper.source == item.source {
                var fallback = store.wallpaper
                fallback.source = .dynamic(.liquidAurora)
                store.updateWallpaper(fallback)
            }
            reloadCustomWallpapers()
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - Custom Wallpaper Thumbnail Card with Delete Circle

private struct CustomWallpaperCard: View {
    let item: NousOSWallpaperLibrary.ImportedWallpaper
    let isSelected: Bool
    let library: NousOSWallpaperLibrary
    let onSelect: () -> Void
    let onDelete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: onSelect) {
                NousOSWallpaperThumbnail(
                    source: item.source,
                    isSelected: isSelected,
                    title: item.source.displayName,
                    library: library
                )
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
            }
            .buttonStyle(.plain)

            if isHovered {
                NousOSCircleButton(
                    "trash",
                    label: L10n.string("Remove"),
                    size: 24,
                    symbolSize: 10,
                    tint: .red
                ) {
                    onDelete()
                }
                .padding(7)
                .transition(.scale(scale: 0.75).combined(with: .opacity))
            }
        }
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
    }
}
