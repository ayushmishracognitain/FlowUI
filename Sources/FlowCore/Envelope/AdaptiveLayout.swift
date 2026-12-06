import Foundation

/// A band of container widths that layout decisions key off.
///
/// Classes are measured on the container the content really gets (a page column,
/// a pane or a sheet), never on the screen, so the same page reads the same way in
/// a narrow window on a wide display as on a phone. `compact` is below 600 points,
/// `medium` is 600 up to 840, and `expanded` is 840 and above.
///
/// The set is a struct with static members rather than an enum so a later schema
/// can add a class without breaking an exhaustive `switch` in a host.
public struct FlowWidthClass: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    /// The JSON spelling of the class.
    public let rawValue: String

    /// Containers narrower than 600 points: phones, a pane of a split, a narrow window.
    public static let compact = FlowWidthClass(uncheckedRawValue: "compact")
    /// Containers from 600 up to 840 points.
    public static let medium = FlowWidthClass(uncheckedRawValue: "medium")
    /// Containers of 840 points and wider.
    public static let expanded = FlowWidthClass(uncheckedRawValue: "expanded")

    /// The classes this version understands, narrowest first.
    static let ordered: [FlowWidthClass] = [.compact, .medium, .expanded]

    /// The lower bound in points of `medium`, the first width that is not compact.
    static let mediumMinimumWidth: Double = 600
    /// The lower bound in points of `expanded`.
    static let expandedMinimumWidth: Double = 840

    /// Creates a class from its JSON spelling, or `nil` when this version does not know it.
    public init?(rawValue: String) {
        guard Self.ordered.contains(where: { $0.rawValue == rawValue }) else { return nil }
        self.rawValue = rawValue
    }

    private init(uncheckedRawValue: String) {
        rawValue = uncheckedRawValue
    }

    /// Classifies a container width in points; a width that is not a finite number is compact.
    public init(width: Double) {
        guard width.isFinite else {
            self = .compact
            return
        }
        if width >= Self.expandedMinimumWidth {
            self = .expanded
        } else if width >= Self.mediumMinimumWidth {
            self = .medium
        } else {
            self = .compact
        }
    }

    private var rank: Int {
        Self.ordered.firstIndex(of: self) ?? 0
    }

    /// Orders classes from narrow to wide, so `widthClass >= .medium` reads as "at least medium".
    public static func < (lhs: FlowWidthClass, rhs: FlowWidthClass) -> Bool {
        lhs.rank < rhs.rank
    }

    /// Decodes a known class name and throws for anything else, so the caller decides what an unknown class means.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let known = FlowWidthClass(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Width class must be 'compact', 'medium' or 'expanded', got '\(raw)'"
            )
        }
        self = known
    }

    /// Encodes the class as its JSON spelling.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Which pane of a split page a section belongs to.
///
/// A page that does not split shows every section in one column in document
/// order, whatever its pane, which is also what a client that predates panes does.
public struct FlowPane: RawRepresentable, Hashable, Codable, Sendable {
    /// The JSON spelling of the pane.
    public let rawValue: String

    /// The main pane, and the pane of every section that names none.
    public static let primary = FlowPane(uncheckedRawValue: "primary")
    /// The supporting pane beside the main one.
    public static let secondary = FlowPane(uncheckedRawValue: "secondary")

    private static let known: [FlowPane] = [.primary, .secondary]

    /// Creates a pane from its JSON spelling, or `nil` when this version does not know it.
    public init?(rawValue: String) {
        guard Self.known.contains(where: { $0.rawValue == rawValue }) else { return nil }
        self.rawValue = rawValue
    }

    private init(uncheckedRawValue: String) {
        rawValue = uncheckedRawValue
    }

    /// Decodes a pane name; an unknown name is `primary` so the section stays in the main column.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FlowPane(rawValue: raw) ?? .primary
    }

    /// Encodes the pane as its JSON spelling.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Declares that a page shows two panes once its container is wide enough.
///
/// JSON: `{ "from": "expanded", "primary_fraction": 0.4 }`. Below `from`, and
/// whenever the renderer refuses the split, the page is one column in document order.
public struct FlowPageSplit: Codable, Hashable, Sendable {
    /// The narrowest width class that splits, `medium` or `expanded`.
    ///
    /// Read only, so a split never holds a class it cannot split from: make a new
    /// value with the initializer, which raises `compact` to `medium`.
    public private(set) var from: FlowWidthClass
    /// The share of the width the primary pane takes when no fold divides the
    /// container, within 0.25 to 0.75. Read only, like `from`: the initializer clamps it.
    public private(set) var primaryFraction: Double

    /// The range `primaryFraction` is clamped to, so neither pane collapses.
    static let fractionRange: ClosedRange<Double> = 0.25...0.75

    private enum CodingKeys: String, CodingKey {
        case from
        case primaryFraction = "primary_fraction"
    }

    /// Creates a split; a `compact` class is raised to `medium` and the fraction is clamped to 0.25 to 0.75.
    public init(from: FlowWidthClass = .expanded, primaryFraction: Double = 0.5) {
        self.from = max(from, .medium)
        self.primaryFraction = Self.clamp(primaryFraction)
    }

    /// Decodes a split and throws when it is not fully understood, because a split is applied whole or not at all.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let widthClass = try container.decodeIfPresent(FlowWidthClass.self, forKey: .from) ?? .expanded
        guard widthClass >= .medium else {
            throw DecodingError.dataCorruptedError(
                forKey: .from,
                in: container,
                debugDescription: "A split starts at 'medium' or 'expanded', got '\(widthClass.rawValue)'"
            )
        }
        from = widthClass
        primaryFraction = Self.clamp(try container.decodeIfPresent(Double.self, forKey: .primaryFraction) ?? 0.5)
    }

    /// Encodes the split with its snake case keys.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(from, forKey: .from)
        try container.encode(primaryFraction, forKey: .primaryFraction)
    }

    private static func clamp(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0.5 }
        return min(max(fraction, fractionRange.lowerBound), fractionRange.upperBound)
    }
}

/// Page level layout that applies on wider containers and changes nothing on a phone.
///
/// Every key is optional and decodes leniently: a value of the wrong type is
/// ignored and recorded as a `FlowDecodeNotice`, so a new key can never make a page
/// render less than it would without it.
public struct FlowPageLayout: Codable, Hashable, Sendable {
    /// Caps and centers a single column page at this width in points; backgrounds stay edge to edge.
    public var maxContentWidth: Double?
    /// Shows the page as two panes from a width class on, when the renderer accepts it.
    public var split: FlowPageSplit?

    private enum CodingKeys: String, CodingKey {
        case maxContentWidth = "max_content_width"
        case split
    }

    /// Creates a page layout; every value is optional.
    public init(maxContentWidth: Double? = nil, split: FlowPageSplit? = nil) {
        self.maxContentWidth = maxContentWidth
        self.split = split
    }

    /// Decodes each key on its own, ignoring a malformed one with a notice instead of throwing.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics
        maxContentWidth = container.decodeLength(forKey: .maxContentWidth, recordingTo: diagnostics)
        split = container.decodeLeniently(FlowPageSplit.self, forKey: .split, recordingTo: diagnostics)
    }

    /// Encodes the keys that are set.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(maxContentWidth, forKey: .maxContentWidth)
        try container.encodeIfPresent(split, forKey: .split)
    }
}
