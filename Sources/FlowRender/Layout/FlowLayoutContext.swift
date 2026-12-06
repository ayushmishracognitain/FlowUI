import CoreGraphics
import FlowCore

/// The container a piece of a page is laid out in: its size, its width class and
/// the pane it belongs to.
///
/// The page measures its container once and hands this value down through the
/// environment, so views read discrete facts such as the width class instead of
/// measuring on their own. The size is the container the content really gets (the
/// page column, one pane, or a sheet), never the screen.
public struct FlowLayoutContext: Sendable, Equatable {
    /// The size of the container in points.
    public var containerSize: CGSize
    /// The width class of `containerSize.width`.
    public var widthClass: FlowWidthClass
    /// The pane this content shows in, or `nil` when the page is one column.
    public var pane: FlowPane?

    /// The value before anything is measured: a zero size, compact, and no pane,
    /// which lays content out the way a phone does.
    public static let unspecified = FlowLayoutContext(containerSize: .zero, widthClass: .compact, pane: nil)

    /// Creates a context from measured values.
    public init(containerSize: CGSize, widthClass: FlowWidthClass, pane: FlowPane? = nil) {
        self.containerSize = containerSize
        self.widthClass = widthClass
        self.pane = pane
    }
}
