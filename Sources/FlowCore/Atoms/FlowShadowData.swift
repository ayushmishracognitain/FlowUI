import Foundation

/// A backend controlled drop shadow behind a widget's shape.
///
/// ```jsonc
/// "shadow": { "color": { "hex": "#0F000000", "dark_hex": "#80000000" }, "radius": 1, "x": 0, "y": 1 }
/// ```
///
/// Every key is optional. A missing or unusable `color` is black at 12 percent, a
/// missing or negative `radius` is 2, and a missing offset is 0.
public struct FlowShadowData: Codable, Hashable, Sendable {
    /// The shadow colour, `dark_hex` included. 8 digit hex is alpha first.
    public var color: ColorData?
    /// The blur radius in points.
    public var radius: Double?
    /// The horizontal offset in points, positive towards the trailing edge.
    public var x: Double?
    /// The vertical offset in points, positive downwards.
    public var y: Double?

    private enum CodingKeys: String, CodingKey {
        case color
        case radius
        case x
        case y
    }

    /// Creates a shadow; `nil` values take the documented defaults when drawn.
    public init(color: ColorData? = nil, radius: Double? = nil, x: Double? = nil, y: Double? = nil) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }

    /// Decodes each key on its own: a value of the wrong type is treated as absent,
    /// so a shadow never fails the layout it belongs to.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? {
            guard let value = (try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil,
                  value.isFinite else { return nil }
            return value
        }
        self.init(
            color: (try? container.decodeIfPresent(ColorData.self, forKey: .color)) ?? nil,
            radius: number(.radius).flatMap { $0 >= 0 ? $0 : nil },
            x: number(.x),
            y: number(.y)
        )
    }
}
