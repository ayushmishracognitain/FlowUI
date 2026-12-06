import SwiftUI
import FlowCore

/// The continuous measurement of a container: its size and the fold that divides
/// it, if any. Changes on every frame of a live resize.
struct ContainerMetrics: Equatable, Sendable {
    /// The size of the container in points, keyboard excluded.
    var size: CGSize
    /// The fold dividing the container, measured from its leading edge, or `nil` for none.
    var fold: FoldRegion?

    /// The value before the first measurement.
    static let unmeasured = ContainerMetrics(size: .zero, fold: nil)

    /// Whether the size can be laid out against. Sheets report a first pass with a
    /// zero height before their real size, and that pass is not a container.
    var isUsable: Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    /// Reads the metrics of the view a geometry proxy describes, with the fold
    /// measured from the leading edge of `layoutDirection`.
    static func read(from proxy: GeometryProxy, readsFold: Bool, layoutDirection: LayoutDirection) -> ContainerMetrics {
        let size = proxy.size
        guard readsFold else { return ContainerMetrics(size: size, fold: nil) }
        let fold = FoldRegionReader.normalized(
            FoldRegionReader.activeDivision(in: proxy),
            containerSize: size,
            containerOriginInGlobal: proxy.frame(in: .global).origin,
            layoutDirection: layoutDirection
        )
        return ContainerMetrics(size: size, fold: fold)
    }
}

/// The discrete facts a page body depends on. They change only when a threshold
/// is crossed, so a live resize re-runs the page body once per crossing rather
/// than once per frame.
struct LayoutTraits: Equatable, Sendable {
    /// Whether a usable size has been measured yet.
    var isMeasured: Bool
    /// The width class of the container.
    var widthClass: FlowWidthClass
    /// Whether the container is shorter than 480 points.
    var heightIsCompact: Bool
    /// Whether the page shows two panes, and why not when it does not.
    var split: SplitDecision

    /// The traits before the first measurement: compact, one column.
    static let unmeasured = LayoutTraits(
        isMeasured: false,
        widthClass: .compact,
        heightIsCompact: false,
        split: .single(.notDeclared)
    )

    /// Whether the page shows its sections in two panes.
    var showsPanes: Bool {
        split == .split
    }
}

/// What the split rule needs to know about a page besides its container size.
/// Every value is a constant of the payload or of the user's text size, never a measurement.
struct SplitInput: Equatable, Sendable {
    var split: FlowPageSplit?
    var hasPrimary: Bool
    var hasSecondary: Bool
    var paginates: Bool
    var isAccessibilityTextSize: Bool

    /// The input of a page that declares no split, or of no page at all.
    static let none = SplitInput(
        split: nil,
        hasPrimary: false,
        hasSecondary: false,
        paginates: false,
        isAccessibilityTextSize: false
    )

    init(split: FlowPageSplit?, hasPrimary: Bool, hasSecondary: Bool, paginates: Bool, isAccessibilityTextSize: Bool) {
        self.split = split
        self.hasPrimary = hasPrimary
        self.hasSecondary = hasSecondary
        self.paginates = paginates
        self.isAccessibilityTextSize = isAccessibilityTextSize
    }

    /// The input for a page. A page without `layout.split` always gives `.none`, so
    /// its traits never depend on anything but the container size.
    init(page: PageModel?, isAccessibilityTextSize: Bool) {
        guard let page, let split = page.layout?.split else {
            self = .none
            return
        }
        self.init(
            split: split,
            hasPrimary: !FlowLayoutResolver.sections(page.sections, in: .primary).isEmpty,
            hasSecondary: !FlowLayoutResolver.sections(page.sections, in: .secondary).isEmpty,
            paginates: page.paginates,
            isAccessibilityTextSize: isAccessibilityTextSize
        )
    }
}

/// Pane widths in points, as the pane layout places them.
struct PaneWidths: Equatable, Sendable {
    var primary: CGFloat
    var secondary: CGFloat
    var gap: CGFloat
}

extension FlowLayoutResolver {
    /// The space between two panes when no fold divides the container. A hairline
    /// divider is drawn in its middle.
    static let paneGap: CGFloat = 1

