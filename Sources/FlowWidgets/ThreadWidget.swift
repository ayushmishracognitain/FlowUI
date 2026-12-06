import SwiftUI
import FlowCore
import FlowRender

/// `thread`: a root widget with replies hanging under it, each level indented and
/// joined to its parent by a vertical line with an elbow to every reply. It fits an
/// account under its sign in address as well as a comment with replies to replies.
///
/// The root and every reply are complete widgets decoded through the same registry
/// as everything else, so their own `layout`, `actions` and state work exactly as
/// they do anywhere on a page. The card around the thread comes from the thread's
/// envelope `layout`; the payload carries only what a thread alone has: the tree
/// and the geometry of its lines.
///
/// Lines are measured from the rows after layout, so they follow any row height,
/// Dynamic Type and the width the thread is given, and they mirror in a right to
/// left layout. They are decorative and hidden from VoiceOver; each reply stays its
/// own element, in reading order, inside a container that names its level.
///
/// `root` is the one required key, and it must be a widget this client renders: a
/// thread whose root is unknown or malformed is malformed itself. Every other key
/// is decoded leniently on purpose (a missing key or a value of the wrong shape
/// takes its default), so one bad geometry value never hides the content.
///
/// A client older than this widget renders nothing for it, so a backend sends a
/// `thread` only to clients that list `thread` in the widget types they report
/// (`FlowClientInfo.widgetTypes`).
///
/// ```jsonc
/// {
///   "type": "thread",
///   "id": "reading_group",
///   "layout": {
///     "padding": { "bottom": 8 },
///     "background": { "hex": "#FFFFFF", "dark_hex": "#1C1C1E" },
///     "corner_radius": 18,
///     "border": { "width": 1, "color": { "hex": "#E5E5EA", "dark_hex": "#2E2E32" } }
///   },
///   "data": {
///     "root": { "type": "title_block", "id": "q", "data": { "title": "Is Walden a memoir?" } },
///     "replies": [
///       { "widget": { "type": "title_block", "id": "r1", "data": { "title": "More of an argument" } },
///         "connector": { "line_offset": 16 },
///         "replies": [
///           { "widget": { "type": "title_block", "id": "r1a", "data": { "title": "Both, I think" } } }
///         ] },
///       { "widget": { "type": "title_block", "id": "r2", "data": { "title": "A year told as two" } } }
///     ],
///     "connector": {
///       "color": { "hex": "#D1D1D6", "dark_hex": "#48484D" },
///       "width": 2,
///       "indent": 36,
///       "line_offset": 20,
///       "line_start": 20,
///       "elbow_end": 0,
///       "elbow_radius": 11,
///       "row_anchor": "center"
///     },
///     "divider": { "thickness": 0.5, "insets": { "left": 56 } },
///     "collapsible": true,
///     "initially_collapsed": false,
///     "replies_padding": { "bottom": 8 },
///     "chevron_color": { "hex": "#6E6E73", "dark_hex": "#98989D" },
///     "collapse_after": 3,
///     "more_title": "Show {count} more replies",
///     "level_hint": "Reply, level {level}"
///   }
/// }
/// ```
public struct FlowThreadContent: WidgetContent {
    /// The `type` string a backend sends.
    public static let widgetType = "thread"
    /// The deepest level a reply may sit at; the root is level 0. Deeper replies,
    /// including those of a thread nested as a reply, are dropped and reported to
    /// `DecodeDiagnostics`.
    public static let maximumDepth = 4

