import AppKit
import AVFoundation
import ImageIO
import SwiftUI

// MARK: - SwiftUI Color Bridge

extension NousOSRGB {
    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension NousOSDynamicWallpaper {
    var accentColors: [Color] {
        accentRGBs.map(\.color)
    }
}

// MARK: - Async Wallpaper Image & Poster Cache

/// Caches decoded static wallpapers and video poster frames so switching wallpapers
/// or scrolling the Settings gallery stays instantaneous without re-decoding on the main thread.
@MainActor
final class NousOSWallpaperImageCache {
    static let shared = NousOSWallpaperImageCache()

    private let fullImageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 8
        cache.totalCostLimit = 160 * 1024 * 1024
        return cache
    }()

    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    private init() {}

    func cachedImage(for url: URL, maxPixelSize: CGFloat?) -> NSImage? {
        let key = cacheKey(for: url, kind: "img", maxPixelSize: maxPixelSize)
        return cache(for: maxPixelSize).object(forKey: key)
    }

    func cachedVideoPoster(for url: URL, maxPixelSize: CGFloat = 560) -> NSImage? {
        let key = cacheKey(for: url, kind: "vid", maxPixelSize: maxPixelSize)
        return thumbnailCache.object(forKey: key)
    }

    func loadImage(from url: URL, maxPixelSize: CGFloat? = 5120) async -> NSImage? {
        let key = cacheKey(for: url, kind: "img", maxPixelSize: maxPixelSize)
        let targetCache = cache(for: maxPixelSize)
        if let cached = targetCache.object(forKey: key) {
            return cached
        }

        let decoded: CGImage? = await Task.detached(priority: .userInitiated) {
            Self.decodeCGImage(at: url, maxPixelSize: maxPixelSize)
        }.value

        guard !Task.isCancelled, let cgImage = decoded else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let cost = max(1, cgImage.bytesPerRow * cgImage.height)
        targetCache.setObject(image, forKey: key, cost: cost)
        return image
    }

    func loadVideoPoster(from url: URL, maxPixelSize: CGFloat = 560) async -> NSImage? {
        let key = cacheKey(for: url, kind: "vid", maxPixelSize: maxPixelSize)
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }

        let decoded: CGImage? = await Self.extractVideoPoster(at: url, maxPixelSize: maxPixelSize)
        guard !Task.isCancelled, let cgImage = decoded else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        let cost = max(1, cgImage.bytesPerRow * cgImage.height)
        thumbnailCache.setObject(image, forKey: key, cost: cost)
        return image
    }

    func removeAll() {
        fullImageCache.removeAllObjects()
        thumbnailCache.removeAllObjects()
    }

    private func cache(for maxPixelSize: CGFloat?) -> NSCache<NSString, NSImage> {
        if let maxPixelSize, maxPixelSize <= 960 {
            return thumbnailCache
        }
        return fullImageCache
    }

    private func cacheKey(for url: URL, kind: String, maxPixelSize: CGFloat?) -> NSString {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = Int((values?.contentModificationDate?.timeIntervalSince1970 ?? 0).rounded())
        let size = values?.fileSize ?? 0
        let pixelBucket = maxPixelSize.map { Int($0.rounded()) } ?? 0
        return "\(kind)|\(url.standardizedFileURL.path)|\(stamp)|\(size)|\(pixelBucket)" as NSString
    }

    private nonisolated static func decodeCGImage(at url: URL, maxPixelSize: CGFloat?) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        if let maxPixelSize, maxPixelSize > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize.rounded())
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return thumbnail
            }
        }

        let fullOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary)
    }

    private nonisolated static func extractVideoPoster(at url: URL, maxPixelSize: CGFloat) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity

        let probeTime = CMTime(seconds: 0.4, preferredTimescale: 600)
        if let result = try? await generator.image(at: probeTime) {
            return result.image
        }
        if let fallback = try? await generator.image(at: .zero) {
            return fallback.image
        }
        return nil
    }
}

// MARK: - Main Desktop Wallpaper View

