#if DEBUG
import SwiftUI
import FlowCore
import FlowRender

/// A row with an avatar and two lines of text, standing in for a host's own row
/// widget in the thread previews. Its padding comes from its envelope `layout`,
/// as any row's would.
private struct PreviewPersonContent: WidgetContent {
    static let widgetType = "preview_person_row"
    let initials: String
    let title: String
    let detail: String
    let avatar: Double
    let square: Bool
}

private struct PreviewPersonRow: WidgetView {
    let content: PreviewPersonContent

    init(content: PreviewPersonContent, context: WidgetContext) {
        self.content = content
    }

    var body: some View {
        HStack(alignment: content.square ? .center : .top, spacing: 12) {
            Group {
                if content.square {
                    RoundedRectangle(cornerRadius: content.avatar * 0.3, style: .continuous)
                        .fill(Color.blue.opacity(0.2))
                } else {
                    Circle().fill(Color.orange.opacity(0.25))
                }
            }
            .frame(width: content.avatar, height: content.avatar)
            .overlay { Text(content.initials).font(.caption.weight(.bold)) }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title).font(.subheadline.weight(.semibold))
                Text(content.detail).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private enum ThreadPreview {
    static let registry: WidgetRegistry = {
        let registry = WidgetRegistry()
        registry.register(PreviewPersonRow.self)
        registry.register(FlowThreadWidget.self)
        return registry
    }()

    static func person(
        _ id: String,
        _ initials: String,
        _ title: String,
        _ detail: String,
        avatar: Double,
        square: Bool = false,
        layout: WidgetLayout = WidgetLayout()
    ) -> AnyWidget {
        AnyWidget(
            id: id,
            type: PreviewPersonContent.widgetType,
            layout: layout,
            content: PreviewPersonContent(
                initials: initials, title: title, detail: detail, avatar: avatar, square: square
            )
        )
    }

    static let card = WidgetLayout(
        margin: EdgeInsetsData(left: 16, right: 16),
        padding: EdgeInsetsData(bottom: 8),
        cornerRadius: CornerRadiusData(uniform: 18),
        background: ColorData(hex: "#FFFFFF", darkHex: "#1C1C1E"),
        border: BorderData(width: 1, color: ColorData(hex: "#E5E5EA", darkHex: "#2E2E32"))
    )

    /// Two levels: a sign in address with the accounts under it, opening and closing.
    static let accounts = AnyWidget(
        id: "group_reading_desk",
        type: FlowThreadContent.widgetType,
        layout: card,
        content: FlowThreadContent(
            root: person(
                "group_head", "@", "reading.desk@example.com", "3 accounts", avatar: 40, square: true,
                layout: WidgetLayout(
                    padding: EdgeInsetsData(top: 12, left: 12, right: 12, bottom: 12),
                    background: ColorData(hex: "#F7F7F9", darkHex: "#171719")
                )
            ),
            replies: ["Daily pages", "Margins", "Slow reads"].enumerated().map { index, name in
                FlowThreadReply(widget: person(
                    "acc_\(index)", String(name.prefix(1)), name, "Updated \(index + 1) h ago", avatar: 28,
                    layout: WidgetLayout(padding: EdgeInsetsData(top: 18, right: 12, bottom: 18))
                ))
            },
            connector: FlowThreadConnectorStyle(
                color: ColorData(hex: "#D1D1D6", darkHex: "#48484D"),
                width: 2,
                indent: 48,
                lineOffset: 32,
                lineStart: 20,
                elbowRadius: 11
            ),
            collapsible: true
        )
    )

    /// Three levels: a book discussion with replies to replies, two shown per level.
    static let discussion: AnyWidget = {
        let rowLayout = WidgetLayout(padding: EdgeInsetsData(top: 8, right: 16, bottom: 8))
        func comment(_ id: String, _ initials: String, _ name: String, _ text: String) -> AnyWidget {
            person(id, initials, name, text, avatar: 32, layout: rowLayout)
        }
        return AnyWidget(
            id: "walden_discussion",
            type: FlowThreadContent.widgetType,
            layout: WidgetLayout(padding: EdgeInsetsData(top: 8, left: 16, right: 0, bottom: 8)),
            content: FlowThreadContent(
                root: comment("c0", "AM", "Asha", "Is Walden a memoir or an argument? It reads like both to me."),
                replies: [
                    FlowThreadReply(
                        widget: comment("c1", "JR", "Jon", "An argument dressed as a memoir."),
                        replies: [
                            FlowThreadReply(
                                widget: comment("c1a", "AM", "Asha", "The bean field chapter changes my mind."),
                                replies: [
                                    FlowThreadReply(widget: comment("c1a1", "LK", "Lea", "Same, the quietest chapter."))
                                ]
                            ),
                            FlowThreadReply(widget: comment("c1b", "TS", "Tomas", "Two years told as one, on purpose."))
                        ]
                    ),
                    FlowThreadReply(widget: comment("c2", "LK", "Lea", "A memoir that keeps arguing with its reader.")),
                    FlowThreadReply(widget: comment("c3", "PN", "Priya", "Read Economy last, it lands better."))
                ],
                connector: FlowThreadConnectorStyle(
                    color: ColorData(hex: "#D1D1D6", darkHex: "#48484D"),
                    width: 1.5,
                    indent: 44,
                    lineOffset: 16,
                    lineStart: 18,
                    elbowRadius: 10,
                    rowAnchor: .top,
                    anchorOffset: 24
                ),
                collapseAfter: 2,
                moreTitle: TextData(text: "Show {count} more replies")
            )
        )
    }()
}

#Preview("thread, two levels") {
    ScrollView {
        WidgetRowView(ThreadPreview.accounts)
            .padding(.vertical)
    }
    .background(Color.gray.opacity(0.08))
    .environment(\.flowRegistry, ThreadPreview.registry)
}

#Preview("thread, three levels") {
    ScrollView {
        WidgetRowView(ThreadPreview.discussion)
    }
    .environment(\.flowRegistry, ThreadPreview.registry)
}

#Preview("thread, right to left") {
    ScrollView {
        WidgetRowView(ThreadPreview.discussion)
    }
    .environment(\.flowRegistry, ThreadPreview.registry)
    .environment(\.layoutDirection, .rightToLeft)
}
#endif