    /// The top row every reply hangs from. Required: a thread without it is malformed.
    public let root: AnyWidget
    /// The direct replies to the root, each with its own replies.
    public let replies: [FlowThreadReply]
    /// The lines and their geometry.
    public let connector: FlowThreadConnectorStyle
    /// An optional line between rows, starting `insets.left` from each row's leading edge.
    public let divider: SeparatorData?
    /// Whether a row with replies opens and closes them. See `FlowThreadWidget` for how.
    public let collapsible: Bool
    /// The colour of the open and close chevron. The theme's secondary text colour when absent.
    public let chevronColor: ColorData?
    /// Whether the root starts closed when `collapsible`. Replies with replies start open.
    public let initiallyCollapsed: Bool
    /// Space above the root's first reply and below its last, which opens and
    /// closes with the replies. Only `top` and `bottom` apply.
    public let repliesPadding: EdgeInsetsData?
    /// How many replies each row shows before a row that reveals the rest. `nil` shows all.
    public let collapseAfter: Int?
    /// The text of that row; `{count}` becomes the number of hidden replies.
    /// Default "Show {count} more", in the user's language where the module has
    /// a translation.
    public let moreTitle: TextData?
    /// What VoiceOver says for the container around each reply; `{level}` becomes
    /// its level, 1 for a direct reply. Default "Reply, level {level}", in the
    /// user's language where the module has a translation.
    public let levelHint: TextData?

    /// How many replies the depth limit dropped, for the decode report.
    let droppedReplies: Int

    private enum CodingKeys: String, CodingKey {
        case root
        case replies
        case connector
        case divider
        case collapsible
        case chevronColor = "chevron_color"
        case initiallyCollapsed = "initially_collapsed"
        case repliesPadding = "replies_padding"
        case collapseAfter = "collapse_after"
        case moreTitle = "more_title"
        case levelHint = "level_hint"
    }

    /// Creates a thread. Replies deeper than `maximumDepth` are dropped.
    public init(
        root: AnyWidget,
        replies: [FlowThreadReply] = [],
        connector: FlowThreadConnectorStyle = FlowThreadConnectorStyle(),
        divider: SeparatorData? = nil,
        collapsible: Bool = false,
        initiallyCollapsed: Bool = false,
        repliesPadding: EdgeInsetsData? = nil,
        chevronColor: ColorData? = nil,
        collapseAfter: Int? = nil,
        moreTitle: TextData? = nil,
        levelHint: TextData? = nil
    ) {
        var dropped = 0
        self.root = root
        self.replies = Self.limit(replies, fromLevel: 1, dropped: &dropped)
        self.connector = connector
        self.divider = divider
        self.collapsible = collapsible
        self.initiallyCollapsed = initiallyCollapsed
        self.repliesPadding = repliesPadding
        self.chevronColor = chevronColor
        self.collapseAfter = collapseAfter.flatMap { $0 >= 0 ? $0 : nil }
        self.moreTitle = moreTitle
        self.levelHint = levelHint
        droppedReplies = dropped
    }