/// Renders the Nous OS desktop wallpaper: built-in 60fps Liquid Glass dynamic presets,
/// user-imported static images, or muted looping video wallpapers, with blur and dimming controls.
struct NousOSWallpaperView: View {
    let config: NousOSWallpaperConfig
    var isPreview: Bool = false
    var library: NousOSWallpaperLibrary = .shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var shouldAnimate: Bool {
        config.isAnimated && !reduceMotion
    }

    private var effectiveBlur: CGFloat {
        let raw = CGFloat(config.clampedBlurRadius)
        return isPreview ? raw * 0.45 : raw
    }

    private var effectiveDim: Double {
        config.clampedDimAmount
    }

    var body: some View {
        GeometryReader { geometry in
            let blurScale: CGFloat = effectiveBlur > 0.01
                ? 1.0 + min(0.08, effectiveBlur / 280.0)
                : 1.0

            ZStack {
                wallpaperLayer
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(blurScale)
                    .blur(radius: effectiveBlur, opaque: true)

                if effectiveDim > 0.001 {
                    Color.black
                        .opacity(effectiveDim)
                        .allowsHitTesting(false)
                }

                // Ultra-subtle edge contrast veil so Top Bar and Dock stay crisp on bright wallpapers.
                if !isPreview {
                    edgeLegibilityVeil
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var wallpaperLayer: some View {
        switch config.source {
        case .dynamic(let preset):
            NousOSDynamicWallpaperView(
                preset: preset,
                shouldAnimate: shouldAnimate,
                isPreview: isPreview,
                isThumbnail: false
            )
        case .customImage(let filename):
            NousOSCustomImageWallpaperView(
                filename: filename,
                fillMode: config.fillMode,
                isPreview: isPreview,
                library: library
            )
        case .customVideo(let filename):
            if let fileURL = library.existingFileURL(for: filename) {
                NousOSVideoWallpaperView(
                    url: fileURL,
                    fillMode: config.fillMode,
                    isPaused: !shouldAnimate
                )
            } else {
                NousOSDynamicWallpaperView(
                    preset: .liquidAurora,
                    shouldAnimate: shouldAnimate,
                    isPreview: isPreview,
                    isThumbnail: false
                )
            }
        }
    }

    private var edgeLegibilityVeil: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [
                    Color.black.opacity(colorScheme == .dark ? 0.22 : 0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 88)

            Spacer(minLength: 0)

            LinearGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(colorScheme == .dark ? 0.24 : 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
        }
    }
}

// MARK: - Dynamic Procedural Liquid Glass Wallpaper

struct NousOSDynamicWallpaperView: View {
    let preset: NousOSDynamicWallpaper
    var shouldAnimate: Bool = true
    var isPreview: Bool = false
    var isThumbnail: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var usesDarkPalette: Bool {
        switch preset.harmony {
        case .light: false
        case .dark, .adaptive: colorScheme == .dark
        }
    }

    var body: some View {
        if isThumbnail {
            renderedFrame(phase: 0)
        } else {
            TimelineView(.animation(minimumInterval: isPreview ? (1.0 / 30.0) : nil, paused: !shouldAnimate)) { context in
                let phase = shouldAnimate
                    ? normalizedPhase(from: context.date, speed: preset.animationSpeed)
                    : 0.0
                renderedFrame(phase: phase)
            }
        }
    }

    @ViewBuilder
    private func renderedFrame(phase: Double) -> some View {
        let isDark = usesDarkPalette
        let palette = preset.meshPalette(isDark: isDark).map(\.color)
        let background = preset.baseBackgroundRGB(isDark: isDark).color
        let points = Self.meshPoints(for: preset, phase: phase)

        ZStack {
            MeshGradient(
                width: 4,
                height: 4,
                points: points,
                colors: palette,
                background: background,
                smoothsColors: true,
                colorSpace: .perceptual
            )

            if !isThumbnail {
                NousOSLiquidCausticsCanvas(
                    preset: preset,
                    phase: phase,
                    isDark: isDark
                )
                .allowsHitTesting(false)
            }
        }
    }

    /// Wraps epoch time in `Double` before applying trig so `Float` mesh coordinates never lose precision.
    private func normalizedPhase(from date: Date, speed: Double) -> Double {
        let period = Double.pi * 2.0 * 120.0
        let raw = date.timeIntervalSinceReferenceDate * speed
        return raw.truncatingRemainder(dividingBy: period)
    }

    /// Computes 16 organic 4x4 mesh control points. Corners stay pinned and boundary vertices
    /// glide strictly along edges so the wallpaper never pulls away from screen borders or folds.
    private static func meshPoints(for preset: NousOSDynamicWallpaper, phase: Double) -> [SIMD2<Float>] {
        // Golden hero offset ensures phase == 0 already looks sculpted and balanced when static/reduced-motion.
        let t = phase + 1.35

        func s(_ mult: Double, _ offset: Double) -> Float {
            Float(sin(t * mult + offset))
        }
        func c(_ mult: Double, _ offset: Double) -> Float {
            Float(cos(t * mult + offset))
        }

        let topA: Float
        let topB: Float
        let botA: Float
        let botB: Float
        let leftA: Float
        let leftB: Float
        let rightA: Float
        let rightB: Float

        let p11: SIMD2<Float>
        let p21: SIMD2<Float>
        let p12: SIMD2<Float>
        let p22: SIMD2<Float>

        switch preset {
        case .liquidAurora:
            topA = 0.33 + 0.09 * s(0.70, 0.2)
            topB = 0.67 + 0.08 * c(0.60, 1.1)
            botA = 0.32 + 0.08 * c(0.65, 2.0)
            botB = 0.68 + 0.09 * s(0.55, 0.7)
            leftA = 0.34 + 0.08 * s(0.50, 0.9)
            leftB = 0.66 + 0.07 * c(0.62, 1.8)
            rightA = 0.33 + 0.09 * c(0.58, 0.4)
            rightB = 0.67 + 0.08 * s(0.48, 2.5)

            p11 = SIMD2(0.32 + 0.12 * s(0.85, 0.3), 0.33 + 0.09 * c(0.72, 1.2))
            p21 = SIMD2(0.68 + 0.11 * c(0.78, 0.8), 0.35 + 0.10 * s(0.66, 2.1))
            p12 = SIMD2(0.34 + 0.11 * c(0.74, 1.7), 0.66 + 0.09 * s(0.82, 0.5))
            p22 = SIMD2(0.66 + 0.12 * s(0.68, 2.4), 0.65 + 0.10 * c(0.76, 1.4))

        case .prismaticGlass:
            topA = 0.34 + 0.08 * c(0.80, 0.0)
            topB = 0.66 + 0.08 * s(0.75, 1.3)
            botA = 0.34 + 0.08 * s(0.72, 2.2)
            botB = 0.66 + 0.08 * c(0.78, 0.5)
            leftA = 0.33 + 0.09 * s(0.70, 1.5)
            leftB = 0.67 + 0.09 * c(0.68, 0.3)
            rightA = 0.33 + 0.09 * c(0.74, 2.6)
            rightB = 0.67 + 0.09 * s(0.71, 1.1)

            p11 = SIMD2(0.34 + 0.11 * c(0.95, 0.2), 0.34 + 0.11 * s(0.95, 0.2))
            p21 = SIMD2(0.66 + 0.11 * s(0.90, 1.6), 0.34 + 0.11 * c(0.90, 1.6))
            p12 = SIMD2(0.34 + 0.11 * s(0.88, 3.1), 0.66 + 0.11 * c(0.88, 3.1))
            p22 = SIMD2(0.66 + 0.11 * c(0.92, 4.4), 0.66 + 0.11 * s(0.92, 4.4))

        case .deepNebula:
            topA = 0.33 + 0.07 * s(0.55, 0.6)
            topB = 0.67 + 0.07 * c(0.52, 2.1)
            botA = 0.33 + 0.07 * c(0.48, 1.4)
            botB = 0.67 + 0.07 * s(0.58, 3.0)
            leftA = 0.34 + 0.08 * c(0.50, 0.8)
            leftB = 0.66 + 0.08 * s(0.54, 2.4)
            rightA = 0.34 + 0.08 * s(0.46, 1.9)
            rightB = 0.66 + 0.08 * c(0.52, 0.2)

            p11 = SIMD2(0.33 + 0.11 * s(0.62, 0.4), 0.34 + 0.11 * c(0.58, 1.7))
            p21 = SIMD2(0.67 + 0.10 * c(0.56, 2.5), 0.33 + 0.11 * s(0.64, 0.9))
            p12 = SIMD2(0.34 + 0.10 * c(0.60, 3.6), 0.67 + 0.10 * s(0.54, 2.2))
            p22 = SIMD2(0.66 + 0.11 * s(0.52, 1.1), 0.66 + 0.11 * c(0.62, 3.8))

        case .solarHorizon:
            topA = 0.33 + 0.06 * s(0.50, 0.5)
            topB = 0.67 + 0.06 * c(0.48, 1.8)
            botA = 0.33 + 0.08 * c(0.60, 0.9)
            botB = 0.67 + 0.08 * s(0.58, 2.3)
            leftA = 0.36 + 0.06 * s(0.45, 0.2)
            leftB = 0.64 + 0.07 * c(0.55, 1.4)
            rightA = 0.36 + 0.06 * c(0.47, 2.1)
            rightB = 0.64 + 0.07 * s(0.53, 0.6)

            p11 = SIMD2(0.34 + 0.10 * s(0.65, 0.7), 0.38 + 0.07 * c(0.52, 1.3))
            p21 = SIMD2(0.66 + 0.10 * c(0.62, 2.0), 0.39 + 0.07 * s(0.56, 0.4))
            p12 = SIMD2(0.33 + 0.11 * c(0.70, 1.1), 0.65 + 0.08 * s(0.60, 2.7))
            p22 = SIMD2(0.67 + 0.11 * s(0.68, 2.9), 0.64 + 0.08 * c(0.58, 1.6))

        case .monochromeSilk:
            topA = 0.34 + 0.07 * s(0.52, 0.0)
            topB = 0.66 + 0.07 * s(0.52, 1.2)
            botA = 0.34 + 0.07 * c(0.52, 0.8)
            botB = 0.66 + 0.07 * c(0.52, 2.0)
            leftA = 0.33 + 0.07 * s(0.48, 0.6)
            leftB = 0.67 + 0.07 * s(0.48, 1.9)
            rightA = 0.33 + 0.07 * c(0.48, 1.1)
            rightB = 0.67 + 0.07 * c(0.48, 2.4)

            p11 = SIMD2(0.34 + 0.10 * s(0.60, 0.3), 0.34 + 0.09 * s(0.55, 1.1))
            p21 = SIMD2(0.66 + 0.10 * s(0.60, 1.5), 0.34 + 0.09 * c(0.55, 0.5))
            p12 = SIMD2(0.34 + 0.10 * c(0.58, 2.1), 0.66 + 0.09 * s(0.62, 1.8))
            p22 = SIMD2(0.66 + 0.10 * c(0.58, 3.2), 0.66 + 0.09 * c(0.62, 2.6))
        }

        return [
            SIMD2(0.0, 0.0), SIMD2(topA, 0.0), SIMD2(topB, 0.0), SIMD2(1.0, 0.0),
            SIMD2(0.0, leftA), p11, p21, SIMD2(1.0, rightA),
            SIMD2(0.0, leftB), p12, p22, SIMD2(1.0, rightB),
            SIMD2(0.0, 1.0), SIMD2(botA, 1.0), SIMD2(botB, 1.0), SIMD2(1.0, 1.0)
        ]
    }
}

/// Renders translucent drifting Liquid Glass optical caustics and soft atmospheric blooms over the MeshGradient.
private struct NousOSLiquidCausticsCanvas: View {
    let preset: NousOSDynamicWallpaper
    let phase: Double
    let isDark: Bool

    var body: some View {
        let colors = preset.causticRGBs(isDark: isDark).map(\.color)

        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 1, h > 1 else { return }

            let t = phase + 1.35
            context.blendMode = isDark ? .plusLighter : .screen

            let specs: [(cx: Double, cy: Double, rx: Double, ry: Double, angle: Double, opacity: Double, colorIndex: Int)] = [
                (
                    cx: 0.30 + 0.16 * sin(t * 0.52 + 0.4),
                    cy: 0.34 + 0.14 * cos(t * 0.46 + 1.1),
                    rx: 0.48,
                    ry: 0.28,
                    angle: 0.35 * sin(t * 0.32),
                    opacity: isDark ? 0.18 : 0.34,
                    colorIndex: 0
                ),
                (
                    cx: 0.72 + 0.15 * cos(t * 0.44 + 2.0),
                    cy: 0.60 + 0.16 * sin(t * 0.50 + 0.7),
                    rx: 0.52,
                    ry: 0.30,
                    angle: -0.40 * cos(t * 0.28 + 0.8),
                    opacity: isDark ? 0.16 : 0.30,
                    colorIndex: 1
                ),
                (
                    cx: 0.50 + 0.18 * sin(t * 0.38 + 2.9),
                    cy: 0.48 + 0.15 * cos(t * 0.42 + 1.8),
                    rx: 0.42,
                    ry: 0.24,
                    angle: 0.55 * sin(t * 0.24 + 1.6),
                    opacity: isDark ? 0.13 : 0.26,
                    colorIndex: 2
                )
            ]

            for spec in specs {
                let tint = colors[spec.colorIndex % colors.count]
                let center = CGPoint(x: w * spec.cx, y: h * spec.cy)
                let radiusX = w * spec.rx
                let radiusY = h * spec.ry

                context.drawLayer { layer in
                    layer.translateBy(x: center.x, y: center.y)
                    layer.rotate(by: .radians(spec.angle))
                    layer.scaleBy(x: 1.0, y: max(0.25, radiusY / max(1, radiusX)))

                    let rect = CGRect(x: -radiusX, y: -radiusX, width: radiusX * 2, height: radiusX * 2)
                    let gradient = Gradient(stops: [
                        .init(color: tint.opacity(spec.opacity), location: 0.0),
                        .init(color: tint.opacity(spec.opacity * 0.42), location: 0.42),
                        .init(color: tint.opacity(0.0), location: 1.0)
                    ])
                    layer.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: radiusX)
                    )
                }
            }

            // Delicate twinkling starlight dust for Deep Nebula in dark mode.
            if preset == .deepNebula && isDark {
                for index in 0..<24 {
                    let seed = Double(index) * 1.61803398875
                    let x = ((sin(seed * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1.0) + 1.0)
                        .truncatingRemainder(dividingBy: 1.0) * w
                    let y = ((sin(seed * 78.233) * 19341.1234).truncatingRemainder(dividingBy: 1.0) + 1.0)
                        .truncatingRemainder(dividingBy: 1.0) * h
                    let pulse = 0.5 + 0.5 * sin(t * (0.9 + Double(index % 5) * 0.25) + seed * 4.0)
                    let radius = 0.8 + Double(index % 3) * 0.55
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color.white.opacity(0.06 + 0.20 * pulse))
                    )
                }
            }
        }
    }
}

