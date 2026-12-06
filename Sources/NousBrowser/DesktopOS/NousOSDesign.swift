import AppKit
import SwiftUI

// MARK: - Design Tokens

/// Signature Liquid Glass tokens for Nous OS mode: pure circles, capsule pills,
/// generous continuous rounded corners, specular rim highlights, and layered ambient shadows.
enum NousOSDesign {
    // Large continuous corner radii
    static let windowCornerRadius: CGFloat = 26
    static let panelCornerRadius: CGFloat = 24
    static let cardCornerRadius: CGFloat = 20
    static let controlCornerRadius: CGFloat = 16
    static let thumbnailCornerRadius: CGFloat = 16

    // Pure-circle button & control metrics
    static let circleButtonMini: CGFloat = 24
    static let circleButtonSmall: CGFloat = 28
    static let circleButtonMedium: CGFloat = 32
    static let circleButtonRegular: CGFloat = 36
    static let circleButtonLarge: CGFloat = 44
    static let dockIconSize: CGFloat = 48
    static let trafficDotSize: CGFloat = 13
    static let trafficDotSpacing: CGFloat = 8

    // Capsule top bar, Dock & pill metrics
    static let topBarHeight: CGFloat = 36
    static let topBarEdgeInset: CGFloat = 14
    static let topBarClusterSpacing: CGFloat = 8
    static let dockHeight: CGFloat = 66
    static let dockBottomInset: CGFloat = 14
    static let dockHorizontalPadding: CGFloat = 14
    static let dockItemSpacing: CGFloat = 10
    static let windowTitleBarHeight: CGFloat = 44
    static let pillHeightSmall: CGFloat = 28
    static let pillHeightRegular: CGFloat = 34
    static let pillHeightLarge: CGFloat = 42

    // Active / inactive window rim strokes
    static let activeWindowRimWidth: CGFloat = 1.0
    static let inactiveWindowRimWidth: CGFloat = 0.75

    static func windowRimWidth(isActive: Bool) -> CGFloat {
        isActive ? activeWindowRimWidth : inactiveWindowRimWidth
    }