    /// The discrete traits of a container of this size for a page with this split input.
    static func traits(size: CGSize, splitInput: SplitInput) -> LayoutTraits {
        let measured = ContainerMetrics(size: size, fold: nil).isUsable
        return LayoutTraits(
            isMeasured: measured,
            widthClass: FlowWidthClass(width: Double(size.width)),
            heightIsCompact: measured && heightIsCompact(size.height),
            split: splitDecision(
                split: splitInput.split,
                hasPrimary: splitInput.hasPrimary,
                hasSecondary: splitInput.hasSecondary,
                paginates: splitInput.paginates,
                containerSize: size,
                isAccessibilityTextSize: splitInput.isAccessibilityTextSize,
                gap: paneGap
            )
        )
    }

    /// The sections that show in one pane, in document order.
    static func sections(_ sections: [SectionModel], in pane: FlowPane) -> [SectionModel] {
        sections.filter { $0.pane == pane }
    }

    /// The pane widths for a container, around the fold when there is one.
    static func paneWidths(containerWidth: CGFloat, split: FlowPageSplit, fold: FoldRegion?) -> PaneWidths {
        let widths = paneWidths(
            containerWidth: containerWidth,
            primaryFraction: CGFloat(split.primaryFraction),
            gap: paneGap,
            divisionMinX: fold?.minX,
            divisionMaxX: fold?.maxX
        )
        return PaneWidths(primary: widths.primary, secondary: widths.secondary, gap: widths.gap)
    }

    /// The context of a measured container that is not a pane.
    static func context(for size: CGSize) -> FlowLayoutContext {
        guard ContainerMetrics(size: size, fold: nil).isUsable else { return .unspecified }
        return FlowLayoutContext(containerSize: size, widthClass: FlowWidthClass(width: Double(size.width)))
    }

    /// The context inside a capped content column: the column is the container, so
    /// its width class is the class of the column, not of the page around it.
    static func contentColumnContext(_ container: FlowLayoutContext, maxContentWidth: CGFloat?) -> FlowLayoutContext {
        guard let width = contentColumnWidth(
            containerWidth: container.containerSize.width,
            maxContentWidth: maxContentWidth
        ) else {
            return container
        }
        return FlowLayoutContext(
            containerSize: CGSize(width: width, height: container.containerSize.height),
            widthClass: FlowWidthClass(width: Double(width)),
            pane: container.pane
        )
    }

    /// The context of one pane of a split page: the pane's width, the page's height,
    /// and the class of the pane's own width.
    static func paneContext(
        _ container: FlowLayoutContext,
        pane: FlowPane,
        split: FlowPageSplit,
        fold: FoldRegion?
    ) -> FlowLayoutContext {
        let widths = paneWidths(containerWidth: container.containerSize.width, split: split, fold: fold)
        let width = pane == .secondary ? widths.secondary : widths.primary
        return FlowLayoutContext(
            containerSize: CGSize(width: width, height: container.containerSize.height),
            widthClass: FlowWidthClass(width: Double(width)),
            pane: pane
        )
    }

    /// The cap of the content column: the page's own `max_content_width`, else the
    /// host's opt in, else none. A value that is not a finite length above zero is none.
    static func maxContentWidth(page: FlowPageLayout?, host: CGFloat?) -> CGFloat? {
        if let declared = page?.maxContentWidth, declared.isFinite, declared > 0 {
            return CGFloat(declared)
        }
        guard let host, host.isFinite, host > 0 else { return nil }
        return host
    }

    /// How much a grid's `min_item_width` grows with the user's text size: 1 up to
    /// the largest standard size, then the growth of body text at each
    /// accessibility size (28, 33, 40, 47 and 53 points against 17).
    static func gridTextScale(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .accessibility1: 28.0 / 17.0
        case .accessibility2: 33.0 / 17.0
        case .accessibility3: 40.0 / 17.0
        case .accessibility4: 47.0 / 17.0
        case .accessibility5: 53.0 / 17.0
        default: 1
        }
    }

    /// The width a grid's items share: the section's container minus its side insets.
    static func gridAvailableWidth(containerWidth: CGFloat, insets: EdgeInsetsData?) -> CGFloat {
        let sides = CGFloat((insets?.left ?? 0) + (insets?.right ?? 0))
        guard containerWidth.isFinite, sides.isFinite else { return 0 }
        return max(containerWidth - sides, 0)
    }
}
