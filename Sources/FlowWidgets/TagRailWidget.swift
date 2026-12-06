import SwiftUI
import FlowCore
import FlowRender

/// `tag_rail`: a horizontally scrolling strip of tags, each optionally tappable.
///
/// As a filter row, each tag carries a `switch_page` action and every variant
/// page marks its own tag as selected. The rail keeps no selection of its own, so
/// it always shows the selection of the page on screen.
///
/// ```jsonc
/// {
///   "type": "tag_rail",
///   "data": {
///     "tags": [
///       { "text": "All", "bg_color": "#4F8CFF", "action": { "type": "switch_page", "page_id": "reading_all" } },
///       { "text": "Unread", "action": { "type": "switch_page", "page_id": "reading_unread" } },
///       { "text": "Essays", "action": { "type": "switch_page", "page_id": "reading_essays" } }
///     ]
///   }
/// }
/// ```
public struct TagRailContent: WidgetContent, Hashable {
    public static let widgetType = "tag_rail"
    public let tags: [TagData]

    private enum CodingKeys: String, CodingKey {
        case tags
    }

    public init(tags: [TagData]) {
        self.tags = tags
    }

    /// Hand written so one malformed tag drops instead of emptying the whole rail.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(tags: try container.decodeIfPresent(LossyArray<TagData>.self, forKey: .tags)?.elements ?? [])
    }
}

public struct TagRailWidget: WidgetView {
    private let content: TagRailContent
    private let context: WidgetContext

    public init(content: TagRailContent, context: WidgetContext) {
        self.content = content
        self.context = context
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(content.tags.enumerated()), id: \.offset) { _, tag in
                    Button {
                        context.dispatch(tag.action)
                    } label: {
                        FlowTag(tag)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

#Preview("tag_rail", traits: .sizeThatFitsLayout) {
    TagRailWidget(
        content: TagRailContent(tags: [
            TagData(
                text: TextData(text: "All", color: ColorData(hex: "#FFFFFF")),
                backgroundColor: ColorData(hex: "#4F8CFF"),
                cornerRadius: CornerRadiusData(uniform: 14)
            ),
            TagData(text: TextData(text: "Unread"), cornerRadius: CornerRadiusData(uniform: 14)),
            TagData(text: TextData(text: "Essays"), cornerRadius: CornerRadiusData(uniform: 14)),
            TagData(text: TextData(text: "Fiction"), cornerRadius: CornerRadiusData(uniform: 14))
        ]),
        context: .inert()
    )
    .padding()
}