// MARK: - Custom Static Image Wallpaper View

private struct NousOSCustomImageWallpaperView: View {
    let filename: String
    let fillMode: NousOSWallpaperFillMode
    let isPreview: Bool
    let library: NousOSWallpaperLibrary

    @State private var loadedImage: NSImage?
    @State private var loadedURL: URL?

    private var fileURL: URL? {
        library.existingFileURL(for: filename)
    }

    private var maxPixelSize: CGFloat {
        isPreview ? 960 : 5120
    }

    private var displayedImage: NSImage? {
        guard let url = fileURL else { return nil }
        if loadedURL == url, let loadedImage {
            return loadedImage
        }
        return NousOSWallpaperImageCache.shared.cachedImage(for: url, maxPixelSize: maxPixelSize)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.05)

                if let image = displayedImage {
                    switch fillMode {
                    case .fill:
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    case .fit:
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                } else if fileURL == nil {
                    NousOSDynamicWallpaperView(
                        preset: .liquidAurora,
                        shouldAnimate: false,
                        isPreview: isPreview,
                        isThumbnail: false
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .task(id: "\(filename)|\(isPreview)") {
            guard let url = fileURL else {
                loadedImage = nil
                loadedURL = nil
                return
            }
            if let cached = NousOSWallpaperImageCache.shared.cachedImage(for: url, maxPixelSize: maxPixelSize) {
                loadedImage = cached
                loadedURL = url
                return
            }
            let image = await NousOSWallpaperImageCache.shared.loadImage(from: url, maxPixelSize: maxPixelSize)
            guard !Task.isCancelled else { return }
            loadedImage = image
            loadedURL = url
        }
    }
}

// MARK: - Custom Looping Muted Video Wallpaper View

private struct NousOSVideoWallpaperView: NSViewRepresentable {
    let url: URL
    let fillMode: NousOSWallpaperFillMode
    let isPaused: Bool

    func makeNSView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.configure(url: url, fillMode: fillMode, isPaused: isPaused)
        return view
    }

    func updateNSView(_ nsView: PlayerHostView, context: Context) {
        nsView.configure(url: url, fillMode: fillMode, isPaused: isPaused)
    }

    static func dismantleNSView(_ nsView: PlayerHostView, coordinator: ()) {
        nsView.teardown()
    }

    @MainActor
    final class PlayerHostView: NSView {
        private let playerLayer = AVPlayerLayer()
        private var queuePlayer: AVQueuePlayer?
        private var playerLooper: AVPlayerLooper?
        private var currentURL: URL?
        private var isPaused = false

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor(white: 0.05, alpha: 1).cgColor
            playerLayer.backgroundColor = NSColor(white: 0.05, alpha: 1).cgColor
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override var mouseDownCanMoveWindow: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                queuePlayer?.pause()
            } else {
                updatePlaybackState()
            }
        }