    static func windowRimStroke(isActive: Bool, colorScheme: ColorScheme) -> LinearGradient {
        let topOpacity: Double
        let midOpacity: Double
        let bottomOpacity: Double

        switch (colorScheme, isActive) {
        case (.dark, true):
            topOpacity = 0.34
            midOpacity = 0.14
            bottomOpacity = 0.20
        case (.dark, false):
            topOpacity = 0.16
            midOpacity = 0.07
            bottomOpacity = 0.10
        case (.light, true):
            topOpacity = 0.78
            midOpacity = 0.30
            bottomOpacity = 0.42
        case (.light, false):
            topOpacity = 0.44
            midOpacity = 0.16
            bottomOpacity = 0.22
        @unknown default:
            topOpacity = 0.30
            midOpacity = 0.12
            bottomOpacity = 0.18
        }

        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(topOpacity), location: 0.0),
                .init(color: Color.white.opacity(midOpacity), location: 0.46),
                .init(color: Color.white.opacity(bottomOpacity), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func windowOuterStroke(isActive: Bool, colorScheme: ColorScheme) -> Color {
        switch (colorScheme, isActive) {
        case (.dark, true): Color.black.opacity(0.45)
        case (.dark, false): Color.black.opacity(0.28)
        case (.light, true): Color.black.opacity(0.14)
        case (.light, false): Color.black.opacity(0.08)
        @unknown default: Color.black.opacity(0.20)
        }
    }

    // Dual-layer ambient + contact window shadows
    static func windowShadowColor(isActive: Bool, colorScheme: ColorScheme) -> Color {
        switch (colorScheme, isActive) {
        case (.dark, true): Color.black.opacity(0.56)
        case (.dark, false): Color.black.opacity(0.32)
        case (.light, true): Color.black.opacity(0.28)
        case (.light, false): Color.black.opacity(0.14)
        @unknown default: Color.black.opacity(0.30)
        }
    }

    static func windowShadowRadius(isActive: Bool) -> CGFloat {
        isActive ? 38 : 18
    }

    static func windowShadowY(isActive: Bool) -> CGFloat {
        isActive ? 18 : 8
    }

    static func windowContactShadowColor(isActive: Bool, colorScheme: ColorScheme) -> Color {
        switch (colorScheme, isActive) {
        case (.dark, true): Color.black.opacity(0.40)
        case (.dark, false): Color.black.opacity(0.22)
        case (.light, true): Color.black.opacity(0.14)
        case (.light, false): Color.black.opacity(0.07)
        @unknown default: Color.black.opacity(0.18)
        }
    }

    static func windowContactShadowRadius(isActive: Bool) -> CGFloat {
        isActive ? 6 : 3
    }

    // Specular rim for Liquid Glass surfaces, pills, and pure-circle buttons
    static func glassRimGradient(colorScheme: ColorScheme, emphasis: Double = 1.0) -> LinearGradient {
        let clamped = max(0, min(1.5, emphasis))
        let top = (colorScheme == .dark ? 0.30 : 0.72) * clamped
        let mid = (colorScheme == .dark ? 0.08 : 0.22) * clamped
        let bottom = (colorScheme == .dark ? 0.16 : 0.36) * clamped
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(min(1, top)), location: 0.0),
                .init(color: Color.white.opacity(min(1, mid)), location: 0.5),
                .init(color: Color.white.opacity(min(1, bottom)), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func fallbackGlassFill(colorScheme: ColorScheme, tint: Color? = nil) -> Color {
        let base = colorScheme == .dark
            ? Color(white: 0.13).opacity(0.94)
            : Color(white: 0.96).opacity(0.95)
        if let tint {
            return base.mix(with: tint, by: colorScheme == .dark ? 0.22 : 0.14)
        }
        return base
    }

    static func nestedGlassBaseFill(
        colorScheme: ColorScheme,
        style: NousOSGlassStyle,
        interactive: Bool
    ) -> Color {
        switch style {
        case .clear:
            return colorScheme == .dark
                ? Color.white.opacity(interactive ? 0.08 : 0.05)
                : Color.white.opacity(interactive ? 0.44 : 0.30)
        case .regular:
            return colorScheme == .dark
                ? Color.white.opacity(interactive ? 0.13 : 0.08)
                : Color.white.opacity(interactive ? 0.72 : 0.58)
        case .tinted:
            return colorScheme == .dark
                ? Color.white.opacity(0.06)
                : Color.white.opacity(0.42)
        }
    }

    static func nestedGlassHairline(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    static func primaryForeground(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88)
    }

    static func secondaryForeground(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.58)
    }

    static func tertiaryForeground(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.46) : Color.black.opacity(0.38)
    }

    static func glassBackdropVeil(
        colorScheme: ColorScheme,
        style: NousOSGlassStyle,
        interactive: Bool
    ) -> Color {
        switch style {
        case .clear:
            return colorScheme == .dark
                ? Color(white: 0.10).opacity(interactive ? 0.34 : 0.28)
                : Color.white.opacity(interactive ? 0.38 : 0.30)
        case .regular:
            return colorScheme == .dark
                ? Color(white: 0.11).opacity(interactive ? 0.54 : 0.46)
                : Color.white.opacity(interactive ? 0.64 : 0.54)
        case .tinted:
            return colorScheme == .dark
                ? Color(white: 0.11).opacity(0.42)
                : Color.white.opacity(0.46)
        }
    }

