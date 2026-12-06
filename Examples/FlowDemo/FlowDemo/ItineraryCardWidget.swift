import SwiftUI
import FlowCore
import FlowRender

/// The demo's host defined widget, written exactly as a consumer app would:
/// a payload model, a view, one registration call in `Demo.makeRegistry()`.
/// The framework treats it identically to its own widgets.
struct ItineraryCardContent: WidgetContent, Hashable {
    static let widgetType = "itinerary_card"
    let destination: TextData
    let stops: [TextData]
    let dateRange: TextData?

    private enum CodingKeys: String, CodingKey {
        case destination
        case stops
        case dateRange = "date_range"
    }

    init(destination: TextData, stops: [TextData], dateRange: TextData? = nil) {
        self.destination = destination
        self.stops = stops
        self.dateRange = dateRange
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        destination = try container.decode(TextData.self, forKey: .destination)
        // LossyArray, not [TextData]: one bad stop is dropped, the card survives.
        stops = try container.decodeIfPresent(LossyArray<TextData>.self, forKey: .stops)?.elements ?? []
        dateRange = try container.decodeIfPresent(TextData.self, forKey: .dateRange)
    }
}

struct ItineraryCardWidget: WidgetView {
    let content: ItineraryCardContent
    let context: WidgetContext

    init(content: ItineraryCardContent, context: WidgetContext) {
        self.content = content
        self.context = context
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowText(content.destination)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(content.stops.enumerated()), id: \.offset) { _, stop in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.secondary)
                            .frame(width: 4, height: 4)
                        FlowText(stop)
                    }
                }
            }
            if let dateRange = content.dateRange {
                Divider()
                FlowText(dateRange)
            }
        }
    }
}

#Preview("itinerary_card", traits: .sizeThatFitsLayout) {
    ItineraryCardWidget(
        content: ItineraryCardContent(
            destination: TextData(text: "Lisbon", font: FontData(size: 16, weight: "semibold")),
            stops: [TextData(text: "Alfama walk"), TextData(text: "Belem by tram")],
            dateRange: TextData(text: "12 to 15 May", font: FontData(size: 14, weight: "semibold"))
        ),
        context: .inert()
    )
    .padding()
}
