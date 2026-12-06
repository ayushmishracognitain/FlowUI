import SwiftUI
import FlowCore

/// Applies a backend `WidgetLayout` to any view.
///
/// This one modifier is the whole chrome story: instead of widgets styling their
/// own containers, the backend describes spacing, fill, shape and stroke, and the
/// renderer applies it uniformly. The order is fixed, inside out:
/// padding, width, background and gradient, corner clipping, border, margin.
///
/// Every widget takes the same chain of modifiers. Only the width step differs:
/// `WidgetWidthStep` picks it from `max_width` and from a bar of a page with a
/// content column, and a widget with neither takes the plain `width` step, which
/// is the 1.0 chain for every payload.
public struct WidgetLayoutModifier: ViewModifier {
    private let layout: WidgetLayout
    @Environment(\.flowTheme) private var theme
    @Environment(\.flowBarChrome) private var barChrome

    public init(layout: WidgetLayout) {
        self.layout = layout
    }

    public func body(content: Content) -> some View {
        content
            .padding((layout.padding ?? .zero).edgeInsets)
            .modifier(WidgetWidthStepModifier(
                step: WidgetWidthStep(maxWidth: layout.maxWidth, barContentCap: barChrome.contentCap),
                width: layout.width
            ))
            .background { backgroundFill }
            .flowClipped(when: isRounded, to: clipShape)
            .overlay { borderOverlay }
            .modifier(WidgetShadowModifier(shadow: layout.shadow))
            .padding((layout.margin ?? .zero).edgeInsets)
    }

    /// A widget with no `corner_radius` has nothing to round, and clipping it
    /// anyway costs an offscreen pass and silently cuts off any shadow.
    private var isRounded: Bool {
        !(layout.cornerRadius ?? .zero).isZero
    }

    private var cornerRadii: RectangleCornerRadii {
        (layout.cornerRadius ?? .zero).rectangleCornerRadii
    }

    private var clipShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: cornerRadii)
    }

    /// The fill behind the widget. Inside a bar it extends under a side safe area
    /// inset where the widget meets one, so a full width bar has no empty column
    /// beside it; elsewhere, and wherever there is no side inset, it covers exactly
    /// the widget.
    private var backgroundFill: some View {
        ZStack {
            if let background = theme.color(layout.background) {
                background
            }
            if let gradient = layout.gradient {
                FlowGradient.linear(gradient, theme: theme)
            }
        }
        .ignoresSafeArea(.container, edges: barChrome.backgroundBleed)
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if let border = layout.border, let color = theme.color(border.color) {
            let width = border.width ?? 1
            if let dashWidth = border.dashWidth, let dashGap = border.dashGap {
                clipShape.strokeBorder(color, style: StrokeStyle(lineWidth: width, dash: [dashWidth, dashGap]))
            } else {
                clipShape.strokeBorder(color, lineWidth: width)
            }
        }
    }
}

/// The one step of the widget chrome that differs between widgets: how the
/// padded content takes its width.
enum WidgetWidthStep: Equatable {
    /// `width` alone, as in 1.0: a widget without `max_width` outside a capped bar.
    case plain
    /// `max_width`: the content and its padding are capped after `width`, and the
    /// background and border follow the capped box. The arrangement centres the
    /// box in the width it offers, and the tap area stays the box. Inside a capped
    /// bar the smaller of the two caps applies.
    case capped(CGFloat)
    /// A bar of a page with a content column: the content follows the column
    /// while a background that filled the bar keeps filling it.
    case barCapped(CGFloat)

    /// The step for a widget's `max_width` and the content cap of the bar it
    /// sits in, `nil` outside a capped bar.
    init(maxWidth: Double?, barContentCap: CGFloat?) {
        if let maxWidth {
            let cap = CGFloat(maxWidth)
            self = .capped(min(cap, barContentCap ?? cap))
        } else if let barContentCap {
            self = .barCapped(barContentCap)
        } else {
            self = .plain
        }
    }
}

/// Applies a `WidgetWidthStep`. The plain step is `WidgetWidthModifier` and
/// nothing else.
private struct WidgetWidthStepModifier: ViewModifier {
    let step: WidgetWidthStep
    let width: WidgetWidth?

    func body(content: Content) -> some View {
        switch step {
        case .plain:
            content.modifier(WidgetWidthModifier(width: width))
        case .capped(let maxWidth):
            content.modifier(CappedWidgetWidthModifier(width: width, maxWidth: maxWidth))
        case .barCapped(let cap):
            content
                .modifier(WidgetWidthModifier(width: width))
                .modifier(BarContentCapModifier(cap: cap))
        }
    }
}

/// Draws `shadow` around the finished chrome, after the corner clipping so the
/// shadow is not cut off. Without a shadow the view is returned untouched, so a
/// layout without the key renders exactly as before.
private struct WidgetShadowModifier: ViewModifier {
    let shadow: FlowShadowData?
    @Environment(\.flowTheme) private var theme

    /// The colour when the backend sends none: black at 12 percent.
    static let defaultColor = Color.black.opacity(0.12)
    /// The blur radius when the backend sends none.
    static let defaultRadius: Double = 2