        func configure(url: URL, fillMode: NousOSWallpaperFillMode, isPaused: Bool) {
            let targetGravity: AVLayerVideoGravity = (fillMode == .fill) ? .resizeAspectFill : .resizeAspect
            if playerLayer.videoGravity != targetGravity {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                playerLayer.videoGravity = targetGravity
                CATransaction.commit()
            }

            if currentURL != url {
                teardown()
                currentURL = url

                let asset = AVURLAsset(url: url)
                let templateItem = AVPlayerItem(asset: asset)
                let player = AVQueuePlayer()
                player.isMuted = true
                player.volume = 0
                player.actionAtItemEnd = .none
                player.preventsDisplaySleepDuringVideoPlayback = false

                let looper = AVPlayerLooper(player: player, templateItem: templateItem)
                playerLayer.player = player
                queuePlayer = player
                playerLooper = looper

                if isPaused {
                    player.seek(to: .zero)
                }
            }

            self.isPaused = isPaused
            updatePlaybackState()
        }

        private func updatePlaybackState() {
            guard let player = queuePlayer else { return }
            player.isMuted = true
            player.volume = 0
            if isPaused || window == nil {
                player.pause()
            } else {
                player.play()
            }
        }

        func teardown() {
            playerLooper?.disableLooping()
            playerLooper = nil
            queuePlayer?.pause()
            queuePlayer?.removeAllItems()
            playerLayer.player = nil
            queuePlayer = nil
            currentURL = nil
        }
    }
}

