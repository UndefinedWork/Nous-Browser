import Foundation
import UniformTypeIdentifiers

// MARK: - Pure Foundation Color Representation

/// sRGB color triple for pure-Foundation wallpaper palettes (bridged to SwiftUI `Color` in the view layer).
nonisolated struct NousOSRGB: Codable, Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: UInt32, alpha: Double = 1.0) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
        self.alpha = alpha
    }
}

// MARK: - Dynamic Wallpaper Presets

/// Describes how a built-in dynamic wallpaper harmonizes with light and dark system appearances.
nonisolated enum NousOSWallpaperHarmony: String, Codable, Equatable, Hashable, Sendable {
    case dark
    case light
    case adaptive
}

/// Built-in procedural dynamic wallpapers rendered with GPU-accelerated MeshGradient + liquid refraction layers.
nonisolated enum NousOSDynamicWallpaper: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case liquidAurora
    case prismaticGlass
    case deepNebula
    case solarHorizon
    case monochromeSilk

    var id: String { rawValue }

    var displayNameKey: String {
        switch self {
        case .liquidAurora: "Liquid Aurora"
        case .prismaticGlass: "Prismatic Glass"
        case .deepNebula: "Deep Nebula"
        case .solarHorizon: "Solar Horizon"
        case .monochromeSilk: "Monochrome Silk"
        }
    }

    var displayName: String {
        L10n.string(displayNameKey)
    }

    var subtitleKey: String {
        switch self {
        case .liquidAurora: "Glacial emerald & midnight cyan"
        case .prismaticGlass: "Iridescent crystal refraction"
        case .deepNebula: "Cosmic ultraviolet & velvet indigo"
        case .solarHorizon: "Golden dusk & twilight amber"
        case .monochromeSilk: "Sculpted liquid titanium & mist"
        }
    }

    var subtitle: String {
        L10n.string(subtitleKey)
    }

    var harmony: NousOSWallpaperHarmony {
        switch self {
        case .liquidAurora: .dark
        case .prismaticGlass: .adaptive
        case .deepNebula: .dark
        case .solarHorizon: .adaptive
        case .monochromeSilk: .adaptive
        }
    }

    /// Key accent colors representing this preset (usable for swatches, subtle glows, or gallery accents).
    var accentRGBs: [NousOSRGB] {
        switch self {
        case .liquidAurora:
            [NousOSRGB(hex: 0x2AD4A5), NousOSRGB(hex: 0x0FA3B1), NousOSRGB(hex: 0x2979E8)]
        case .prismaticGlass:
            [NousOSRGB(hex: 0x5CCCF8), NousOSRGB(hex: 0xE57EC6), NousOSRGB(hex: 0x8A7AF5)]
        case .deepNebula:
            [NousOSRGB(hex: 0x7A3CE0), NousOSRGB(hex: 0xD44B8E), NousOSRGB(hex: 0x4036B8)]
        case .solarHorizon:
            [NousOSRGB(hex: 0xF6B05A), NousOSRGB(hex: 0xE8764A), NousOSRGB(hex: 0x8E3668)]
        case .monochromeSilk:
            [NousOSRGB(hex: 0xC8D0DC), NousOSRGB(hex: 0x7E8796), NousOSRGB(hex: 0x3A404D)]
        }
    }

    /// Relative phase velocity (radians per second) calibrated for calm ambient desktop motion.
    var animationSpeed: Double {
        switch self {
        case .liquidAurora: 0.24
        case .prismaticGlass: 0.28
        case .deepNebula: 0.18
        case .solarHorizon: 0.20
        case .monochromeSilk: 0.16
        }
    }

    /// Deep backing color behind the 4x4 mesh so extreme blur never reveals transparent edges.
    func baseBackgroundRGB(isDark: Bool) -> NousOSRGB {
        switch (self, isDark) {
        case (.liquidAurora, true): NousOSRGB(hex: 0x040B1A)
        case (.liquidAurora, false): NousOSRGB(hex: 0xCDECF6)
        case (.prismaticGlass, true): NousOSRGB(hex: 0x0D1026)
        case (.prismaticGlass, false): NousOSRGB(hex: 0xE4EFFF)
        case (.deepNebula, true): NousOSRGB(hex: 0x060311)
        case (.deepNebula, false): NousOSRGB(hex: 0xDDD4FA)
        case (.solarHorizon, true): NousOSRGB(hex: 0x15112A)
        case (.solarHorizon, false): NousOSRGB(hex: 0xF7DFD6)
        case (.monochromeSilk, true): NousOSRGB(hex: 0x0B0C10)
        case (.monochromeSilk, false): NousOSRGB(hex: 0xE7EBF1)
        }
    }

    /// 16-color 4x4 mesh gradient palette adapted for dark and light system appearances.
    func meshPalette(isDark: Bool) -> [NousOSRGB] {
        switch (self, isDark) {
        case (.liquidAurora, true):
            return [
                NousOSRGB(hex: 0x040B1A), NousOSRGB(hex: 0x081C38), NousOSRGB(hex: 0x0C4A5E), NousOSRGB(hex: 0x06152C),
                NousOSRGB(hex: 0x071E3D), NousOSRGB(hex: 0x0FA3B1), NousOSRGB(hex: 0x2AD4A5), NousOSRGB(hex: 0x103B6A),
                NousOSRGB(hex: 0x051329), NousOSRGB(hex: 0x3EF2C8), NousOSRGB(hex: 0x2979E8), NousOSRGB(hex: 0x23205C),
                NousOSRGB(hex: 0x030814), NousOSRGB(hex: 0x08243E), NousOSRGB(hex: 0x0B1D3D), NousOSRGB(hex: 0x050918)
            ]
        case (.liquidAurora, false):
            return [
                NousOSRGB(hex: 0xD8F3F8), NousOSRGB(hex: 0xBCE8F5), NousOSRGB(hex: 0xA6ECE2), NousOSRGB(hex: 0xC7DCF8),
                NousOSRGB(hex: 0xC4EBF5), NousOSRGB(hex: 0x7EDFE6), NousOSRGB(hex: 0x8CEFD8), NousOSRGB(hex: 0xA8CEF7),
                NousOSRGB(hex: 0xDCEAF9), NousOSRGB(hex: 0x9CEBE3), NousOSRGB(hex: 0x8EC1F9), NousOSRGB(hex: 0xC5C8F7),
                NousOSRGB(hex: 0xE5F2FB), NousOSRGB(hex: 0xCBEBF4), NousOSRGB(hex: 0xC8DFF9), NousOSRGB(hex: 0xDAE4FA)
            ]

        case (.prismaticGlass, true):
            return [
                NousOSRGB(hex: 0x0E1128), NousOSRGB(hex: 0x1C2559), NousOSRGB(hex: 0x4B2B72), NousOSRGB(hex: 0x1A1738),
                NousOSRGB(hex: 0x143A6B), NousOSRGB(hex: 0x28B5E8), NousOSRGB(hex: 0xD968B3), NousOSRGB(hex: 0x473680),
                NousOSRGB(hex: 0x1D2754), NousOSRGB(hex: 0x7CE0F9), NousOSRGB(hex: 0xF39AC8), NousOSRGB(hex: 0x6E5AE6),
                NousOSRGB(hex: 0x0B0F22), NousOSRGB(hex: 0x162C52), NousOSRGB(hex: 0x3B245B), NousOSRGB(hex: 0x12142B)
            ]
        case (.prismaticGlass, false):
            return [
                NousOSRGB(hex: 0xEAF3FF), NousOSRGB(hex: 0xD9E9FF), NousOSRGB(hex: 0xF6DEF2), NousOSRGB(hex: 0xE7E4FF),
                NousOSRGB(hex: 0xCBEBFF), NousOSRGB(hex: 0x9BDDFC), NousOSRGB(hex: 0xF9B9DE), NousOSRGB(hex: 0xC9C0FD),
                NousOSRGB(hex: 0xDDF4FF), NousOSRGB(hex: 0xB7ECFA), NousOSRGB(hex: 0xFCD4CE), NousOSRGB(hex: 0xD4C9FF),
                NousOSRGB(hex: 0xEEF5FF), NousOSRGB(hex: 0xDAEBFB), NousOSRGB(hex: 0xF2E2F5), NousOSRGB(hex: 0xE8EAFF)
            ]

        case (.deepNebula, true):
            return [
                NousOSRGB(hex: 0x070414), NousOSRGB(hex: 0x170B33), NousOSRGB(hex: 0x2C1254), NousOSRGB(hex: 0x0C071F),
                NousOSRGB(hex: 0x140A30), NousOSRGB(hex: 0x5A22A6), NousOSRGB(hex: 0xA83296), NousOSRGB(hex: 0x241452),
                NousOSRGB(hex: 0x0E0824), NousOSRGB(hex: 0x4036B8), NousOSRGB(hex: 0xD44B8E), NousOSRGB(hex: 0x321A6E),
                NousOSRGB(hex: 0x05030D), NousOSRGB(hex: 0x120B2B), NousOSRGB(hex: 0x200E3D), NousOSRGB(hex: 0x070512)
            ]
        case (.deepNebula, false):
            return [
                NousOSRGB(hex: 0xE5DDFB), NousOSRGB(hex: 0xD5C8FA), NousOSRGB(hex: 0xECC9EE), NousOSRGB(hex: 0xDDD8FA),
                NousOSRGB(hex: 0xCFC4F8), NousOSRGB(hex: 0xA892F2), NousOSRGB(hex: 0xE59DD6), NousOSRGB(hex: 0xBFAEF7),
                NousOSRGB(hex: 0xDDD7FA), NousOSRGB(hex: 0x9EA6F4), NousOSRGB(hex: 0xF0AECB), NousOSRGB(hex: 0xC9B8F8),
                NousOSRGB(hex: 0xECE8FC), NousOSRGB(hex: 0xDDD4FA), NousOSRGB(hex: 0xEAD4F2), NousOSRGB(hex: 0xE4E0FB)
            ]

        case (.solarHorizon, true):
            return [
                NousOSRGB(hex: 0x11132E), NousOSRGB(hex: 0x241E4E), NousOSRGB(hex: 0x3E2359), NousOSRGB(hex: 0x191536),
                NousOSRGB(hex: 0x2D1F4D), NousOSRGB(hex: 0x8E3668), NousOSRGB(hex: 0xD9585B), NousOSRGB(hex: 0x4B2552),
                NousOSRGB(hex: 0x4A2447), NousOSRGB(hex: 0xE8764A), NousOSRGB(hex: 0xF6B05A), NousOSRGB(hex: 0xA2405F),
                NousOSRGB(hex: 0x1A1024), NousOSRGB(hex: 0x562839), NousOSRGB(hex: 0x8F4838), NousOSRGB(hex: 0x2B1528)
            ]
        case (.solarHorizon, false):
            return [
                NousOSRGB(hex: 0xDCE8FB), NousOSRGB(hex: 0xE6E2F9), NousOSRGB(hex: 0xF7DDE8), NousOSRGB(hex: 0xE3E5F8),
                NousOSRGB(hex: 0xE9DFF5), NousOSRGB(hex: 0xFBD0BE), NousOSRGB(hex: 0xFDB5A3), NousOSRGB(hex: 0xF3CDE1),
                NousOSRGB(hex: 0xF8DFD6), NousOSRGB(hex: 0xFECA96), NousOSRGB(hex: 0xFEE29B), NousOSRGB(hex: 0xFBC0B2),
                NousOSRGB(hex: 0xFCEBE3), NousOSRGB(hex: 0xFDE0C6), NousOSRGB(hex: 0xFCE6C7), NousOSRGB(hex: 0xF7DFDC)
            ]

        case (.monochromeSilk, true):
            return [
                NousOSRGB(hex: 0x0C0D10), NousOSRGB(hex: 0x181B21), NousOSRGB(hex: 0x252932), NousOSRGB(hex: 0x101217),
                NousOSRGB(hex: 0x15181E), NousOSRGB(hex: 0x383E4A), NousOSRGB(hex: 0x545B6A), NousOSRGB(hex: 0x1F232B),
                NousOSRGB(hex: 0x101216), NousOSRGB(hex: 0x2F343F), NousOSRGB(hex: 0x484F5E), NousOSRGB(hex: 0x242832),
                NousOSRGB(hex: 0x090A0D), NousOSRGB(hex: 0x15181E), NousOSRGB(hex: 0x1D2028), NousOSRGB(hex: 0x0B0C0F)
            ]
        case (.monochromeSilk, false):
            return [
                NousOSRGB(hex: 0xF3F5F8), NousOSRGB(hex: 0xE4E8EE), NousOSRGB(hex: 0xD8DEE7), NousOSRGB(hex: 0xEEF0F4),
                NousOSRGB(hex: 0xE9ECF1), NousOSRGB(hex: 0xCFD6E1), NousOSRGB(hex: 0xBCC5D3), NousOSRGB(hex: 0xE1E5EC),
                NousOSRGB(hex: 0xEEF1F5), NousOSRGB(hex: 0xD5DCE6), NousOSRGB(hex: 0xC6CFDC), NousOSRGB(hex: 0xE6EAF0),
                NousOSRGB(hex: 0xF6F7FA), NousOSRGB(hex: 0xE8ECF2), NousOSRGB(hex: 0xDDE2EA), NousOSRGB(hex: 0xF1F3F6)
            ]
        }
    }

    /// Soft liquid-glass caustic highlight hues layered over the mesh gradient.
    func causticRGBs(isDark: Bool) -> [NousOSRGB] {
        switch (self, isDark) {
        case (.liquidAurora, true):
            [NousOSRGB(hex: 0x62FFE0), NousOSRGB(hex: 0x45C4FF), NousOSRGB(hex: 0x8EA2FF)]
        case (.liquidAurora, false):
            [NousOSRGB(hex: 0xFFFFFF), NousOSRGB(hex: 0x9EF7EA), NousOSRGB(hex: 0xA8D6FF)]
        case (.prismaticGlass, true):
            [NousOSRGB(hex: 0x8EE8FF), NousOSRGB(hex: 0xFFA6DE), NousOSRGB(hex: 0xB8A6FF)]
        case (.prismaticGlass, false):
            [NousOSRGB(hex: 0xFFFFFF), NousOSRGB(hex: 0xBAE8FF), NousOSRGB(hex: 0xFFD0EC)]
        case (.deepNebula, true):
            [NousOSRGB(hex: 0xB47CFF), NousOSRGB(hex: 0xFF70B8), NousOSRGB(hex: 0x6F94FF)]
        case (.deepNebula, false):
            [NousOSRGB(hex: 0xFFFFFF), NousOSRGB(hex: 0xD6C4FF), NousOSRGB(hex: 0xFFC5E5)]
        case (.solarHorizon, true):
            [NousOSRGB(hex: 0xFFD17A), NousOSRGB(hex: 0xFF8A6B), NousOSRGB(hex: 0xE372B8)]
        case (.solarHorizon, false):
            [NousOSRGB(hex: 0xFFFDF7), NousOSRGB(hex: 0xFFE2A8), NousOSRGB(hex: 0xFFC9BA)]
        case (.monochromeSilk, true):
            [NousOSRGB(hex: 0xD6DCE8), NousOSRGB(hex: 0x96A0B2), NousOSRGB(hex: 0xB8C2D1)]
        case (.monochromeSilk, false):
            [NousOSRGB(hex: 0xFFFFFF), NousOSRGB(hex: 0xE2E8F2), NousOSRGB(hex: 0xF5F7FA)]
        }
    }
}