    /// `root` is required and must decode to a widget this client renders, so an
    /// unknown or malformed root makes the whole thread malformed instead of an
    /// empty card. Everything else is optional and lenient: a value of the wrong
    /// shape falls back to its default, and a reply that cannot be decoded is
    /// dropped while its siblings stay.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let root = try container.decode(AnyWidget.self, forKey: .root)
        switch root.content {
        case let unknown as UnknownWidgetContent:
            throw DecodingError.dataCorruptedError(
                forKey: .root, in: container, debugDescription: "The root's type '\(unknown.type)' is not registered"
            )
        case let malformed as MalformedWidgetContent:
            throw DecodingError.dataCorruptedError(
                forKey: .root, in: container, debugDescription: "The root is malformed: \(malformed.message)"
            )
        default:
            break
        }
        self.init(
            root: root,
            replies: container.lenient(LossyArray<FlowThreadReply>.self, forKey: .replies)?.elements ?? [],
            connector: container.lenient(FlowThreadConnectorStyle.self, forKey: .connector)
                ?? FlowThreadConnectorStyle(),
            divider: container.lenient(SeparatorData.self, forKey: .divider),
            collapsible: container.lenient(Bool.self, forKey: .collapsible) ?? false,
            initiallyCollapsed: container.lenient(Bool.self, forKey: .initiallyCollapsed) ?? false,
            repliesPadding: container.lenient(EdgeInsetsData.self, forKey: .repliesPadding),
            chevronColor: container.lenient(ColorData.self, forKey: .chevronColor),
            collapseAfter: container.lenient(Int.self, forKey: .collapseAfter),
            moreTitle: container.lenient(TextData.self, forKey: .moreTitle),
            levelHint: container.lenient(TextData.self, forKey: .levelHint)
        )
        if droppedReplies > 0, let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics {
            diagnostics.record(
                .droppedElement,
                widgetType: Self.widgetType,
                codingPath: container.codingPath + [CodingKeys.replies as CodingKey],
                message: "Dropped \(droppedReplies) replies deeper than level \(Self.maximumDepth)"
            )
        }
    }

    /// `replies` sitting at `level`, without anything past `maximumDepth`. A thread
    /// nested as a reply counts from the level it sits at.
    static func limit(_ replies: [FlowThreadReply], fromLevel level: Int, dropped: inout Int) -> [FlowThreadReply] {
        guard level <= maximumDepth else {
            dropped += replies.reduce(0) { $0 + $1.count }
            return []
        }
        var kept: [FlowThreadReply] = []
        for reply in replies {
            kept.append(FlowThreadReply(
                widget: limitNested(reply.widget, atLevel: level, dropped: &dropped),
                replies: limit(reply.replies, fromLevel: level + 1, dropped: &dropped),
                connector: reply.connector
            ))
        }
        return kept
    }

    private static func limitNested(_ widget: AnyWidget, atLevel level: Int, dropped: inout Int) -> AnyWidget {
        guard let nested = widget.content as? FlowThreadContent else { return widget }
        let replies = limit(nested.replies, fromLevel: level + 1, dropped: &dropped)
        return AnyWidget(
            id: widget.id,
            type: widget.type,
            layout: widget.layout,
            actions: widget.actions,
            tracking: widget.tracking,
            content: FlowThreadContent(
                root: nested.root,
                replies: replies,
                connector: nested.connector,
                divider: nested.divider,
                collapsible: nested.collapsible,
                initiallyCollapsed: nested.initiallyCollapsed,
                repliesPadding: nested.repliesPadding,
                chevronColor: nested.chevronColor,
                collapseAfter: nested.collapseAfter,
                moreTitle: nested.moreTitle,
                levelHint: nested.levelHint
            )
        )
    }
}

/// One reply in a thread: a widget, the replies to it, and optionally the geometry
/// of the lines that hang from it.
///
/// ```jsonc
/// { "widget": { "type": "title_block", "data": { "title": "Agreed" } }, "replies": [ ] }
/// ```
public struct FlowThreadReply: Decodable, Sendable {
    /// The reply's row. Any registered widget type.
    public let widget: AnyWidget
    /// Replies to this reply, one level deeper.
    public let replies: [FlowThreadReply]
    /// Geometry for the lines from this reply to its replies, over what it inherits.
    public let connector: FlowThreadConnectorOverride?

    private enum CodingKeys: String, CodingKey {
        case widget
        case replies
        case connector
    }

    /// Creates a reply.
    public init(widget: AnyWidget, replies: [FlowThreadReply] = [], connector: FlowThreadConnectorOverride? = nil) {
        self.widget = widget
        self.replies = replies
        self.connector = connector
    }

    /// `widget` is required, so a reply without one is dropped by the list it is in.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            widget: try container.decode(AnyWidget.self, forKey: .widget),
            replies: container.lenient(LossyArray<FlowThreadReply>.self, forKey: .replies)?.elements ?? [],
            connector: container.lenient(FlowThreadConnectorOverride.self, forKey: .connector)
        )
    }

    /// This reply and every reply under it, those of a nested thread included.
    var count: Int {
        let nested = (widget.content as? FlowThreadContent)?.replies.reduce(0) { $0 + $1.count } ?? 0
        return 1 + nested + replies.reduce(0) { $0 + $1.count }
    }
}