    static func glassSpecularSheen(colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.white.opacity(colorScheme == .dark ? 0.15 : 0.50), location: 0.0),
                .init(color: Color.white.opacity(colorScheme == .dark ? 0.04 : 0.12), location: 0.34),
                .init(color: Color.clear, location: 0.66),
                .init(color: Color.white.opacity(colorScheme == .dark ? 0.05 : 0.18), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Glass Container Environment

private struct NousOSInsideGlassContainerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Tracks whether the current view hierarchy is already inside a macOS 26 Liquid Glass container
    /// so inner cards and controls never nest `.glassEffect()` (which blanks inner content).
    var nousOSInsideGlassContainer: Bool {
        get { self[NousOSInsideGlassContainerKey.self] }
        set { self[NousOSInsideGlassContainerKey.self] = newValue }
    }
}

// MARK: - Motion

/// Spring curves calibrated for Nous OS desktop interactions.
enum NousOSMotion {
    static let spring = Animation.spring(response: 0.30, dampingFraction: 0.84)
    static let interactive = Animation.spring(response: 0.19, dampingFraction: 0.74)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.88)
    static let windowSettle = Animation.spring(response: 0.36, dampingFraction: 0.82)
    static let expose = Animation.spring(response: 0.38, dampingFraction: 0.84)
    static let dockBounce = Animation.spring(response: 0.28, dampingFraction: 0.62)

    static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

// MARK: - Glass Surface

enum NousOSGlassStyle: Equatable, Sendable {
    case regular
    case clear
    case tinted(Color)

    func resolvedGlass(interactive: Bool) -> Glass {
        let base: Glass = switch self {
        case .regular:
            .regular
        case .clear:
            .clear
        case .tinted(let color):
            .regular.tint(color)
        }
        return interactive ? base.interactive() : base
    }

    var tintColor: Color? {
        if case .tinted(let color) = self { return color }
        return nil
    }
}

/// Adaptive macOS 26 Liquid Glass container with specular rim stroke and Reduce Transparency fallback.
struct NousOSGlassSurface<S: InsettableShape, Content: View>: View {
    let shape: S
    var style: NousOSGlassStyle = .regular
    var interactive: Bool = false
    var showsRim: Bool = true
    var rimOpacity: Double = 1.0
    var rimWidth: CGFloat = 0.75
    let content: Content

    init(
        shape: S,
        style: NousOSGlassStyle = .regular,
        interactive: Bool = false,
        showsRim: Bool = true,
        rimOpacity: Double = 1.0,
        rimWidth: CGFloat = 0.75,
        @ViewBuilder content: () -> Content
    ) {
        self.shape = shape
        self.style = style
        self.interactive = interactive
        self.showsRim = showsRim
        self.rimOpacity = rimOpacity
        self.rimWidth = rimWidth
        self.content = content()
    }

    var body: some View {
        content
            .nousOSGlass(
                in: shape,
                style: style,
                interactive: interactive,
                showsRim: showsRim,
                rimOpacity: rimOpacity,
                rimWidth: rimWidth
            )
    }
}

extension NousOSGlassSurface where S == RoundedRectangle {
    init(
        cornerRadius: CGFloat = NousOSDesign.panelCornerRadius,
        style: NousOSGlassStyle = .regular,
        interactive: Bool = false,
        showsRim: Bool = true,
        rimOpacity: Double = 1.0,
        rimWidth: CGFloat = 0.75,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            style: style,
            interactive: interactive,
            showsRim: showsRim,
            rimOpacity: rimOpacity,
            rimWidth: rimWidth,
            content: content
        )
    }
}

