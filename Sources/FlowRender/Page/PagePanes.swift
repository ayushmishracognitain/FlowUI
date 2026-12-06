import SwiftUI
import FlowCore

/// The widgets of a page or sheet bar, stacked.
///
/// A bar sits at an edge of its page, so widget backgrounds in it extend under a
/// side safe area inset; see `BarChrome`.
struct PageBarStack: View {
    let bar: PageBar
    var contentCap: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(bar.widgets) { widget in
                WidgetRowView(widget)
            }
        }
        .environment(\.flowBarChrome, .bar(contentCap: contentCap))
    }
}

/// A page shown as two panes side by side.
///
/// The nav bar (drawn by the page) and the sticky bars stay outside the panes and
/// run the full width. Each pane is its own scroll view holding the sections that
/// name it, in document order, and each is a container of its own: its
/// `\.flowLayoutContext` has the pane's width, class and role. Scrolling bars
/// belong to the primary pane, and the toast is centered over it.
struct PagePanes: View {
    let page: PageModel
    let split: FlowPageSplit
    let toast: ToastData?
    let refreshes: Bool
    /// Changes when a `switch_page` lands; each pane then returns to its top.
    let resetKey: String
    /// Whether a `switch_page` is in flight; the primary pane shows the indicator.
    let isSwitching: Bool
    let refresh: @Sendable () async -> Void

    /// The widest a toast gets over a pane.
    private static let toastMaxWidth: CGFloat = 480

    @Environment(\.flowTheme) private var theme
    @Environment(\.pixelLength) private var pixelLength

    var body: some View {
        if let header = page.header, header.sticky {
            PageBarStack(bar: header)
        }
        PaneContainer(split: split) {
            pane(.primary)
            Rectangle()
                .fill(theme.defaults.separatorColor)
                .frame(width: pixelLength)
                .accessibilityHidden(true)
            pane(.secondary)
        }
        if let footer = page.footer, footer.sticky {
            PageBarStack(bar: footer)
        }
    }

    private func pane(_ pane: FlowPane) -> some View {
        PageScrollView(resetKey: resetKey, isSwitching: isSwitching && pane == .primary) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ScrollTopAnchor()
                if pane == .primary, let header = page.header, !header.sticky {
                    PageBarStack(bar: header)
                }
                ForEach(FlowLayoutResolver.sections(page.sections, in: pane)) { section in
                    SectionRenderer(section)
                }
                if pane == .primary, let footer = page.footer, !footer.sticky {
                    PageBarStack(bar: footer)
                }
            }
        }
        .flowIfRefreshable(refreshes, action: refresh)
        .modifier(PaneContextInjector(pane: pane, split: split))
        .overlay(alignment: .bottom) {
            if pane == .primary, let toast {
                ToastView(toast: toast)
                    .frame(maxWidth: Self.toastMaxWidth)
            }
        }
    }
}

/// Lays out the primary pane, the divider and the secondary pane, in that order.
///
/// This view reads only the fold, so its body runs when the fold moves; the
/// panes it wraps are built by its parent and are not rebuilt here.
private struct PaneContainer<Content: View>: View {
    let split: FlowPageSplit
    @ViewBuilder let content: Content
    @Environment(\.flowFoldRegion) private var fold

    var body: some View {
        PaneLayout(split: split, fold: fold) {
            content
        }
    }
}

/// Places two panes from the size it is given, in the same layout pass, so pane
/// widths never lag a live resize.
///
/// With a fold the panes are the two sides of it and the divider sits in the
/// fold; without one the primary pane takes the declared fraction. Pane widths
/// come from `FlowLayoutResolver`, the same function the split rule and the pane
/// contexts use.
private struct PaneLayout: Layout {
    let split: FlowPageSplit
    let fold: FoldRegion?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let widths = FlowLayoutResolver.paneWidths(containerWidth: bounds.width, split: split, fold: fold)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: widths.primary, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + widths.primary + widths.gap / 2, y: bounds.minY),
            anchor: .top,
            proposal: ProposedViewSize(width: nil, height: bounds.height)
        )
        subviews[2].place(
            at: CGPoint(x: bounds.minX + widths.primary + widths.gap, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: widths.secondary, height: bounds.height)
        )
    }
}
