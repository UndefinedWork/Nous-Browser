import AppKit
import SwiftUI

// MARK: - Mission Control / Exposé Overview

/// Full-desktop Exposé overview displaying all open & minimized Nous OS windows as
/// large-radius Liquid Glass preview cards using cached `store.snapshots[item.id]`.
struct NousOSExposeView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var allWindows: [NousOSWindowItem] {
        // Show non-minimized windows ordered front-to-back first, then minimized windows
        let visible = store.visibleWindowsOrdered.reversed()
        let minimized = store.minimizedWindows
        return Array(visible) + minimized
    }

    var body: some View {
        ZStack {
            // Dimmed backdrop — tap empty space to exit Exposé
            Color.black.opacity(colorScheme == .dark ? 0.36 : 0.18)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    store.dismissOverlay()
                }

            VStack(spacing: 20) {
                headerBar
                    .padding(.top, max(58, store.workArea.minY + 6))

                if allWindows.isEmpty {
                    emptyDesktopState
                } else {
                    windowGrid
                }

                bottomControlPill
                    .padding(.bottom, 26)
            }
            .padding(.horizontal, 36)
        }
        .onExitCommand {
            store.dismissOverlay()
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            NousOSCapsulePill(style: .regular, horizontalPadding: 16, height: 38, shadowRadius: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.3.group")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(L10n.string("Exposé"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(windowCountText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.76))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                }
            }

            Spacer()

            NousOSCircleButton(
                "xmark",
                label: L10n.string("Close"),
                size: NousOSDesign.circleButtonRegular,
                symbolSize: 12,
                symbolWeight: .semibold
            ) {
                store.dismissOverlay()
            }
        }
        .frame(maxWidth: 1240)
    }

    private var windowCountText: String {
        let count = allWindows.count
        return count == 1 ? L10n.string("1 Window") : L10n.format("%d Windows", count)
    }

    // MARK: - Window Grid

    private var windowGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 270, maximum: 370), spacing: 24)],
                spacing: 24
            ) {
                ForEach(allWindows) { item in
                    NousOSExposeWindowCard(
                        item: item,
                        snapshot: store.snapshots[item.id],
                        isFocused: store.focusedWindowID == item.id && !item.isMinimized,
                        onSelect: {
                            if item.isMinimized {
                                store.restoreWindow(item.id)
                            } else {
                                store.focusWindow(item.id)
                            }
                            store.dismissOverlay()
                        },
                        onClose: {
                            withAnimation(NousOSMotion.resolved(NousOSMotion.expose, reduceMotion: reduceMotion)) {
                                store.closeWindow(item.id)
                            }
                        }
                    )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .animation(NousOSMotion.resolved(NousOSMotion.expose, reduceMotion: reduceMotion), value: allWindows.map(\.id))
    }

    // MARK: - Empty State

    private var emptyDesktopState: some View {
        VStack(spacing: 16) {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 66, height: 66)
                    .nousOSGlass(in: Circle(), style: .regular)

                Text(L10n.string("No Open Windows"))
                    .font(.system(size: 18, weight: .semibold))

                Text(L10n.string("Open a new floating web window to get started on Nous OS."))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Button {
                    store.dismissOverlay()
                    _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
                } label: {
                    Label(L10n.string("New Window"), systemImage: "plus")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 38, horizontalPadding: 20))
                .padding(.top, 4)
            }
            .padding(34)
            .environment(\.nousOSInsideGlassContainer, true)
            .background {
                let shape = RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous)
                if reduceTransparency {
                    shape.fill(NousOSDesign.fallbackGlassFill(colorScheme: colorScheme))
                } else {
                    ZStack {
                        shape.fill(.regularMaterial)
                        shape.fill(colorScheme == .dark ? Color(white: 0.10).opacity(0.68) : Color.white.opacity(0.76))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: NousOSDesign.windowCornerRadius, style: .continuous)
                    .strokeBorder(NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: 1.05), lineWidth: 0.9)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.18), radius: 30, y: 12)
            Spacer()
        }
    }

    // MARK: - Bottom Control Pill

    private var bottomControlPill: some View {
        NousOSCapsulePill(style: .regular, horizontalPadding: 10, height: 48, shadowRadius: 22) {
            HStack(spacing: 8) {
                Button {
                    store.dismissOverlay()
                    _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
                } label: {
                    Label(L10n.string("New Window"), systemImage: "plus")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(prominent: true, height: 34, horizontalPadding: 15))

                Button {
                    store.tileAllWindows()
                    store.dismissOverlay()
                } label: {
                    Label(L10n.string("Tile All"), systemImage: "square.grid.2x2")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(height: 34, horizontalPadding: 14))
                .disabled(allWindows.isEmpty)

                Button {
                    store.cascadeWindows()
                    store.dismissOverlay()
                } label: {
                    Label(L10n.string("Cascade"), systemImage: "square.stack.3d.up")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(height: 34, horizontalPadding: 14))
                .disabled(allWindows.isEmpty)

                Button {
                    store.dismissOverlay()
                } label: {
                    Label(L10n.string("Done"), systemImage: "checkmark")
                }
                .buttonStyle(NousOSCapsuleButtonStyle(height: 34, horizontalPadding: 14))
            }
        }
    }
}

