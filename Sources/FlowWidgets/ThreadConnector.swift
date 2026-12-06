import Foundation
import FlowCore

/// Where an elbow meets a reply.
///
/// A struct with static members rather than an enum, so a later version can add an
/// anchor without breaking an exhaustive `switch` in a host. An unknown string
/// decodes as `center`.
public struct FlowThreadRowAnchor: RawRepresentable, Hashable, Sendable {
    /// The anchor's JSON string.
    public let rawValue: String

    /// Creates an anchor from its JSON string.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The vertical centre of the row, plus `anchor_offset`. Right for rows whose
    /// avatar is centred, whatever their height.
    public static let center = FlowThreadRowAnchor(rawValue: "center")
    /// The top of the row, plus `anchor_offset`. Right for rows whose avatar sits
    /// at the top while text below it grows, such as a long comment.
    public static let top = FlowThreadRowAnchor(rawValue: "top")

    static let known: Set<FlowThreadRowAnchor> = [.center, .top]
}

/// The geometry and colour of a thread's lines. Every key is optional.
///
/// Every x is measured from the leading edge of a row, and every reply sits
/// `indent` points further in than its parent. A parent's line runs at
/// `line_offset` inside the parent, from `line_start` below the parent's anchor
/// down to the last child's elbow; each elbow leaves the line with a corner of
/// `elbow_radius` and stops `elbow_end` inside the child.
public struct FlowThreadConnectorStyle: Decodable, Hashable, Sendable {
    /// The line colour. The theme's separator colour when absent.
    public let color: ColorData?
    /// The stroke width in points. Default 1.
    public let width: Double
    /// How much further in a parent's replies start than the parent, in points. Default 28.
    public let indent: Double
    /// The x of a parent's line from the parent's leading edge, usually the centre
    /// of its avatar. Default 20.
    public let lineOffset: Double
    /// How far below the parent's anchor the line starts, usually half its avatar,
    /// so the line leaves from under the avatar. Default 0.
    public let lineStart: Double
    /// Where an elbow stops, from the child's leading edge, usually the leading edge
    /// of its avatar. Default 0.
    public let elbowEnd: Double
    /// The radius of the elbow's corner, measured on the stroke's centre line; 0 is
    /// a square corner. Default 8.
    public let elbowRadius: Double
    /// Where an elbow meets a reply. Default `center`.
    public let rowAnchor: FlowThreadRowAnchor
    /// Moves every row's anchor down by this many points (up when negative). Default 0.
    public let anchorOffset: Double

    private enum CodingKeys: String, CodingKey {
        case color
        case width
        case rowAnchor = "row_anchor"
        case anchorOffset = "anchor_offset"
    }

    /// Creates a style; every argument has the documented default.
    public init(
        color: ColorData? = nil,
        width: Double = 1,
        indent: Double = 28,
        lineOffset: Double = 20,
        lineStart: Double = 0,
        elbowEnd: Double = 0,
        elbowRadius: Double = 8,
        rowAnchor: FlowThreadRowAnchor = .center,
        anchorOffset: Double = 0
    ) {
        self.color = color
        self.width = width
        self.indent = indent
        self.lineOffset = lineOffset
        self.lineStart = lineStart
        self.elbowEnd = elbowEnd
        self.elbowRadius = elbowRadius
        self.rowAnchor = rowAnchor
        self.anchorOffset = anchorOffset
    }

