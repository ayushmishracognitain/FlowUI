import SwiftUI
import FlowCore

/// Every layout decision the renderer takes for one page in one container, as data.
///
/// The renderer reaches each decision through the same resolver functions this
/// plan calls, so the plan is what tests compare against and what the debug
/// overlay shows. A page that uses no 1.2 key always gets the same plan: one
/// column, no cap, grids at `columns` (2 when absent), and no widget cap.
struct PageLayoutPlan: Equatable {
    /// The column count of one grid section.
    struct GridColumns: Equatable {
        var sectionID: String
        var columns: Int
    }

    /// The discrete traits of the container.
    var traits: LayoutTraits
    /// The width of the capped content column, or `nil` when content fills the container.
    var contentColumnWidth: CGFloat?
    /// The pane widths when the page shows two panes.
    var panes: PaneWidths?
    /// The column count of every grid section, in document order.
    var gridColumns: [GridColumns]
    /// How many widgets of the page envelope declare `max_width`.
    var cappedWidgetCount: Int

    /// The plan for a page in a container of `containerSize`.
    static func make(
        page: PageModel,
        containerSize: CGSize,
        fold: FoldRegion?,
        hostMaxContentWidth: CGFloat?,
        dynamicTypeSize: DynamicTypeSize
    ) -> PageLayoutPlan {
        let traits = FlowLayoutResolver.traits(
            size: containerSize,
            splitInput: SplitInput(page: page, isAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize)
        )
        let pageContext = FlowLayoutResolver.context(for: containerSize)
        let split = traits.showsPanes ? page.layout?.split : nil
        let cap = split == nil
            ? FlowLayoutResolver.maxContentWidth(page: page.layout, host: hostMaxContentWidth)
            : nil
        let columnWidth = FlowLayoutResolver.contentColumnWidth(
            containerWidth: containerSize.width,
            maxContentWidth: cap
        )
        let panes = split.map {
            FlowLayoutResolver.paneWidths(containerWidth: containerSize.width, split: $0, fold: fold)
        }
        let scale = FlowLayoutResolver.gridTextScale(dynamicTypeSize)

        let grids = page.sections.filter { $0.layout.arrangement == .grid }.map { section in
            let context: FlowLayoutContext
            if let split {
                context = FlowLayoutResolver.paneContext(pageContext, pane: section.pane, split: split, fold: fold)
            } else {
                context = FlowLayoutResolver.contentColumnContext(pageContext, maxContentWidth: cap)
            }
            let columns = FlowLayoutResolver.gridColumnCount(
                columns: section.layout.columns,
                minItemWidth: section.layout.minItemWidth.map { CGFloat($0) },
                availableWidth: FlowLayoutResolver.gridAvailableWidth(
                    containerWidth: context.containerSize.width,
                    insets: section.layout.insets
                ),
                spacing: CGFloat(section.layout.itemSpacing ?? 0),
                textScale: scale
            )
            return GridColumns(sectionID: section.id, columns: columns)
        }

        return PageLayoutPlan(
            traits: traits,
            contentColumnWidth: columnWidth,
            panes: panes,
            gridColumns: grids,
            cappedWidgetCount: page.allWidgets.filter { $0.layout.maxWidth != nil }.count
        )
    }
}