private struct NousOSGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let style: NousOSGlassStyle
    let interactive: Bool
    let showsRim: Bool
    let rimOpacity: Double
    let rimWidth: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nousOSInsideGlassContainer) private var insideGlassContainer

    func body(content: Content) -> some View {
        let primary = NousOSDesign.primaryForeground(colorScheme: colorScheme)
        let secondary = NousOSDesign.secondaryForeground(colorScheme: colorScheme)
        let tertiary = NousOSDesign.tertiaryForeground(colorScheme: colorScheme)

        Group {
            if reduceTransparency {
                content
                    .foregroundStyle(primary, secondary, tertiary)
                    .background(
                        NousOSDesign.fallbackGlassFill(colorScheme: colorScheme, tint: style.tintColor),
                        in: shape
                    )
            } else if insideGlassContainer {
                content
                    .foregroundStyle(primary, secondary, tertiary)
                    .background {
                        ZStack {
                            shape.fill(
                                NousOSDesign.nestedGlassBaseFill(
                                    colorScheme: colorScheme,
                                    style: style,
                                    interactive: interactive
                                )
                            )
                            if let tint = style.tintColor {
                                shape.fill(tint)
                            }
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.09 : 0.32),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        }
                    }
                    .overlay {
                        if showsRim {
                            shape
                                .strokeBorder(
                                    NousOSDesign.nestedGlassHairline(colorScheme: colorScheme),
                                    lineWidth: 0.5
                                )
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            } else {
                content
                    .environment(\.nousOSInsideGlassContainer, true)
                    .foregroundStyle(primary, secondary, tertiary)
                    .background {
                        ZStack {
                            shape.fill(style == .clear ? Material.ultraThinMaterial : Material.thinMaterial)
                            shape.fill(
                                NousOSDesign.glassBackdropVeil(
                                    colorScheme: colorScheme,
                                    style: style,
                                    interactive: interactive
                                )
                            )
                            if let tint = style.tintColor {
                                shape.fill(tint)
                            }
                            shape.fill(NousOSDesign.glassSpecularSheen(colorScheme: colorScheme))
                        }
                    }
                    .overlay {
                        if showsRim {
                            shape
                                .stroke(
                                    Color.black.opacity(colorScheme == .dark ? 0.36 : 0.09),
                                    lineWidth: 0.5
                                )
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }
        }
        .overlay {
            if showsRim {
                shape
                    .strokeBorder(
                        NousOSDesign.glassRimGradient(colorScheme: colorScheme, emphasis: rimOpacity),
                        lineWidth: rimWidth
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(shape)
    }
}

private struct NousOSWindowChromeModifier: ViewModifier {
    let isActive: Bool
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        NousOSDesign.windowRimStroke(isActive: isActive, colorScheme: colorScheme),
                        lineWidth: NousOSDesign.windowRimWidth(isActive: isActive)
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay {
                shape
                    .stroke(
                        NousOSDesign.windowOuterStroke(isActive: isActive, colorScheme: colorScheme),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .shadow(
                color: NousOSDesign.windowContactShadowColor(isActive: isActive, colorScheme: colorScheme),
                radius: NousOSDesign.windowContactShadowRadius(isActive: isActive),
                y: isActive ? 2 : 1
            )
            .shadow(
                color: NousOSDesign.windowShadowColor(isActive: isActive, colorScheme: colorScheme),
                radius: NousOSDesign.windowShadowRadius(isActive: isActive),
                y: NousOSDesign.windowShadowY(isActive: isActive)
            )
    }
}

extension View {
    func nousOSGlass<S: InsettableShape>(
        in shape: S,
        style: NousOSGlassStyle = .regular,
        interactive: Bool = false,
        showsRim: Bool = true,
        rimOpacity: Double = 1.0,
        rimWidth: CGFloat = 0.75
    ) -> some View {
        modifier(
            NousOSGlassModifier(
                shape: shape,
                style: style,
                interactive: interactive,
                showsRim: showsRim,
                rimOpacity: rimOpacity,
                rimWidth: rimWidth
            )
        )
    }

    func nousOSWindowChrome(
        isActive: Bool,
        cornerRadius: CGFloat = NousOSDesign.windowCornerRadius
    ) -> some View {
        modifier(NousOSWindowChromeModifier(isActive: isActive, cornerRadius: cornerRadius))
    }
}

// MARK: - Pure-Circle Glass Button

/// Standard SF Symbol label rendered inside `NousOSCircleButton`.
struct NousOSCircleSymbolContent: View {
    let systemImage: String
    let symbolSize: CGFloat
    let symbolWeight: Font.Weight
    let isActive: Bool
    let tint: Color?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: symbolSize, weight: symbolWeight))
            .foregroundStyle(
                isActive
                    ? Color.white
                    : NousOSDesign.primaryForeground(colorScheme: colorScheme)
            )
    }
}

/// Pure-circle Liquid Glass control with tactile spring press, hover illumination, and accessibility support.
struct NousOSCircleButton<Content: View>: View {
    let label: String
    let help: String
    var size: CGFloat = NousOSDesign.circleButtonRegular
    var isActive: Bool = false
    var tint: Color? = nil
    var glassStyle: NousOSGlassStyle? = nil
    let action: () -> Void
    let content: Content

    init(
        label: String,
        help: String? = nil,
        size: CGFloat = NousOSDesign.circleButtonRegular,
        isActive: Bool = false,
        tint: Color? = nil,
        glassStyle: NousOSGlassStyle? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.label = label
        self.help = help ?? label
        self.size = size
        self.isActive = isActive
        self.tint = tint
        self.glassStyle = glassStyle
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            content
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(
            NousOSCircleButtonStyle(
                isActive: isActive,
                tint: tint,
                glassStyle: glassStyle
            )
        )
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .help(help)
    }
}

extension NousOSCircleButton where Content == NousOSCircleSymbolContent {
    init(
        _ systemImage: String,
        label: String,
        help: String? = nil,
        size: CGFloat = NousOSDesign.circleButtonRegular,
        symbolSize: CGFloat? = nil,
        symbolWeight: Font.Weight = .medium,
        isActive: Bool = false,
        tint: Color? = nil,
        glassStyle: NousOSGlassStyle? = nil,
        action: @escaping () -> Void
    ) {
        let resolvedSymbolSize = symbolSize ?? max(11, (size * 0.42).rounded())
        self.init(
            label: label,
            help: help,
            size: size,
            isActive: isActive,
            tint: tint,
            glassStyle: glassStyle,
            action: action
        ) {
            NousOSCircleSymbolContent(
                systemImage: systemImage,
                symbolSize: resolvedSymbolSize,
                symbolWeight: symbolWeight,
                isActive: isActive,
                tint: tint
            )
        }
    }
}

private struct NousOSCircleButtonStyle: ButtonStyle {
    let isActive: Bool
    let tint: Color?
    let glassStyle: NousOSGlassStyle?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    private var resolvedStyle: NousOSGlassStyle {
        if let glassStyle { return glassStyle }
        if isActive {
            let activeColor = tint ?? Color.accentColor
            return .tinted(activeColor.opacity(colorScheme == .dark ? 0.54 : 0.88))
        }
        if let tint {
            return .tinted(tint.opacity(colorScheme == .dark ? 0.24 : 0.16))
        }
        return .regular
    }

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1 }
            if configuration.isPressed { return 0.90 }
            if isHovered { return 1.045 }
            return 1.0
        }()

        let rimEmphasis: Double = isActive ? 1.32 : (isHovered ? 1.15 : 0.88)

        configuration.label
            .foregroundStyle(
                isActive
                    ? Color.white
                    : NousOSDesign.primaryForeground(colorScheme: colorScheme)
            )
            .nousOSGlass(
                in: Circle(),
                style: resolvedStyle,
                interactive: isEnabled,
                showsRim: true,
                rimOpacity: rimEmphasis,
                rimWidth: isActive ? 1.0 : 0.75
            )
            .overlay {
                if isHovered && isEnabled && !reduceTransparency {
                    Circle()
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.16))
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? (isHovered ? 0.28 : 0.18) : (isHovered ? 0.14 : 0.08)),
                radius: isHovered ? 10 : 6,
                y: isHovered ? 4 : 2
            )
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(scale)
            .onHover { isHovered = $0 }
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
            .animation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion), value: isActive)
    }
}

