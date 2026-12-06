import Foundation

/// How wide a widget wants to be inside its arrangement.
///
/// JSON accepts `"fill"`, `"hug"`, or a fraction of the container width as a number
/// or numeric string, for example `0.75`. Fractions matter most inside carousels,
/// where they produce peeking cards.
public enum WidgetWidth: Hashable, Sendable, Codable {
    case fill
    case hug
    case fraction(Double)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .fraction(number)
            return
        }
        let string = try container.decode(String.self)
        switch string {
        case "fill":
            self = .fill
        case "hug":
            self = .hug
        default:
            if let number = Double(string) {
                self = .fraction(number)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Width must be 'fill', 'hug' or a fraction, got '\(string)'"
                )
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .fill: try container.encode("fill")
        case .hug: try container.encode("hug")
        case .fraction(let value): try container.encode(value)
        }
    }
}

/// Everything the backend controls about a widget's chrome: spacing, shape and fill.
///
/// The renderer applies these in a fixed order, from the inside out:
/// padding, then background or gradient, then corner clipping, then border, then margin.
public struct WidgetLayout: Codable, Hashable, Sendable {
    /// Space outside the widget's background.
    public var margin: EdgeInsetsData?
    /// Space between the widget's content and its background edge.
    public var padding: EdgeInsetsData?
    public var cornerRadius: CornerRadiusData?
    public var background: ColorData?
    /// Painted over `background` when present.
    public var gradient: GradientData?
    public var border: BorderData?
    public var width: WidgetWidth?
    /// Caps the widget's width in points after `width` resolves. The cap applies to
    /// the content and its padding, the background and border follow the capped
    /// box, and the arrangement centres the box in the width it offers.
    public var maxWidth: Double?
    /// A drop shadow behind the widget's shape, outside its corner clipping. Drawn
    /// only when present, so a layout without it renders exactly as before.
    public var shadow: FlowShadowData?

    private enum CodingKeys: String, CodingKey {
        case margin
        case padding
        case cornerRadius = "corner_radius"
        case background
        case gradient
        case border
        case width
        case maxWidth = "max_width"
        case shadow
    }

    public init(
        margin: EdgeInsetsData? = nil,
        padding: EdgeInsetsData? = nil,
        cornerRadius: CornerRadiusData? = nil,
        background: ColorData? = nil,
        gradient: GradientData? = nil,
        border: BorderData? = nil,
        width: WidgetWidth? = nil
    ) {
        self.margin = margin
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.background = background
        self.gradient = gradient
        self.border = border
        self.width = width
    }

    /// Creates a widget layout whose width is capped on wider containers.
    public init(
        margin: EdgeInsetsData? = nil,
        padding: EdgeInsetsData? = nil,
        cornerRadius: CornerRadiusData? = nil,
        background: ColorData? = nil,
        gradient: GradientData? = nil,
        border: BorderData? = nil,
        width: WidgetWidth? = nil,
        maxWidth: Double?
    ) {
        self.init(
            margin: margin,
            padding: padding,
            cornerRadius: cornerRadius,
            background: background,
            gradient: gradient,
            border: border,
            width: width
        )
        self.maxWidth = maxWidth
    }

    /// Decodes the 1.0.0 keys strictly, so a malformed value still fails the widget
    /// exactly as old clients expect, and `max_width` and `shadow` leniently, so they
    /// never do.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        margin = try container.decodeIfPresent(EdgeInsetsData.self, forKey: .margin)
        padding = try container.decodeIfPresent(EdgeInsetsData.self, forKey: .padding)
        cornerRadius = try container.decodeIfPresent(CornerRadiusData.self, forKey: .cornerRadius)
        background = try container.decodeIfPresent(ColorData.self, forKey: .background)
        gradient = try container.decodeIfPresent(GradientData.self, forKey: .gradient)
        border = try container.decodeIfPresent(BorderData.self, forKey: .border)
        width = try container.decodeIfPresent(WidgetWidth.self, forKey: .width)
        let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics
        maxWidth = container.decodeLength(forKey: .maxWidth, recordingTo: diagnostics)
        shadow = container.decodeLeniently(FlowShadowData.self, forKey: .shadow, recordingTo: diagnostics)
    }

    /// Encodes every key that is set, with the same snake case names it decodes.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(margin, forKey: .margin)
        try container.encodeIfPresent(padding, forKey: .padding)
        try container.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(gradient, forKey: .gradient)
        try container.encodeIfPresent(border, forKey: .border)
        try container.encodeIfPresent(width, forKey: .width)
        try container.encodeIfPresent(maxWidth, forKey: .maxWidth)
        try container.encodeIfPresent(shadow, forKey: .shadow)
    }
}