    /// Each key falls back to its default on its own: a negative length, a value
    /// of the wrong type or an unknown `row_anchor` never affects the other keys.
    public init(from decoder: Decoder) throws {
        let defaults = FlowThreadConnectorStyle()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let geometry = try FlowThreadConnectorOverride(from: decoder).applied(to: defaults)
        let anchor = container.lenient(String.self, forKey: .rowAnchor)
            .map { FlowThreadRowAnchor(rawValue: $0.lowercased()) }
        let width = container.lenient(Double.self, forKey: .width).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.init(
            color: container.lenient(ColorData.self, forKey: .color),
            width: width ?? defaults.width,
            indent: geometry.indent,
            lineOffset: geometry.lineOffset,
            lineStart: geometry.lineStart,
            elbowEnd: geometry.elbowEnd,
            elbowRadius: geometry.elbowRadius,
            rowAnchor: anchor.flatMap { FlowThreadRowAnchor.known.contains($0) ? $0 : nil } ?? defaults.rowAnchor,
            anchorOffset: container.lenient(Double.self, forKey: .anchorOffset).flatMap { $0.isFinite ? $0 : nil }
                ?? defaults.anchorOffset
        )
    }

    /// This style with the geometry a reply sets for the lines that hang from it.
    func applying(_ override: FlowThreadConnectorOverride?) -> FlowThreadConnectorStyle {
        override?.applied(to: self) ?? self
    }
}

/// The geometry one reply sets for the lines that hang from it, when its avatar
/// differs from the rest of the thread: a platform tile smaller than the address
/// above it, for instance. Every key is optional and replaces the value the reply
/// inherits from its parent; the reply's own replies inherit the result.
///
/// ```jsonc
/// { "widget": { }, "connector": { "line_offset": 26, "line_start": 14, "indent": 30 }, "replies": [ ] }
/// ```
///
/// Colour, width, `row_anchor` and `anchor_offset` stay the thread's.
public struct FlowThreadConnectorOverride: Decodable, Hashable, Sendable {
    /// Replaces `indent`.
    public let indent: Double?
    /// Replaces `line_offset`.
    public let lineOffset: Double?
    /// Replaces `line_start`.
    public let lineStart: Double?
    /// Replaces `elbow_end`.
    public let elbowEnd: Double?
    /// Replaces `elbow_radius`.
    public let elbowRadius: Double?

    private enum CodingKeys: String, CodingKey {
        case indent
        case lineOffset = "line_offset"
        case lineStart = "line_start"
        case elbowEnd = "elbow_end"
        case elbowRadius = "elbow_radius"
    }

    /// Creates an override; `nil` keeps the inherited value.
    public init(
        indent: Double? = nil,
        lineOffset: Double? = nil,
        lineStart: Double? = nil,
        elbowEnd: Double? = nil,
        elbowRadius: Double? = nil
    ) {
        self.indent = indent
        self.lineOffset = lineOffset
        self.lineStart = lineStart
        self.elbowEnd = elbowEnd
        self.elbowRadius = elbowRadius
    }

    /// Lengths must be finite; `indent` must be above zero and the rest zero or
    /// above. Anything else is treated as absent.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func length(_ key: CodingKeys, allowsZero: Bool = true) -> Double? {
            guard let value = container.lenient(Double.self, forKey: key), value.isFinite else { return nil }
            return value > 0 || (allowsZero && value == 0) ? value : nil
        }
        self.init(
            indent: length(.indent, allowsZero: false),
            lineOffset: length(.lineOffset),
            lineStart: length(.lineStart),
            elbowEnd: length(.elbowEnd),
            elbowRadius: length(.elbowRadius)
        )
    }

    /// `style` with every key this override sets replaced.
    func applied(to style: FlowThreadConnectorStyle) -> FlowThreadConnectorStyle {
        FlowThreadConnectorStyle(
            color: style.color,
            width: style.width,
            indent: indent ?? style.indent,
            lineOffset: lineOffset ?? style.lineOffset,
            lineStart: lineStart ?? style.lineStart,
            elbowEnd: elbowEnd ?? style.elbowEnd,
            elbowRadius: elbowRadius ?? style.elbowRadius,
            rowAnchor: style.rowAnchor,
            anchorOffset: style.anchorOffset
        )
    }
}

extension KeyedDecodingContainer {
    /// Decodes an optional key that must never fail its parent: a missing key or a
    /// value of the wrong shape is `nil`. This is the thread's rule for every key
    /// but `root`, so one bad geometry value never hides the content.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