// MARK: - Fill Mode & Source

nonisolated enum NousOSWallpaperFillMode: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case fill
    case fit

    var id: String { rawValue }

    var displayNameKey: String {
        switch self {
        case .fill: "Fill Screen"
        case .fit: "Fit to Screen"
        }
    }

    var displayName: String {
        L10n.string(displayNameKey)
    }
}

nonisolated enum NousOSWallpaperSource: Equatable, Hashable, Sendable {
    case dynamic(NousOSDynamicWallpaper)
    case customImage(filename: String)
    case customVideo(filename: String)

    var isDynamic: Bool {
        if case .dynamic = self { return true }
        return false
    }

    var isCustomMedia: Bool {
        !isDynamic
    }

    var isVideo: Bool {
        if case .customVideo = self { return true }
        return false
    }

    var dynamicPreset: NousOSDynamicWallpaper? {
        if case .dynamic(let preset) = self { return preset }
        return nil
    }

    var customFilename: String? {
        switch self {
        case .dynamic: nil
        case .customImage(let filename), .customVideo(let filename): filename
        }
    }

    var displayName: String {
        switch self {
        case .dynamic(let preset):
            preset.displayName
        case .customImage(let filename), .customVideo(let filename):
            URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        }
    }
}

extension NousOSWallpaperSource: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
        case preset
        case filename
    }

    private enum Kind: String, Codable {
        case dynamic
        case customImage
        case customVideo
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .dynamic:
            let preset = (try? container.decode(NousOSDynamicWallpaper.self, forKey: .preset)) ?? .liquidAurora
            self = .dynamic(preset)
        case .customImage:
            let filename = try container.decode(String.self, forKey: .filename)
            self = .customImage(filename: filename)
        case .customVideo:
            let filename = try container.decode(String.self, forKey: .filename)
            self = .customVideo(filename: filename)
        }
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .dynamic(let preset):
            try container.encode(Kind.dynamic, forKey: .kind)
            try container.encode(preset, forKey: .preset)
        case .customImage(let filename):
            try container.encode(Kind.customImage, forKey: .kind)
            try container.encode(filename, forKey: .filename)
        case .customVideo(let filename):
            try container.encode(Kind.customVideo, forKey: .kind)
            try container.encode(filename, forKey: .filename)
        }
    }
}