// MARK: - Pure-Capsule Glass Pill & Button Style

/// Pure-capsule Liquid Glass bar or floating pill (used for top bar clusters, Dock, badges, and floating toolbars).
struct NousOSCapsulePill<Content: View>: View {
    var style: NousOSGlassStyle = .regular
    var interactive: Bool = false
    var showsRim: Bool = true
    var horizontalPadding: CGFloat = 14
    var verticalPadding: CGFloat = 6
    var height: CGFloat? = nil
    var shadowRadius: CGFloat = 14
    let content: Content

    @Environment(\.colorScheme) private var colorScheme

    init(
        style: NousOSGlassStyle = .regular,
        interactive: Bool = false,
        showsRim: Bool = true,
        horizontalPadding: CGFloat = 14,
        verticalPadding: CGFloat = 6,
        height: CGFloat? = nil,
        shadowRadius: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) {
        self.style = style
        self.interactive = interactive
        self.showsRim = showsRim
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.height = height
        self.shadowRadius = shadowRadius
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, height == nil ? verticalPadding : 0)
            .frame(height: height)
            .nousOSGlass(
                in: Capsule(),
                style: style,
                interactive: interactive,
                showsRim: showsRim
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.14),
                radius: shadowRadius,
                y: shadowRadius > 0 ? max(2, shadowRadius * 0.4) : 0
            )
    }
}

