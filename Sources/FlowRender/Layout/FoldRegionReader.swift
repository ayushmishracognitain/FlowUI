import SwiftUI

/// The raw frame of a fold region as the platform reports it, copied into plain
/// numbers the moment it is read so no platform type outlives the read.
struct FoldRegionFrame: Equatable, Sendable {
    var minX: CGFloat
    var maxX: CGFloat
    var minY: CGFloat
    var maxY: CGFloat
    /// Whether the platform marks the region as active, which it does while the fold divides the screen.
    var isActive: Bool
}

/// A fold that divides the page container, in the container's own coordinates.
///
/// Only a region that passed every plausibility check becomes a `FoldRegion`, so
/// code that holds one can place panes on either side of it without further checks.
struct FoldRegion: Equatable, Sendable {
    /// The leading edge of the fold, in points from the container's leading edge.
    var minX: CGFloat
    /// The trailing edge of the fold, in points from the container's leading edge.
    var maxX: CGFloat
}

/// The one place that reads the fold from the platform.
///
/// The division region exists only in SDKs from 27.1 on, so every reference to it
/// sits behind two guards: `#if compiler(>=6.4.1)` keeps older toolchains, whose
/// SDKs lack the symbol, from type checking it, and `#available` keeps older
/// systems from calling it. Everything else in the framework sees only
/// `FoldRegionFrame` and `FoldRegion`.
enum FoldRegionReader {
    /// The widest region in points that is accepted as a fold; anything wider is not a hinge.
    static let maximumFoldWidth: CGFloat = 80
    /// The share of the container height a region has to span to count as a fold.
    static let minimumHeightShare: CGFloat = 0.9
    /// Slack in points for frames that land a fraction of a point outside the container.
    private static let tolerance: CGFloat = 0.5

    /// Reads the active division region from a geometry proxy, or `nil` when the
    /// system has none or predates the API.
    static func activeDivision(in proxy: GeometryProxy) -> FoldRegionFrame? {
        #if compiler(>=6.4.1)
        if #available(iOS 27.1, macOS 27.1, *) {
            let regions = proxy.reservedRegions(kind: .division)
            guard let region = regions.first(where: \.isActive) ?? regions.first else { return nil }
            let frame = region.frame
            return FoldRegionFrame(
                minX: frame.minX,
                maxX: frame.maxX,
                minY: frame.minY,
                maxY: frame.maxY,
                isActive: region.isActive
            )
        }
        #endif
        return nil
    }

    /// Turns a raw region into a fold in the container's coordinates, or `nil` when
    /// it is not a plausible fold.
    ///
    /// The coordinate space the platform reports the frame in is not settled, so
    /// both are tried: the frame as it is, then the frame shifted by the
    /// container's global origin. A region is kept only when it is active, lies
    /// inside the container, spans at least 90 percent of its height and is at most
    /// 80 points wide. Anything else means "no fold", which lays panes out by their
    /// fraction instead of around a misplaced gap.
    static func normalized(
        _ raw: FoldRegionFrame?,
        containerSize: CGSize,
        containerOriginInGlobal origin: CGPoint
    ) -> FoldRegion? {
        guard let raw, raw.isActive else { return nil }
        if let local = plausibleFold(raw, in: containerSize) {
            return local
        }
        guard origin.x.isFinite, origin.y.isFinite else { return nil }
        let shifted = FoldRegionFrame(
            minX: raw.minX - origin.x,
            maxX: raw.maxX - origin.x,
            minY: raw.minY - origin.y,
            maxY: raw.maxY - origin.y,
            isActive: raw.isActive
        )
        return plausibleFold(shifted, in: containerSize)
    }

    private static func plausibleFold(_ frame: FoldRegionFrame, in size: CGSize) -> FoldRegion? {
        let values = [frame.minX, frame.maxX, frame.minY, frame.maxY, size.width, size.height]
        guard values.allSatisfy(\.isFinite), size.width > 0, size.height > 0 else { return nil }
        let width = frame.maxX - frame.minX
        let height = frame.maxY - frame.minY
        guard width >= 0, width <= maximumFoldWidth, height >= size.height * minimumHeightShare else { return nil }
        guard frame.minX >= -tolerance, frame.maxX <= size.width + tolerance,
              frame.minY >= -tolerance, frame.maxY <= size.height + tolerance else { return nil }
        return FoldRegion(minX: max(frame.minX, 0), maxX: min(frame.maxX, size.width))
    }
}