// MARK: - Wallpaper Config

/// Persisted Nous OS desktop wallpaper configuration.
nonisolated struct NousOSWallpaperConfig: Codable, Equatable, Hashable, Sendable {
    static let dimRange: ClosedRange<Double> = 0...0.6
    static let blurRange: ClosedRange<Double> = 0...28
    static let defaultDimAmount: Double = 0.08
    static let defaultBlurRadius: Double = 0
    static let `default` = NousOSWallpaperConfig()

    var source: NousOSWallpaperSource
    var dimAmount: Double {
        didSet {
            let clamped = Self.clampDim(dimAmount)
            if clamped != dimAmount || !dimAmount.isFinite {
                dimAmount = clamped
            }
        }
    }
    var blurRadius: Double {
        didSet {
            let clamped = Self.clampBlur(blurRadius)
            if clamped != blurRadius || !blurRadius.isFinite {
                blurRadius = clamped
            }
        }
    }
    var fillMode: NousOSWallpaperFillMode
    var isAnimated: Bool

    init(
        source: NousOSWallpaperSource = .dynamic(.liquidAurora),
        dimAmount: Double = NousOSWallpaperConfig.defaultDimAmount,
        blurRadius: Double = NousOSWallpaperConfig.defaultBlurRadius,
        fillMode: NousOSWallpaperFillMode = .fill,
        isAnimated: Bool = true
    ) {
        self.source = source
        self.dimAmount = Self.clampDim(dimAmount)
        self.blurRadius = Self.clampBlur(blurRadius)
        self.fillMode = fillMode
        self.isAnimated = isAnimated
    }

    private enum CodingKeys: String, CodingKey {
        case source
        case dimAmount
        case blurRadius
        case fillMode
        case isAnimated
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.source = try container.decodeIfPresent(NousOSWallpaperSource.self, forKey: .source) ?? .dynamic(.liquidAurora)
        self.dimAmount = Self.clampDim(try container.decodeIfPresent(Double.self, forKey: .dimAmount) ?? Self.defaultDimAmount)
        self.blurRadius = Self.clampBlur(try container.decodeIfPresent(Double.self, forKey: .blurRadius) ?? Self.defaultBlurRadius)
        self.fillMode = try container.decodeIfPresent(NousOSWallpaperFillMode.self, forKey: .fillMode) ?? .fill
        self.isAnimated = try container.decodeIfPresent(Bool.self, forKey: .isAnimated) ?? true
    }

    static func clampDim(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDimAmount }
        return min(dimRange.upperBound, max(dimRange.lowerBound, value))
    }

    static func clampBlur(_ value: Double) -> Double {
        guard value.isFinite else { return defaultBlurRadius }
        return min(blurRange.upperBound, max(blurRange.lowerBound, value))
    }

    var clampedDimAmount: Double {
        Self.clampDim(dimAmount)
    }

    var clampedBlurRadius: Double {
        Self.clampBlur(blurRadius)
    }

    func clamped() -> NousOSWallpaperConfig {
        NousOSWallpaperConfig(
            source: source,
            dimAmount: clampedDimAmount,
            blurRadius: clampedBlurRadius,
            fillMode: fillMode,
            isAnimated: isAnimated
        )
    }
}