    func body(content: Content) -> some View {
        if let shadow {
            // One shadow for the whole card: without the group every subview would
            // cast its own.
            content
                .compositingGroup()
                .shadow(
                    color: theme.color(shadow.color, fallback: Self.defaultColor),
                    radius: CGFloat(shadow.radius ?? Self.defaultRadius),
                    x: CGFloat(shadow.x ?? 0),
                    y: CGFloat(shadow.y ?? 0)
                )
        } else {
            content
        }
    }
}

/// Applies the backend's declared `width` in every arrangement, so a fraction
/// means the same share of the container in a list, a grid or a carousel.
private struct WidgetWidthModifier: ViewModifier {
    let width: WidgetWidth?

    func body(content: Content) -> some View {
        switch width {
        case .fill:
            content.frame(maxWidth: .infinity)
        case .fraction(let fraction):
            content.containerRelativeFrame(.horizontal) { length, _ in
                length * fraction
            }
        case .hug, nil:
            // `hug` is the natural SwiftUI behaviour: let the content decide.
            content
        }
    }
}

/// Applies `width`, then caps the result at `maxWidth`.
///
/// A fraction is capped inside its own measurement, because a fraction sizes
/// itself against the container and would otherwise overflow a frame around it.
private struct CappedWidgetWidthModifier: ViewModifier {
    let width: WidgetWidth?
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        switch width {
        case .fill:
            content
                .frame(maxWidth: .infinity)
                .frame(maxWidth: maxWidth)
        case .fraction(let fraction):
            content.containerRelativeFrame(.horizontal) { length, _ in
                FlowLayoutResolver.cappedWidth(resolved: length * fraction, maxWidth: maxWidth) ?? length * fraction
            }
        case .hug, nil:
            content.frame(maxWidth: maxWidth)
        }
    }
}

/// Caps bar content at the page's content column.
private struct BarContentCapModifier: ViewModifier {
    let cap: CGFloat

    func body(content: Content) -> some View {
        BarContentCapLayout(cap: cap) {
            content
        }
    }
}

/// Offers its content at most `cap` points and centres it.
///
/// Content that takes all it is offered, such as a full width title with a
/// gradient behind it, keeps the full width for its box, so the background behind
/// it still runs edge to edge while the content stays in the column. Content that
/// hugs keeps its own size, so a small chip does not grow a full width background.
private struct BarContentCapLayout: Layout {
    let cap: CGFloat

    /// Content within half a point of the offered width counts as taking all of it.
    private static let tolerance: CGFloat = 0.5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let offered = proposal.width.map { min($0, cap) }
        let size = child.sizeThatFits(ProposedViewSize(width: offered, height: proposal.height))
        guard let width = proposal.width, width.isFinite, width > cap,
              size.width >= cap - Self.tolerance else {
            return size
        }
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: min(bounds.width, cap), height: bounds.height)
        )
    }
}

private extension View {
    @ViewBuilder
    func flowClipped(when condition: Bool, to shape: UnevenRoundedRectangle) -> some View {
        if condition {
            clipShape(shape)
        } else {
            self
        }
    }
}

public extension View {
    /// Applies backend driven chrome. Passing `nil` leaves the view untouched.
    @ViewBuilder
    func widgetLayout(_ layout: WidgetLayout?) -> some View {
        if let layout {
            modifier(WidgetLayoutModifier(layout: layout))
        } else {
            self
        }
    }
}

#Preview("widgetLayout", traits: .sizeThatFitsLayout) {
    VStack(spacing: 0) {
        Text("Card with everything")
            .widgetLayout(WidgetLayout(
                margin: EdgeInsetsData(top: 12, left: 16, right: 16),
                padding: EdgeInsetsData(top: 16, left: 16, right: 16, bottom: 16),
                cornerRadius: CornerRadiusData(uniform: 14),
                background: ColorData(hex: "#FFF3F4"),
                border: BorderData(width: 1, color: ColorData(hex: "#4F8CFF")),
                width: .fill
            ))
        Text("Gradient chip")
            .foregroundStyle(.white)
            .widgetLayout(WidgetLayout(
                margin: EdgeInsetsData(top: 12),
                padding: EdgeInsetsData(top: 8, left: 14, right: 14, bottom: 8),
                cornerRadius: CornerRadiusData(uniform: 20),
                gradient: GradientData(colors: [ColorData(hex: "#FF512F"), ColorData(hex: "#DD2476")], angle: 0)
            ))
        Text("Dashed, uneven corners")
            .widgetLayout(WidgetLayout(
                margin: EdgeInsetsData(top: 12, bottom: 12),
                padding: EdgeInsetsData(top: 12, left: 12, right: 12, bottom: 12),
                cornerRadius: CornerRadiusData(topLeft: 16, topRight: 0, bottomLeft: 0, bottomRight: 16),
                border: BorderData(width: 1, color: ColorData(hex: "#888888"), dashWidth: 5, dashGap: 3)
            ))
    }
}
