import CoreGraphics
import Foundation

// MARK: - Desktop Overlay

/// Active modal or full-desktop overlay layered strictly above all floating windows.
nonisolated enum NousOSOverlay: Equatable, Hashable, Sendable {
    case none
    case spotlight
    case expose
    case settings
    case windowSwitcher
}

// MARK: - Window Snap Zones

/// Magnetic edge and corner snap targets within the Nous OS desktop work area.
nonisolated enum NousOSSnapZone: String, Codable, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case leftHalf
    case rightHalf
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case maximize

    var id: String { rawValue }

    var displayNameKey: String {
        switch self {
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        case .maximize: "Fill Screen"
        }
    }

    var displayName: String {
        L10n.string(displayNameKey)
    }

    var symbolName: String {
        switch self {
        case .leftHalf: "rectangle.lefthalf.filled"
        case .rightHalf: "rectangle.righthalf.filled"
        case .topLeft: "inset.filled.topleft.rectangle"
        case .topRight: "inset.filled.topright.rectangle"
        case .bottomLeft: "inset.filled.bottomleft.rectangle"
        case .bottomRight: "inset.filled.bottomright.rectangle"
        case .maximize: "rectangle.inset.filled"
        }
    }
}

// MARK: - Persisted Window Record & Session

/// Serializable snapshot of one floating Nous OS window.
nonisolated struct NousOSWindowRecord: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var url: URL?
    var frame: CGRect
    var preMaximizedFrame: CGRect?
    var isMinimized: Bool
    var isMaximized: Bool

    init(
        id: UUID = UUID(),
        title: String = "",
        url: URL? = nil,
        frame: CGRect,
        preMaximizedFrame: CGRect? = nil,
        isMinimized: Bool = false,
        isMaximized: Bool = false
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.frame = frame
        self.preMaximizedFrame = preMaximizedFrame
        self.isMinimized = isMinimized
        self.isMaximized = isMaximized
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, url, frame, preMaximizedFrame, isMinimized, isMaximized
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = (try? container.decode(String.self, forKey: .title)) ?? ""
        url = try? container.decodeIfPresent(URL.self, forKey: .url)
        let decodedFrame = (try? container.decode(CGRect.self, forKey: .frame))
            ?? CGRect(x: 120, y: 80, width: 960, height: 640)
        frame = decodedFrame.isFiniteRect ? decodedFrame : CGRect(x: 120, y: 80, width: 960, height: 640)
        let decodedPreMax = try? container.decodeIfPresent(CGRect.self, forKey: .preMaximizedFrame)
        preMaximizedFrame = decodedPreMax.flatMap { $0.isFiniteRect ? $0 : nil }
        isMinimized = (try? container.decode(Bool.self, forKey: .isMinimized)) ?? false
        isMaximized = (try? container.decode(Bool.self, forKey: .isMaximized)) ?? false
    }
}

/// User-configurable Nous OS desktop preferences.
nonisolated struct NousOSDesktopSettings: Codable, Equatable, Sendable {
    static let dockIconSizeRange: ClosedRange<Double> = 36...64
    static let defaultDockIconSize: Double = 46

    var showsClock: Bool = true
    var edgeSnapEnabled: Bool = true
    var dockIconSize: Double = NousOSDesktopSettings.defaultDockIconSize {
        didSet {
            let clamped = Self.clampDockIconSize(dockIconSize)
            if clamped != dockIconSize || !dockIconSize.isFinite {
                dockIconSize = clamped
            }
        }
    }

    init(
        showsClock: Bool = true,
        edgeSnapEnabled: Bool = true,
        dockIconSize: Double = NousOSDesktopSettings.defaultDockIconSize
    ) {
        self.showsClock = showsClock
        self.edgeSnapEnabled = edgeSnapEnabled
        self.dockIconSize = Self.clampDockIconSize(dockIconSize)
    }

    private enum CodingKeys: String, CodingKey {
        case showsClock, edgeSnapEnabled, dockIconSize
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsClock = (try? container.decode(Bool.self, forKey: .showsClock)) ?? true
        edgeSnapEnabled = (try? container.decode(Bool.self, forKey: .edgeSnapEnabled)) ?? true
        let rawDockSize = (try? container.decode(Double.self, forKey: .dockIconSize)) ?? Self.defaultDockIconSize
        dockIconSize = Self.clampDockIconSize(rawDockSize)
    }

    static func clampDockIconSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultDockIconSize }
        return min(dockIconSizeRange.upperBound, max(dockIconSizeRange.lowerBound, value))
    }
}