// MARK: - Wallpaper Storage Library

nonisolated enum NousOSWallpaperLibraryError: Error, Equatable, LocalizedError, Sendable {
    case unsupportedFileType
    case sourceFileMissing
    case invalidFilename
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFileType:
            L10n.string("Unsupported wallpaper format. Choose a PNG, JPEG, HEIC, WebP, MP4, or MOV file.")
        case .sourceFileMissing:
            L10n.string("The selected wallpaper file could not be found.")
        case .invalidFilename:
            L10n.string("Invalid wallpaper filename.")
        case .copyFailed(let detail):
            L10n.format("Could not import wallpaper: %@", detail)
        }
    }
}

/// Manages user-imported custom image and video wallpapers under
/// `Application Support/Nous Browser/DesktopOS/Wallpapers/`.
nonisolated struct NousOSWallpaperLibrary: Sendable {
    enum MediaKind: String, Codable, Equatable, Hashable, Sendable {
        case image
        case video
    }

    struct ImportedWallpaper: Equatable, Hashable, Identifiable, Sendable {
        let filename: String
        let kind: MediaKind
        let url: URL
        let createdAt: Date?

        var id: String { filename }

        var source: NousOSWallpaperSource {
            switch kind {
            case .image: .customImage(filename: filename)
            case .video: .customVideo(filename: filename)
            }
        }
    }

    let directory: URL

    static var defaultDirectory: URL {
        BrowserRuntimePaths.current.directory
            .appendingPathComponent("DesktopOS", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
    }

    static let shared = NousOSWallpaperLibrary()

    static func inStorageDirectory(_ storageDirectory: URL) -> NousOSWallpaperLibrary {
        NousOSWallpaperLibrary(
            directory: storageDirectory.appendingPathComponent("Wallpapers", isDirectory: true)
        )
    }

    init(directory: URL = NousOSWallpaperLibrary.defaultDirectory) {
        self.directory = directory
    }

    // MARK: Supported UTTypes for NSOpenPanel

    static let supportedImageTypes: [UTType] = {
        var types: [UTType] = [.png, .jpeg, .heic, .tiff, .webP, .bmp, .gif]
        if let heif = UTType("public.heif"), !types.contains(heif) {
            types.append(heif)
        }
        return types
    }()

    static let supportedVideoTypes: [UTType] = {
        var types: [UTType] = [.mpeg4Movie, .quickTimeMovie]
        if let m4v = UTType(filenameExtension: "m4v"), !types.contains(m4v) {
            types.append(m4v)
        }
        return types
    }()

    /// Combined image + video UTTypes suitable directly for `NSOpenPanel.allowedContentTypes`.
    static var supportedMediaTypes: [UTType] {
        supportedImageTypes + supportedVideoTypes
    }

    private static let supportedVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    private static let supportedImageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp", "gif"]

    static func mediaKind(for url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if supportedVideoExtensions.contains(ext) {
            return .video
        }
        if supportedImageExtensions.contains(ext) {
            return .image
        }

        let contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: ext)
        guard let contentType else { return nil }

        if supportedVideoTypes.contains(where: { contentType.conforms(to: $0) }) {
            return .video
        }
        if contentType.conforms(to: .image) {
            return .image
        }
        return nil
    }

    static func isSafeFilename(_ filename: String) -> Bool {
        guard !filename.isEmpty,
              filename != ".",
              filename != "..",
              !filename.contains("/"),
              !filename.contains("\\"),
              !filename.contains("\0") else {
            return false
        }
        return true
    }

    // MARK: File Lookup & Persistence

    func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func fileURL(for filename: String) -> URL? {
        guard Self.isSafeFilename(filename) else { return nil }
        let base = directory.standardizedFileURL
        let candidate = base.appendingPathComponent(filename, isDirectory: false).standardizedFileURL
        guard candidate.deletingLastPathComponent() == base else { return nil }
        return candidate
    }

    func existingFileURL(for filename: String) -> URL? {
        guard let url = fileURL(for: filename) else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return nil
        }
        return url
    }

    func existingFileURL(for source: NousOSWallpaperSource) -> URL? {
        guard let filename = source.customFilename else { return nil }
        return existingFileURL(for: filename)
    }

    /// Copies a user-selected image or video safely into the persistent Nous OS wallpaper library.
    @discardableResult
    func importWallpaper(from sourceURL: URL) throws -> NousOSWallpaperSource {
        try importWallpaperItem(from: sourceURL).source
    }

    /// Copies a user-selected image or video into the wallpaper library and returns its metadata.
    @discardableResult
    func importWallpaperItem(from sourceURL: URL) throws -> ImportedWallpaper {
        let didStartScope = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartScope { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let fm = FileManager.default
        let standardizedSource = sourceURL.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: standardizedSource.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw NousOSWallpaperLibraryError.sourceFileMissing
        }

        guard let kind = Self.mediaKind(for: standardizedSource) else {
            throw NousOSWallpaperLibraryError.unsupportedFileType
        }

        try ensureDirectoryExists()

        // If the file already lives inside our wallpaper library, reuse it without duplicating.
        let standardizedBase = directory.standardizedFileURL
        if standardizedSource.deletingLastPathComponent() == standardizedBase,
           Self.isSafeFilename(standardizedSource.lastPathComponent) {
            let createdAt = (try? standardizedSource.resourceValues(forKeys: [.creationDateKey]).creationDate)
            return ImportedWallpaper(
                filename: standardizedSource.lastPathComponent,
                kind: kind,
                url: standardizedSource,
                createdAt: createdAt
            )
        }

        let ext = sanitizedExtension(for: standardizedSource, kind: kind)
        let stem = sanitizedStem(from: standardizedSource.deletingPathExtension().lastPathComponent)
        let uniqueSuffix = String(UUID().uuidString.prefix(8)).lowercased()
        let finalFilename = "\(stem)-\(uniqueSuffix).\(ext)"

        guard let destinationURL = fileURL(for: finalFilename) else {
            throw NousOSWallpaperLibraryError.invalidFilename
        }

        let stagingURL = standardizedBase.appendingPathComponent(".import-\(UUID().uuidString).tmp", isDirectory: false)
        do {
            try fm.copyItem(at: standardizedSource, to: stagingURL)
            try fm.moveItem(at: stagingURL, to: destinationURL)
        } catch {
            try? fm.removeItem(at: stagingURL)
            throw NousOSWallpaperLibraryError.copyFailed(error.localizedDescription)
        }

        return ImportedWallpaper(
            filename: finalFilename,
            kind: kind,
            url: destinationURL,
            createdAt: Date()
        )
    }

    /// Lists all imported custom image and video wallpapers, newest first.
    func listCustomWallpapers() -> [ImportedWallpaper] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let items: [ImportedWallpaper] = urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .creationDateKey, .contentModificationDateKey])
            guard values?.isRegularFile == true,
                  let kind = Self.mediaKind(for: url),
                  Self.isSafeFilename(url.lastPathComponent) else {
                return nil
            }
            let date = values?.creationDate ?? values?.contentModificationDate
            return ImportedWallpaper(filename: url.lastPathComponent, kind: kind, url: url, createdAt: date)
        }

        return items.sorted { lhs, rhs in
            switch (lhs.createdAt, rhs.createdAt) {
            case let (l?, r?) where l != r:
                return l > r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
            }
        }
    }

    func deleteWallpaper(filename: String) throws {
        guard let url = fileURL(for: filename) else {
            throw NousOSWallpaperLibraryError.invalidFilename
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        try fm.removeItem(at: url)
    }

    func deleteWallpaper(for source: NousOSWallpaperSource) throws {
        guard let filename = source.customFilename else { return }
        try deleteWallpaper(filename: filename)
    }

    // MARK: Private Helpers

    private func sanitizedStem(from raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "-"
        }
        let collapsed = String(cleaned)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        let trimmed = String(collapsed.prefix(36))
        return trimmed.isEmpty ? "wallpaper" : trimmed
    }

    private func sanitizedExtension(for url: URL, kind: MediaKind) -> String {
        let rawExt = url.pathExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        if !rawExt.isEmpty {
            return rawExt
        }
        return kind == .video ? "mp4" : "png"
    }
}