/// Interactive capsule button style matching Nous OS Liquid Glass pills.
struct NousOSCapsuleButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color? = nil
    var height: CGFloat = NousOSDesign.pillHeightRegular
    var horizontalPadding: CGFloat = 16

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1 }
            if configuration.isPressed { return 0.95 }
            if isHovered { return 1.02 }
            return 1.0
        }()

        Group {
            if prominent {
                let fillColor = tint ?? Color.accentColor
                configuration.label
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, horizontalPadding)
                    .frame(height: height)
                    .background {
                        Capsule()
                            .fill(fillColor)
                            .overlay {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white.opacity(isHovered ? 0.28 : 0.20),
                                                Color.clear,
                                                Color.black.opacity(0.14)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .allowsHitTesting(false)
                            }
                    }
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.16)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                            .allowsHitTesting(false)
                    }
                    .contentShape(Capsule())
                    .shadow(
                        color: fillColor.opacity(colorScheme == .dark ? 0.38 : 0.26),
                        radius: isHovered ? 12 : 8,
                        y: isHovered ? 4 : 2
                    )
            } else {
                let style: NousOSGlassStyle = tint.map { .tinted($0.opacity(0.24)) } ?? .regular
                configuration.label
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(NousOSDesign.primaryForeground(colorScheme: colorScheme))
                    .padding(.horizontal, horizontalPadding)
                    .frame(height: height)
                    .nousOSGlass(
                        in: Capsule(),
                        style: style,
                        interactive: isEnabled,
                        showsRim: true,
                        rimOpacity: isHovered ? 1.15 : 0.9
                    )
            }
        }
        .opacity(isEnabled ? 1 : 0.45)
        .scaleEffect(scale)
        .onHover { isHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: configuration.isPressed)
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
    }
}

// MARK: - Pure-Circle Window Traffic Dots

enum NousOSTrafficDotKind: String, CaseIterable, Identifiable, Sendable {
    case close
    case minimize
    case maximize

    var id: String { rawValue }

    var fillColor: Color {
        switch self {
        case .close: Color(red: 1.0, green: 0.373, blue: 0.337)
        case .minimize: Color(red: 0.996, green: 0.737, blue: 0.180)
        case .maximize: Color(red: 0.157, green: 0.784, blue: 0.251)
        }
    }

    var strokeColor: Color {
        switch self {
        case .close: Color(red: 0.855, green: 0.243, blue: 0.212)
        case .minimize: Color(red: 0.835, green: 0.592, blue: 0.114)
        case .maximize: Color(red: 0.102, green: 0.624, blue: 0.184)
        }
    }