/// Persisted Nous OS desktop session state (windows, z-order, wallpaper, settings).
nonisolated struct NousOSDesktopSession: Codable, Equatable, Sendable {
    var windows: [NousOSWindowRecord]
    var windowOrder: [UUID]
    var focusedWindowID: UUID?
    var wallpaper: NousOSWallpaperConfig
    var settings: NousOSDesktopSettings

    init(
        windows: [NousOSWindowRecord] = [],
        windowOrder: [UUID] = [],
        focusedWindowID: UUID? = nil,
        wallpaper: NousOSWallpaperConfig = .default,
        settings: NousOSDesktopSettings = NousOSDesktopSettings()
    ) {
        self.windows = windows
        self.windowOrder = windowOrder
        self.focusedWindowID = focusedWindowID
        self.wallpaper = wallpaper.clamped()
        self.settings = settings
    }

    private enum CodingKeys: String, CodingKey {
        case windows, windowOrder, focusedWindowID, wallpaper, settings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        windows = (try? container.decode([NousOSWindowRecord].self, forKey: .windows)) ?? []
        windowOrder = (try? container.decode([UUID].self, forKey: .windowOrder)) ?? []
        focusedWindowID = try? container.decodeIfPresent(UUID.self, forKey: .focusedWindowID)
        wallpaper = ((try? container.decode(NousOSWallpaperConfig.self, forKey: .wallpaper)) ?? .default).clamped()
        settings = (try? container.decode(NousOSDesktopSettings.self, forKey: .settings)) ?? NousOSDesktopSettings()
    }
}

// MARK: - Layout Engine

