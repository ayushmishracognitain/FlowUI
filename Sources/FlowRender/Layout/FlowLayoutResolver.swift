import CoreGraphics
import FlowCore

/// The outcome of deciding whether a page shows two panes.
enum SplitDecision: Equatable {
    /// The page shows its primary and secondary sections side by side.
    case split
    /// The page shows one column in document order, for the given reason.
    case single(SingleColumnReason)
}

/// Why a page shows one column. Listed in the order the rule checks them.
enum SingleColumnReason: Equatable {
    /// The payload declares no `layout.split`.
    case notDeclared
    /// The page paginates, and a split page does not paginate.
    case paginates
    /// One of the two panes would hold no section.
    case paneEmpty
    /// The text size is an accessibility size, where two narrow panes read worse than one.
    case accessibilityTextSize
    /// The container is narrower than the width class the split starts at.
    case belowWidthClass
    /// The container is shorter than 480 points, so two panes would barely scroll.
    case heightCompact
    /// One pane would be narrower than the minimum pane width.
    case paneTooNarrow
}

/// Every layout decision the renderer makes from a measured size, as pure functions.
///
/// Each function takes plain numbers and returns plain numbers, so it is tested
/// with no view and no device, and the same inputs always give the same layout.
/// A payload without 1.1 keys reaches only the branches that return the 1.0.0
/// result.
enum FlowLayoutResolver {
    /// The height in points below which a container counts as compact.
    static let compactHeightLimit: CGFloat = 480

    /// Whether a container this tall is compact (below 480 points), where a page
    /// keeps one column because two panes would leave each almost no room to scroll.
    static func heightIsCompact(_ height: CGFloat) -> Bool {
        height < compactHeightLimit
    }

    /// The number of grid columns for a section.
    ///
    /// Without `minItemWidth` this is exactly `max(columns ?? 2, 1)`, the rule every
    /// earlier client applies at every width. With it the grid shows as many
    /// columns as fit at that minimum, scaled by the text size, and never fewer
    /// than `columns`. A width, spacing or scale that is not a usable number falls
    /// back to the columns the payload names, so the function never traps.
    static func gridColumnCount(
        columns: Int?,
        minItemWidth: CGFloat?,
        availableWidth: CGFloat,
        spacing: CGFloat,
        textScale: CGFloat
    ) -> Int {
        guard let minItemWidth else {
            return max(columns ?? 2, 1)
        }
        let floorCount = max(columns ?? 1, 1)
        let scale = textScale.isFinite && textScale > 0 ? textScale : 1
        let gap = spacing.isFinite ? max(spacing, 0) : 0
        let itemWidth = minItemWidth * scale + gap
        guard minItemWidth.isFinite, minItemWidth > 0, itemWidth > 0,
              availableWidth.isFinite, availableWidth > 0 else {
            return floorCount
        }
        let fitting = ((availableWidth + gap) / itemWidth).rounded(.down)
        guard fitting.isFinite else { return floorCount }
        // A cap far above any real grid keeps the conversion to Int safe.
        let fittingCount = Int(min(max(fitting, 0), 1_000))
        return max(floorCount, fittingCount, 1)
    }

    /// The width of a capped, centered content column, or `nil` when the page sets no
    /// cap or the container is not wider than it, in which case content fills the container.
    static func contentColumnWidth(containerWidth: CGFloat, maxContentWidth: CGFloat?) -> CGFloat? {
        guard let maxContentWidth, maxContentWidth.isFinite, maxContentWidth > 0,
              containerWidth > maxContentWidth else {
            return nil
        }
        return maxContentWidth
    }

    /// Decides whether a page shows two panes.
    ///
    /// The page splits only when the payload declares it, the page does not
    /// paginate, both panes hold a section, the text size is not an accessibility
    /// size, the container reaches the declared width class, the height is not
    /// compact, and each pane would be at least `minimumPaneWidth` wide. Anything
    /// else is one column in document order, which is what every older client shows.
    static func splitDecision( // swiftlint:disable:this function_parameter_count
        split: FlowPageSplit?,
        hasPrimary: Bool,
        hasSecondary: Bool,
        paginates: Bool,
        containerSize: CGSize,
        isAccessibilityTextSize: Bool,
        minimumPaneWidth: CGFloat = 320,
        gap: CGFloat
    ) -> SplitDecision {
        guard let split else { return .single(.notDeclared) }
        if paginates { return .single(.paginates) }
        if !hasPrimary || !hasSecondary { return .single(.paneEmpty) }
        if isAccessibilityTextSize { return .single(.accessibilityTextSize) }
        let width = containerSize.width
        guard width.isFinite, FlowWidthClass(width: Double(width)) >= split.from else {
            return .single(.belowWidthClass)
        }
        if heightIsCompact(containerSize.height) { return .single(.heightCompact) }
        let panes = paneWidths(
            containerWidth: width,
            primaryFraction: CGFloat(split.primaryFraction),
            gap: gap,
            divisionMinX: nil,
            divisionMaxX: nil
        )
        if min(panes.primary, panes.secondary) < minimumPaneWidth {
            return .single(.paneTooNarrow)
        }
        return .split
    }

    /// The widths of the two panes and the gap between them.
    ///
    /// With a division (a fold region measured in the container's coordinates) the
    /// primary pane ends at its `minX` and the secondary starts at its `maxX`, so
    /// nothing is drawn across the fold and the fraction is ignored. A division that
    /// is missing, inverted or not strictly inside the container is ignored, which
    /// degrades to the plain fraction split rather than a misplaced gap. Without a
    /// division the primary pane takes `primaryFraction` (clamped to 0.25 to 0.75)
    /// of the width left after the gap.
    static func paneWidths(
        containerWidth: CGFloat,
        primaryFraction: CGFloat,
        gap: CGFloat,
        divisionMinX: CGFloat?,
        divisionMaxX: CGFloat?
    ) -> (primary: CGFloat, secondary: CGFloat, gap: CGFloat) { // swiftlint:disable:this large_tuple
        let width = containerWidth.isFinite ? max(containerWidth, 0) : 0
        if let minX = divisionMinX, let maxX = divisionMaxX,
           minX.isFinite, maxX.isFinite, minX > 0, maxX < width, minX <= maxX {
            return (primary: minX, secondary: width - maxX, gap: maxX - minX)
        }
        let usableGap = gap.isFinite ? min(max(gap, 0), width) : 0
        let fraction = primaryFraction.isFinite ? min(max(primaryFraction, 0.25), 0.75) : 0.5
        let primary = (width - usableGap) * fraction
        return (primary: primary, secondary: width - usableGap - primary, gap: usableGap)
    }

    /// The width a widget takes once `max_width` applies: the smaller of the
    /// resolved width and the cap. With no definite resolved width the cap itself is
    /// the limit; with no usable cap the resolved width is returned unchanged.
    static func cappedWidth(resolved: CGFloat?, maxWidth: CGFloat?) -> CGFloat? {
        guard let maxWidth, maxWidth.isFinite, maxWidth > 0 else { return resolved }
        guard let resolved else { return maxWidth }
        return min(resolved, maxWidth)
    }
}
