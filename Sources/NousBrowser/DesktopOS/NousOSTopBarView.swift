import AppKit
import SwiftUI

// MARK: - Top Bar View

/// Floating Liquid Glass top bar for Nous OS composed of pure-capsule islands and
/// pure-circle utility controls.
///
/// NOTE: By design, there is NO "Exit Nous OS" button or menu item here.
/// Exiting Nous OS is exclusively available inside Nous OS Settings (`NousOSSettingsView`).
struct NousOSTopBarView: View {
    let store: NousOSDesktopStore

    @Environment(\.colorScheme) private var colorScheme
    @State private var showsAboutPopover = false

    private var hasVisibleWindows: Bool {
        !store.visibleWindowsOrdered.isEmpty
    }

    var body: some View {
        // Left & Right floating capsule/circle clusters flanking the display top edge
        // (center stays completely clear for MacBook camera notch screens).
        HStack(spacing: NousOSDesign.topBarClusterSpacing) {
            leftSystemCluster
            Spacer(minLength: 16)
            rightUtilityCluster
        }
        .padding(.horizontal, NousOSDesign.topBarEdgeInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Left System Capsule

    private var leftSystemCluster: some View {
        HStack(spacing: 6) {
            Menu {
                Group {
                    Button {
                        showsAboutPopover = true
                    } label: {
                        Label(L10n.string("About Nous OS"), systemImage: "sparkles")
                    }

                    Divider()

                    Button {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        _ = store.openWindow(url: nil, title: nil, frame: nil, isPopup: false)
                    } label: {
                        Label(L10n.string("New Window"), systemImage: "plus.rectangle.on.rectangle")
                    }

                    Button {
                        store.toggleSpotlight()
                    } label: {
                        Label(L10n.string("Spotlight"), systemImage: "magnifyingglass")
                    }

                    Divider()

                    Button {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        store.tileAllWindows()
                    } label: {
                        Label(L10n.string("Tile All Windows"), systemImage: "square.grid.2x2")
                    }
                    .disabled(!hasVisibleWindows)

                    Button {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        store.cascadeWindows()
                    } label: {
                        Label(L10n.string("Cascade Windows"), systemImage: "square.stack.3d.up")
                    }
                    .disabled(!hasVisibleWindows)

                    Button {
                        store.toggleExpose()
                    } label: {
                        Label(L10n.string("Exposé"), systemImage: "rectangle.3.group")
                    }

                    Divider()

                    Button {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        store.takeScreenshot()
                    } label: {
                        Label(
                            captureMenuTitle(L10n.string("Take Screenshot"), shortcut: CaptureShortcuts.shared.shortcut(.screenshot)),
                            systemImage: "camera.viewfinder"
                        )
                    }

                    Button {
                        if store.activeOverlay != .none { store.dismissOverlay() }
                        store.toggleRecording()
                    } label: {
                        let recording = CaptureCoordinator.shared.isRecording
                        Label(
                            captureMenuTitle(
                                L10n.string(recording ? "Stop Recording" : "Record Screen"),
                                shortcut: CaptureShortcuts.shared.shortcut(.recording)
                            ),
                            systemImage: recording ? "stop.circle.fill" : "record.circle"
                        )
                    }

                    Divider()

                    Button {
                        openSettings(tab: .wallpaper)
                    } label: {
                        Label(L10n.string("Change Wallpaper…"), systemImage: "photo.on.rectangle.angled")
                    }

                    Button {
                        openSettings(tab: nil)
                    } label: {
                        Label(L10n.string("System Settings…"), systemImage: "gearshape")
                    }
                }
                .labelStyle(.titleAndIcon)
            } label: {
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.accentColor.opacity(0.92), Color.cyan.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 18, height: 18)
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    Text(L10n.string("Nous OS"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, 8)
                .padding(.trailing, 11)
                .frame(height: 32)
                .nousOSGlass(
                    in: Capsule(),
                    style: .regular,
                    interactive: true,
                    showsRim: true
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 10, y: 4)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L10n.string("Nous OS"))
            .popover(isPresented: $showsAboutPopover, arrowEdge: .bottom) {
                NousOSAboutPopover(windowCount: store.windows.count)
            }
        }
    }

    // MARK: - Right Live Clock

    private var rightUtilityCluster: some View {
        Group {
            if store.settings.showsClock {
                liveClockCapsule
            }
        }
    }

    private func captureMenuTitle(_ title: String, shortcut: CaptureShortcut?) -> String {
        guard let display = shortcut?.display, !display.isEmpty else { return title }
        return "\(title)  \(display)"
    }

    private var liveClockCapsule: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            NousOSCapsulePill(
                style: .regular,
                horizontalPadding: 12,
                height: 32,
                shadowRadius: 10
            ) {
                HStack(spacing: 6) {
                    Text(context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.75))
                    Text(context.date.formatted(.dateTime.hour().minute()))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                }
            }
        }
    }

    private func openSettings(tab: NousOSSettingsTab?) {
        if let tab {
            NousOSSettingsNavigation.shared.selectedTab = tab
        }
        if store.activeOverlay != .settings {
            store.toggleSettings()
        }
    }
}

// MARK: - About Nous OS Popover

private struct NousOSAboutPopover: View {
    let windowCount: Int

    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return short
    }

    var body: some View {
        VStack(spacing: 12) {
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
            .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 4)

            VStack(spacing: 3) {
                Text(L10n.string("Nous OS"))
                    .font(.custom("InstrumentSerif-Regular", size: 24))
                Text(L10n.format("Nous Browser %@", versionString))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Text(L10n.string("Immersive Liquid Glass desktop workspace for multi-window browsing."))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 220)

            NousOSCapsulePill(style: .clear, horizontalPadding: 12, height: 26, shadowRadius: 0) {
                Text(windowCount == 1 ? L10n.string("1 Window") : L10n.format("%d Windows", windowCount))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 260)
    }
}