// MARK: - Settings Gallery Thumbnail Card

/// Crisp gallery preview card for dynamic presets, custom static images, and custom video wallpapers.
struct NousOSWallpaperThumbnail: View {
    let source: NousOSWallpaperSource
    var isSelected: Bool = false
    var title: String? = nil
    var cornerRadius: CGFloat = NousOSDesign.thumbnailCornerRadius
    var library: NousOSWallpaperLibrary = .shared
    var showsMediaBadge: Bool = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thumbnailImage: NSImage?
    @State private var loadedKey: String?
    @State private var isHovered = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var mediaCacheKey: String {
        switch source {
        case .dynamic(let preset): "dynamic|\(preset.rawValue)"
        case .customImage(let filename): "image|\(filename)"
        case .customVideo(let filename): "video|\(filename)"
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                thumbnailContent(size: geometry.size)

                if let title, !title.isEmpty {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(
                            colors: [Color.clear, Color.black.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(44, geometry.size.height * 0.52))
                        .overlay(alignment: .bottomLeading) {
                            Text(title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 8)
                        }
                    }
                    .allowsHitTesting(false)
                }

                // Pure-circle badges in top corners
                VStack {
                    HStack(spacing: 6) {
                        if showsMediaBadge && source.isVideo {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Color.black.opacity(0.48), in: Circle())
                                .overlay {
                                    Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                                }
                        }

                        Spacer(minLength: 0)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Color.accentColor, in: Circle())
                                .overlay {
                                    Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.75)
                                }
                                .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }
                    }
                    .padding(8)
                    Spacer(minLength: 0)
                }
                .allowsHitTesting(false)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        isSelected
                            ? AnyShapeStyle(Color.accentColor)
                            : AnyShapeStyle(
                                NousOSDesign.glassRimGradient(
                                    colorScheme: colorScheme,
                                    emphasis: isHovered ? 1.15 : 0.75
                                )
                            ),
                        lineWidth: isSelected ? 2.25 : 0.75
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? (isSelected ? 0.38 : 0.22) : (isSelected ? 0.18 : 0.10)),
                radius: isSelected ? 12 : 6,
                y: isSelected ? 4 : 2
            )
            .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
            .onHover { isHovered = $0 }
            .animation(NousOSMotion.resolved(NousOSMotion.interactive, reduceMotion: reduceMotion), value: isHovered)
            .animation(NousOSMotion.resolved(NousOSMotion.snappy, reduceMotion: reduceMotion), value: isSelected)
        }
        .task(id: mediaCacheKey) {
            await loadThumbnailIfNeeded()
        }
    }

    @ViewBuilder
    private func thumbnailContent(size: CGSize) -> some View {
        switch source {
        case .dynamic(let preset):
            NousOSDynamicWallpaperView(
                preset: preset,
                shouldAnimate: false,
                isPreview: true,
                isThumbnail: true
            )
            .frame(width: size.width, height: size.height)

        case .customImage(let filename):
            let resolved = resolvedCachedThumbnail(for: filename, isVideo: false)
            if let image = resolved {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                placeholder(symbol: "photo")
            }

        case .customVideo(let filename):
            let resolved = resolvedCachedThumbnail(for: filename, isVideo: true)
            if let image = resolved {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                placeholder(symbol: "film")
            }
        }
    }

    private func resolvedCachedThumbnail(for filename: String, isVideo: Bool) -> NSImage? {
        if loadedKey == mediaCacheKey, let thumbnailImage {
            return thumbnailImage
        }
        guard let url = library.existingFileURL(for: filename) else { return nil }
        return isVideo
            ? NousOSWallpaperImageCache.shared.cachedVideoPoster(for: url, maxPixelSize: 560)
            : NousOSWallpaperImageCache.shared.cachedImage(for: url, maxPixelSize: 560)
    }

    private func placeholder(symbol: String) -> some View {
        ZStack {
            Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06)
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.secondary)
        }
    }

    private func loadThumbnailIfNeeded() async {
        switch source {
        case .dynamic:
            thumbnailImage = nil
            loadedKey = mediaCacheKey
        case .customImage(let filename):
            guard let url = library.existingFileURL(for: filename) else {
                thumbnailImage = nil
                loadedKey = mediaCacheKey
                return
            }
            if let cached = NousOSWallpaperImageCache.shared.cachedImage(for: url, maxPixelSize: 560) {
                thumbnailImage = cached
                loadedKey = mediaCacheKey
                return
            }
            let image = await NousOSWallpaperImageCache.shared.loadImage(from: url, maxPixelSize: 560)
            guard !Task.isCancelled else { return }
            thumbnailImage = image
            loadedKey = mediaCacheKey
        case .customVideo(let filename):
            guard let url = library.existingFileURL(for: filename) else {
                thumbnailImage = nil
                loadedKey = mediaCacheKey
                return
            }
            if let cached = NousOSWallpaperImageCache.shared.cachedVideoPoster(for: url, maxPixelSize: 560) {
                thumbnailImage = cached
                loadedKey = mediaCacheKey
                return
            }
            let image = await NousOSWallpaperImageCache.shared.loadVideoPoster(from: url, maxPixelSize: 560)
            guard !Task.isCancelled else { return }
            thumbnailImage = image
            loadedKey = mediaCacheKey
        }
    }
}