/// Pure deterministic desktop geometry engine operating in flipped desktop coordinates
/// (`y = 0` at the top edge, `y = desktopSize.height` at the bottom edge).
nonisolated enum NousOSLayoutEngine {
    static let minimumWindowSize = CGSize(width: 420, height: 320)
    static let titleBarHeight: CGFloat = 44

    /// Reserved space at the top for the floating Liquid Glass Top Bar capsule.
    static let topBarReservedHeight: CGFloat = 58
    /// Reserved space at the bottom for the floating Liquid Glass Dock capsule.
    static let dockReservedHeight: CGFloat = 94
    /// Horizontal outer margin from left/right display edges.
    static let horizontalInset: CGFloat = 14
    /// Visual gap between tiled or snapped floating windows.
    static let windowGap: CGFloat = 12
    /// Cursor distance from a work-area edge that triggers magnetic snap preview.
    static let snapEdgeThreshold: CGFloat = 24
    /// Vertical corner band along left/right edges for quarter-screen snaps.
    static let snapCornerBand: CGFloat = 110

    static func workArea(in desktopSize: CGSize, topSafeAreaInset: CGFloat = 0) -> CGRect {
        let safeTopInset = topSafeAreaInset.isFinite ? max(0, topSafeAreaInset) : 0
        let reservedTop = max(topBarReservedHeight, ceil(safeTopInset) + 20)
        guard desktopSize.width.isFinite, desktopSize.height.isFinite,
              desktopSize.width > 0, desktopSize.height > 0 else {
            return CGRect(x: horizontalInset, y: reservedTop, width: 1252, height: 648)
        }
        let side = min(horizontalInset, max(0, (desktopSize.width - minimumWindowSize.width) / 2))
        let top = min(reservedTop, max(0, desktopSize.height * 0.16))
        let bottom = min(dockReservedHeight, max(0, desktopSize.height * 0.18))
        let width = max(0, floor(desktopSize.width - side * 2))
        let height = max(0, floor(desktopSize.height - top - bottom))
        return CGRect(x: floor(side), y: floor(top), width: width, height: height)
    }

    static func defaultFrame(for index: Int, in workArea: CGRect) -> CGRect {
        let safeWork = sanitizedWorkArea(workArea)
        let targetWidth = min(1040, floor(safeWork.width * 0.72))
        let targetHeight = min(700, floor(safeWork.height * 0.84))
        let minW = min(minimumWindowSize.width, safeWork.width)
        let minH = min(minimumWindowSize.height, safeWork.height)
        let width = min(safeWork.width, max(minW, targetWidth))
        let height = min(safeWork.height, max(minH, targetHeight))

        let centeredX = safeWork.minX + floor((safeWork.width - width) / 2)
        let centeredY = safeWork.minY + floor((safeWork.height - height) / 2)

        guard index > 0 else {
            return clampedFrame(CGRect(x: centeredX, y: centeredY, width: width, height: height), in: safeWork)
        }

        let step = index % 8
        let cycle = (index / 8) % 3
        let stepOffset: CGFloat = 28
        let baseX = safeWork.minX + floor((safeWork.width - width) * 0.38) + CGFloat(cycle) * 24
        let baseY = safeWork.minY + floor((safeWork.height - height) * 0.25)
        let rawX = baseX + CGFloat(step) * stepOffset
        let rawY = baseY + CGFloat(step) * stepOffset

        return clampedFrame(CGRect(x: rawX, y: rawY, width: width, height: height), in: safeWork)
    }

    static func clampedFrame(_ frame: CGRect, in workArea: CGRect) -> CGRect {
        let safeWork = sanitizedWorkArea(workArea)
        let raw = frame.isFiniteRect ? frame : CGRect(origin: safeWork.origin, size: minimumWindowSize)

        let minW = min(minimumWindowSize.width, safeWork.width)
        let minH = min(minimumWindowSize.height, safeWork.height)
        let width = min(safeWork.width, max(minW, raw.width))
        let height = min(safeWork.height, max(minH, raw.height))

        let maxX = max(safeWork.minX, safeWork.maxX - width)
        let maxY = max(safeWork.minY, safeWork.maxY - height)
        let x = min(maxX, max(safeWork.minX, raw.origin.x))
        let y = min(maxY, max(safeWork.minY, raw.origin.y))

        return CGRect(x: floor(x), y: floor(y), width: floor(width), height: floor(height))
    }

    static func snapZone(forCursor cursor: CGPoint, in workArea: CGRect) -> NousOSSnapZone? {
        guard cursor.x.isFinite, cursor.y.isFinite else { return nil }
        let safeWork = sanitizedWorkArea(workArea)
        guard safeWork.width > 0, safeWork.height > 0 else { return nil }

        let cornerBand = min(snapCornerBand, safeWork.height * 0.28)
        let nearLeft = cursor.x <= safeWork.minX + snapEdgeThreshold
        let nearRight = cursor.x >= safeWork.maxX - snapEdgeThreshold
        let nearTopEdge = cursor.y <= safeWork.minY + snapEdgeThreshold
        let inTopBand = cursor.y <= safeWork.minY + cornerBand
        let inBottomBand = cursor.y >= safeWork.maxY - cornerBand

        if nearLeft {
            if inTopBand { return .topLeft }
            if inBottomBand { return .bottomLeft }
            return .leftHalf
        }
        if nearRight {
            if inTopBand { return .topRight }
            if inBottomBand { return .bottomRight }
            return .rightHalf
        }
        if nearTopEdge {
            return .maximize
        }
        return nil
    }

    static func frame(for zone: NousOSSnapZone, in workArea: CGRect) -> CGRect {
        let safeWork = sanitizedWorkArea(workArea)
        let gap = min(windowGap, max(0, safeWork.width * 0.02))
        let halfWidth = floor((safeWork.width - gap) / 2)
        let rightX = safeWork.minX + halfWidth + gap
        let rightWidth = max(0, safeWork.maxX - rightX)

        let vGap = min(windowGap, max(0, safeWork.height * 0.02))
        let halfHeight = floor((safeWork.height - vGap) / 2)
        let bottomY = safeWork.minY + halfHeight + vGap
        let bottomHeight = max(0, safeWork.maxY - bottomY)

        switch zone {
        case .maximize:
            return safeWork
        case .leftHalf:
            return CGRect(x: safeWork.minX, y: safeWork.minY, width: halfWidth, height: safeWork.height)
        case .rightHalf:
            return CGRect(x: rightX, y: safeWork.minY, width: rightWidth, height: safeWork.height)
        case .topLeft:
            return CGRect(x: safeWork.minX, y: safeWork.minY, width: halfWidth, height: halfHeight)
        case .topRight:
            return CGRect(x: rightX, y: safeWork.minY, width: rightWidth, height: halfHeight)
        case .bottomLeft:
            return CGRect(x: safeWork.minX, y: bottomY, width: halfWidth, height: bottomHeight)
        case .bottomRight:
            return CGRect(x: rightX, y: bottomY, width: rightWidth, height: bottomHeight)
        }
    }

    static func tiledFrames(count: Int, in workArea: CGRect) -> [CGRect] {
        guard count > 0 else { return [] }
        let safeWork = sanitizedWorkArea(workArea)
        switch count {
        case 1:
            return [safeWork]
        case 2:
            return [frame(for: .leftHalf, in: safeWork), frame(for: .rightHalf, in: safeWork)]
        case 3:
            return [
                frame(for: .leftHalf, in: safeWork),
                frame(for: .topRight, in: safeWork),
                frame(for: .bottomRight, in: safeWork)
            ]
        default:
            let columns = Int(ceil(sqrt(Double(count))))
            let rows = Int(ceil(Double(count) / Double(columns)))
            let gap = windowGap
            let totalVGap = gap * CGFloat(max(0, rows - 1))
            let rowHeight = floor((safeWork.height - totalVGap) / CGFloat(rows))

            var results: [CGRect] = []
            results.reserveCapacity(count)

            var remaining = count
            for row in 0..<rows {
                let itemsInRow = min(columns, remaining)
                remaining -= itemsInRow
                let y = safeWork.minY + CGFloat(row) * (rowHeight + gap)
                let height = (row == rows - 1) ? max(0, safeWork.maxY - y) : rowHeight

                let totalHGap = gap * CGFloat(max(0, itemsInRow - 1))
                let colWidth = floor((safeWork.width - totalHGap) / CGFloat(itemsInRow))

                for col in 0..<itemsInRow {
                    let x = safeWork.minX + CGFloat(col) * (colWidth + gap)
                    let width = (col == itemsInRow - 1) ? max(0, safeWork.maxX - x) : colWidth
                    results.append(CGRect(x: x, y: y, width: width, height: height))
                }
            }
            return results
        }
    }

    static func cascadedFrames(count: Int, in workArea: CGRect) -> [CGRect] {
        guard count > 0 else { return [] }
        let safeWork = sanitizedWorkArea(workArea)
        let targetWidth = min(980, floor(safeWork.width * 0.68))
        let targetHeight = min(660, floor(safeWork.height * 0.78))
        let minW = min(minimumWindowSize.width, safeWork.width)
        let minH = min(minimumWindowSize.height, safeWork.height)
        let width = min(safeWork.width, max(minW, targetWidth))
        let height = min(safeWork.height, max(minH, targetHeight))

        let step: CGFloat = 32
        let startX = safeWork.minX + min(24, max(0, (safeWork.width - width) / 4))
        let startY = safeWork.minY + min(18, max(0, (safeWork.height - height) / 4))
        let usableX = max(0, safeWork.maxX - width - startX)
        let usableY = max(0, safeWork.maxY - height - startY)
        let maxSteps = max(1, Int(floor(min(usableX, usableY) / step)) + 1)

        return (0..<count).map { index in
            let slot = index % maxSteps
            let pass = index / maxSteps
            let x = startX + CGFloat(slot) * step + CGFloat(pass % 3) * 18
            let y = startY + CGFloat(slot) * step
            return clampedFrame(CGRect(x: x, y: y, width: width, height: height), in: safeWork)
        }
    }

    private static func sanitizedWorkArea(_ rect: CGRect) -> CGRect {
        guard rect.isFiniteRect, rect.width > 0, rect.height > 0 else {
            return CGRect(x: horizontalInset, y: topBarReservedHeight, width: 1252, height: 648)
        }
        return rect
    }
}

