import SwiftUI
import FlowCore

/// Renders one section in its declared arrangement: vertical list, horizontal
/// carousel, or grid. The optional section header pins while its section scrolls
/// under it, courtesy of the parent `LazyVStack`'s pinned views.
public struct SectionRenderer: View {
    private let section: SectionModel

    public init(_ section: SectionModel) {
        self.section = section
    }

    public var body: some View {
        Section {
            arrangedContent
                .padding(insets.edgeInsets)
        } header: {
            if let header = section.header {
                WidgetRowView(header)
            }
        }
    }

    private var insets: EdgeInsetsData {
        section.layout.insets ?? .zero
    }

    private var spacing: CGFloat {
        section.layout.itemSpacing ?? 0
    }

    @ViewBuilder
    private var arrangedContent: some View {
        switch section.layout.arrangement {
        case .vertical:
            VStack(spacing: spacing) {
                ForEach(section.widgets) { widget in
                    WidgetRowView(widget)
                }
            }
        case .carousel:
            carousel
        case .grid:
            if let minItemWidth = section.layout.minItemWidth {
                AdaptiveGrid(section: section, minItemWidth: CGFloat(minItemWidth), spacing: spacing)
            } else {
                LazyVGrid(columns: gridColumns, spacing: spacing) {
                    ForEach(section.widgets) { widget in
                        WidgetRowView(widget)
                    }
                }
            }
        }
    }

    private var gridColumns: [GridItem] {
        let count = max(section.layout.columns ?? 2, 1)
        return Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
    }

    /// The carousel has no sizing of its own: `widgetLayout` applies each widget's
    /// width, and a fraction there is a share of this scroll view, which is what
    /// makes the next card peek in.
    private var carousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: spacing) {
                ForEach(section.widgets) { widget in
                    WidgetRowView(widget)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }
}

/// A grid whose column count follows the width of its container (`min_item_width`).
///
/// This view reads the measured container, so its body runs on every frame of a
/// live resize. It only works out a column count; the grid itself is a separate
/// view that re-runs only when that count changes, and it stays one `LazyVGrid`
/// so a change of count keeps every row alive.
private struct AdaptiveGrid: View {
    let section: SectionModel
    let minItemWidth: CGFloat
    let spacing: CGFloat
    @Environment(\.flowLayoutContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        AdaptiveGridBody(section: section, spacing: spacing, columnCount: columnCount)
    }

    private var columnCount: Int {
        FlowLayoutResolver.gridColumnCount(
            columns: section.layout.columns,
            minItemWidth: minItemWidth,
            availableWidth: FlowLayoutResolver.gridAvailableWidth(
                containerWidth: context.containerSize.width,
                insets: section.layout.insets
            ),
            spacing: spacing,
            textScale: FlowLayoutResolver.gridTextScale(dynamicTypeSize)
        )
    }
}

private struct AdaptiveGridBody: View {
    let section: SectionModel
    let spacing: CGFloat
    let columnCount: Int

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount),
            spacing: spacing
        ) {
            ForEach(section.widgets) { widget in
                WidgetRowView(widget)
            }
        }
    }
}