// MARK: - Exposé Window Card

private struct NousOSExposeWindowCard: View {
    let item: NousOSWindowItem
    let snapshot: NSImage?
    let isFocused: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NousOSDesign.panelCornerRadius, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Snapshot Preview Area
            ZStack {
                if let snapshot {
                    Image(nsImage: snapshot)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    snapshotFallback
                }
            }
            .aspectRatio(16.0 / 10.0, contentMode: .fill)
            .clipped()
            .overlay(alignment: .topLeading) {
                if item.isMinimized {
                    Label(L10n.string("Minimized"), systemImage: "minus.circle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(10)
                } else if isFocused {
                    Text(L10n.string("Active"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.88), in: Capsule())
                        .padding(10)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    NousOSCircleButton(
                        "xmark",
                        label: L10n.string("Close Window"),
                        size: 28,
                        symbolSize: 10.5,
                        symbolWeight: .bold,
                        tint: .red
                    ) {
                        onClose()
                    }
                    .padding(10)
                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                }
            }

            Divider().opacity(0.28)

            // Bottom Window Metadata Bar
            HStack(spacing: 10) {
                NousOSWindowBadgeGlyph(tab: item.tab, size: 28)
                    .frame(width: 28, height: 28)
                    .nousOSGlass(in: Circle(), style: .clear)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.tab.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.tab.url?.host ?? item.tab.url?.absoluteString ?? L10n.string("Start Page"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .environment(\.nousOSInsideGlassContainer, true)
        .background {
            if reduceTransparency {
                cardShape.fill(
                    NousOSDesign.fallbackGlassFill(
                        colorScheme: colorScheme,
                        tint: isFocused ? Color.accentColor : nil
                    )
                )
            } else {
                ZStack {
                    cardShape.fill(.regularMaterial)
                    cardShape.fill(
                        colorScheme == .dark
                            ? Color(white: 0.11).opacity(0.70)
                            : Color.white.opacity(0.76)
                    )
                    if isFocused {
                        cardShape.fill(Color.accentColor.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    }
                }
            }
        }
        .clipShape(cardShape)
        .overlay {
            cardShape
                .strokeBorder(
                    isFocused
                        ? AnyShapeStyle(Color.accentColor.opacity(0.88))
                        : AnyShapeStyle(
                            NousOSDesign.glassRimGradient(
                                colorScheme: colorScheme,
                                emphasis: isHovered ? 1.25 : 0.9
                            )
                        ),
                    lineWidth: isFocused ? 2.0 : 0.85
                )
                .allowsHitTesting(false)
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? (isHovered ? 0.50 : 0.34) : (isHovered ? 0.24 : 0.14)),
            radius: isHovered ? 24 : 14,
            y: isHovered ? 10 : 6
        )
        .scaleEffect(isHovered && !reduceMotion ? 1.03 : 1.0)
        .contentShape(cardShape)
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.expose, reduceMotion: reduceMotion), value: isHovered)
    }

    private var snapshotFallback: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.08), Color.black.opacity(0.28)]
                    : [Color.white.opacity(0.70), Color.white.opacity(0.32)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 10) {
                NousOSWindowBadgeGlyph(tab: item.tab, size: 46)
                    .frame(width: 46, height: 46)
                    .nousOSGlass(in: Circle(), style: .regular)
                Text(item.tab.displayTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
            }
        }
    }
}