private extension CGRect {
    nonisolated var isFiniteRect: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
            && size.width >= 0 && size.height >= 0
    }
}

// MARK: - Four-Finger Trackpad Gesture Tracker

/// Stateful, pure-geometry tracker for four-finger indirect trackpad vertical swipes
/// (swipe up -> Exposé, swipe down -> dismiss Exposé).
///
/// Expects normalized trackpad touch coordinates in `[0, 1]` where `+y` moves toward the top edge.
nonisolated struct NousOSFourFingerGestureTracker: Equatable, Sendable {
    enum Direction: Equatable, Sendable {
        case swipeUp
        case swipeDown
    }

    static let requiredTouchCount = 4
    static let verticalThreshold: CGFloat = 0.12
    static let directionalRatio: CGFloat = 1.35

    private var startCentroid: CGPoint?
    private var hasTriggered = false

    init() {}

    mutating func reset() {
        startCentroid = nil
        hasTriggered = false
    }

    /// Processes the currently active `.indirect` non-resting touches.
    /// Fires `.swipeUp` or `.swipeDown` at most once per continuous 4-finger gesture and
    /// resets automatically when the touch count drops below (or leaves) 4.
    mutating func process(normalizedTouches: [CGPoint]) -> Direction? {
        guard normalizedTouches.count == Self.requiredTouchCount else {
            reset()
            return nil
        }
        guard normalizedTouches.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            return nil
        }

        let sum = normalizedTouches.reduce(CGPoint.zero) { partial, point in
            CGPoint(x: partial.x + point.x, y: partial.y + point.y)
        }
        let count = CGFloat(normalizedTouches.count)
        let centroid = CGPoint(x: sum.x / count, y: sum.y / count)

        guard let start = startCentroid else {
            startCentroid = centroid
            return nil
        }
        guard !hasTriggered else {
            return nil
        }

        let dx = centroid.x - start.x
        let dy = centroid.y - start.y
        guard abs(dy) > abs(dx) * Self.directionalRatio else {
            return nil
        }

        if dy >= Self.verticalThreshold {
            hasTriggered = true
            return .swipeUp
        }
        if dy <= -Self.verticalThreshold {
            hasTriggered = true
            return .swipeDown
        }
        return nil
    }
}