    var symbolColor: Color {
        switch self {
        case .close: Color(red: 0.36, green: 0.04, blue: 0.03)
        case .minimize: Color(red: 0.42, green: 0.25, blue: 0.0)
        case .maximize: Color(red: 0.03, green: 0.29, blue: 0.06)
        }
    }

    func symbolName(isMaximized: Bool) -> String {
        switch self {
        case .close: "xmark"
        case .minimize: "minus"
        case .maximize: isMaximized ? "arrow.down.right.and.arrow.up.left" : "plus"
        }
    }

    func accessibilityLabel(isMaximized: Bool) -> String {
        switch self {
        case .close: L10n.string("Close Window")
        case .minimize: L10n.string("Minimize")
        case .maximize: L10n.string(isMaximized ? "Restore Window" : "Maximize Window")
        }
    }
}

/// Pure-circle macOS window control dot (close, minimize, maximize) with hover glyph reveal and spring press.
struct NousOSTrafficDot: View {
    let kind: NousOSTrafficDotKind
    var isWindowActive: Bool = true
    var isGroupHovered: Bool = false
    var isMaximized: Bool = false
    var size: CGFloat = NousOSDesign.trafficDotSize
    var isEnabled: Bool = true
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSelfHovered = false

    private var showsColor: Bool {
        isEnabled && (isWindowActive || isGroupHovered || isSelfHovered)
    }

    private var showsSymbol: Bool {
        isEnabled && (isGroupHovered || isSelfHovered)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        showsColor
                            ? kind.fillColor
                            : (colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14))
                    )

                if showsColor {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                        .allowsHitTesting(false)
                }

                Circle()
                    .strokeBorder(
                        showsColor
                            ? kind.strokeColor.opacity(0.75)
                            : (colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.10)),
                        lineWidth: 0.6
                    )

                if showsSymbol {
                    Image(systemName: kind.symbolName(isMaximized: isMaximized))
                        .font(.system(size: max(6.5, size * 0.56), weight: .bold))
                        .foregroundStyle(kind.symbolColor.opacity(0.85))
                        .transition(.opacity.combined(with: .scale(scale: 0.72)))
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(NousOSTrafficDotButtonStyle())
        .disabled(!isEnabled)
        .onHover { isSelfHovered = $0 }
        .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: showsSymbol)
        .animation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion), value: showsColor)
        .accessibilityLabel(kind.accessibilityLabel(isMaximized: isMaximized))
        .help(kind.accessibilityLabel(isMaximized: isMaximized))
    }
}

private struct NousOSTrafficDotButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.10 : 0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1.0)
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Grouped pure-circle close / minimize / maximize controls with unified macOS group hover.
struct NousOSTrafficLights: View {
    var isWindowActive: Bool = true
    var isMaximized: Bool = false
    var dotSize: CGFloat = NousOSDesign.trafficDotSize
    var spacing: CGFloat = NousOSDesign.trafficDotSpacing
    var canMinimize: Bool = true
    var canMaximize: Bool = true
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onMaximize: () -> Void

    @State private var isGroupHovered = false

    var body: some View {
        HStack(spacing: spacing) {
            NousOSTrafficDot(
                kind: .close,
                isWindowActive: isWindowActive,
                isGroupHovered: isGroupHovered,
                size: dotSize,
                action: onClose
            )
            NousOSTrafficDot(
                kind: .minimize,
                isWindowActive: isWindowActive,
                isGroupHovered: isGroupHovered,
                size: dotSize,
                isEnabled: canMinimize,
                action: onMinimize
            )
            NousOSTrafficDot(
                kind: .maximize,
                isWindowActive: isWindowActive,
                isGroupHovered: isGroupHovered,
                isMaximized: isMaximized,
                size: dotSize,
                isEnabled: canMaximize,
                action: onMaximize
            )
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { isGroupHovered = $0 }
    }
}
