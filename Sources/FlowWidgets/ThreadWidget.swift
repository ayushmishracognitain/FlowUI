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
/// own element, in reading order, with its level as a hint.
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
///     "collapse_after": 3,
///     "more_title": "Show {count} more replies",
///     "level_hint": "Reply, level {level}"
///   }
/// }
/// ```
public struct ThreadContent: WidgetContent {
    public static let widgetType = "thread"
    /// The deepest level a reply may sit at; the root is level 0. Deeper replies are
    /// dropped and reported to `DecodeDiagnostics`.
    public static let maximumDepth = 4

    /// The top row every reply hangs from. Required: a thread without it is malformed.
    public let root: AnyWidget
    /// The direct replies to the root, each with its own replies.
    public let replies: [ThreadReply]
    /// The lines and their geometry.
    public let connector: ThreadConnectorStyle
    /// An optional line between rows, starting `insets.left` from each row's leading edge.
    public let divider: SeparatorData?
    /// How many replies each level shows before a row that reveals the rest. `nil` shows all.
    public let collapseAfter: Int?
    /// The text of that row; `{count}` becomes the number of hidden replies.
    public let moreTitle: TextData?
    /// The VoiceOver hint on each reply; `{level}` becomes its level, 1 for a direct reply.
    public let levelHint: String?

    private enum CodingKeys: String, CodingKey {
        case root
        case replies
        case connector
        case divider
        case collapseAfter = "collapse_after"
        case moreTitle = "more_title"
        case levelHint = "level_hint"
    }

    /// Creates a thread. Replies deeper than `maximumDepth` are dropped.
    public init(
        root: AnyWidget,
        replies: [ThreadReply] = [],
        connector: ThreadConnectorStyle = ThreadConnectorStyle(),
        divider: SeparatorData? = nil,
        collapseAfter: Int? = nil,
        moreTitle: TextData? = nil,
        levelHint: String? = nil
    ) {
        var dropped = 0
        self.root = root
        self.replies = replies.map { $0.limited(toLevel: 1, dropped: &dropped) }
        self.connector = connector
        self.divider = divider
        self.collapseAfter = collapseAfter.flatMap { $0 >= 0 ? $0 : nil }
        self.moreTitle = moreTitle
        self.levelHint = levelHint
    }

    /// `root` is the one required key. Everything else is optional and lenient: a
    /// value of the wrong shape falls back to its default, and a reply that cannot
    /// be decoded is dropped while its siblings stay.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let replies = container.lenient(LossyArray<ThreadReply>.self, forKey: .replies)?.elements ?? []
        self.init(
            root: try container.decode(AnyWidget.self, forKey: .root),
            replies: replies,
            connector: container.lenient(ThreadConnectorStyle.self, forKey: .connector) ?? ThreadConnectorStyle(),
            divider: container.lenient(SeparatorData.self, forKey: .divider),
            collapseAfter: container.lenient(Int.self, forKey: .collapseAfter),
            moreTitle: container.lenient(TextData.self, forKey: .moreTitle),
            levelHint: container.lenient(String.self, forKey: .levelHint)
        )
        let kept = self.replies.reduce(0) { $0 + $1.count }
        let sent = replies.reduce(0) { $0 + $1.count }
        if sent > kept, let diagnostics = decoder.userInfo[.flowDiagnostics] as? DecodeDiagnostics {
            diagnostics.record(
                .droppedElement,
                widgetType: Self.widgetType,
                codingPath: container.codingPath + [CodingKeys.replies as CodingKey],
                message: "Dropped \(sent - kept) replies deeper than level \(Self.maximumDepth)"
            )
        }
    }
}

/// One reply in a thread: a widget and the replies to it.
///
/// ```jsonc
/// { "widget": { "type": "title_block", "data": { "title": "Agreed" } }, "replies": [ ] }
/// ```
public struct ThreadReply: Decodable, Sendable {
    /// The reply's row. Any registered widget type.
    public let widget: AnyWidget
    /// Replies to this reply, one level deeper.
    public let replies: [ThreadReply]

    private enum CodingKeys: String, CodingKey {
        case widget
        case replies
    }

    /// Creates a reply.
    public init(widget: AnyWidget, replies: [ThreadReply] = []) {
        self.widget = widget
        self.replies = replies
    }

    /// `widget` is required, so a reply without one is dropped by the list it is in.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            widget: try container.decode(AnyWidget.self, forKey: .widget),
            replies: container.lenient(LossyArray<ThreadReply>.self, forKey: .replies)?.elements ?? []
        )
    }

    /// This reply and every reply under it.
    var count: Int {
        1 + replies.reduce(0) { $0 + $1.count }
    }

    /// The reply sitting at `level`, without replies past `ThreadContent.maximumDepth`.
    func limited(toLevel level: Int, dropped: inout Int) -> ThreadReply {
        guard level < ThreadContent.maximumDepth else {
            dropped += count - 1
            return ThreadReply(widget: widget)
        }
        var kept: [ThreadReply] = []
        for reply in replies {
            kept.append(reply.limited(toLevel: level + 1, dropped: &dropped))
        }
        return ThreadReply(widget: widget, replies: kept)
    }
}

/// Where an elbow meets a reply.
///
/// A struct with static members rather than an enum, so a later version can add an
/// anchor without breaking an exhaustive `switch` in a host. An unknown string
/// decodes as `center`.
public struct ThreadRowAnchor: RawRepresentable, Hashable, Sendable {
    /// The anchor's JSON string.
    public let rawValue: String

    /// Creates an anchor from its JSON string.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The vertical centre of the row, plus `anchor_offset`. Right for rows whose
    /// avatar is centred, whatever their height.
    public static let center = ThreadRowAnchor(rawValue: "center")
    /// The top of the row, plus `anchor_offset`. Right for rows whose avatar sits
    /// at the top while text below it grows, such as a long comment.
    public static let top = ThreadRowAnchor(rawValue: "top")
}

/// The geometry and colour of a thread's lines. Every key is optional.
///
/// Every x is measured from the leading edge of a row, and every row sits
/// `indent` points further in than its parent. A parent's line runs at
/// `line_offset` inside the parent, from `line_start` below the parent's anchor
/// down to the last child's elbow; each elbow leaves the line with a corner of
/// `elbow_radius` and stops `elbow_end` inside the child.
public struct ThreadConnectorStyle: Decodable, Hashable, Sendable {
    /// The line colour. The theme's separator colour when absent.
    public var color: ColorData?
    /// The stroke width in points. Default 1.
    public var width: Double
    /// How much further in each level starts than its parent, in points. Default 28.
    public var indent: Double
    /// The x of a parent's line from the parent's leading edge, usually the centre
    /// of its avatar. Default 20.
    public var lineOffset: Double
    /// How far below the parent's anchor the line starts, usually half its avatar,
    /// so the line leaves from under the avatar. Default 0.
    public var lineStart: Double
    /// Where an elbow stops, from the child's leading edge, usually the left edge of
    /// its avatar. Default 0.
    public var elbowEnd: Double
    /// The radius of the elbow's corner, measured on the stroke's centre line; 0 is
    /// a square corner. Default 8.
    public var elbowRadius: Double
    /// Where an elbow meets a reply. Default `center`.
    public var rowAnchor: ThreadRowAnchor
    /// Moves every reply's anchor down by this many points (up when negative). Default 0.
    public var anchorOffset: Double

    private static let knownAnchors: Set<ThreadRowAnchor> = [.center, .top]

    private enum CodingKeys: String, CodingKey {
        case color
        case width
        case indent
        case lineOffset = "line_offset"
        case lineStart = "line_start"
        case elbowEnd = "elbow_end"
        case elbowRadius = "elbow_radius"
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
        rowAnchor: ThreadRowAnchor = .center,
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
        let defaults = ThreadConnectorStyle()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func length(_ key: CodingKeys, _ fallback: Double, allowsZero: Bool = true) -> Double {
            guard let value = container.lenient(Double.self, forKey: key), value.isFinite else { return fallback }
            return value > 0 || (allowsZero && value == 0) ? value : fallback
        }
        let anchor = container.lenient(String.self, forKey: .rowAnchor)
            .map { ThreadRowAnchor(rawValue: $0.lowercased()) }
        self.init(
            color: container.lenient(ColorData.self, forKey: .color),
            width: length(.width, defaults.width, allowsZero: false),
            indent: length(.indent, defaults.indent, allowsZero: false),
            lineOffset: length(.lineOffset, defaults.lineOffset),
            lineStart: length(.lineStart, defaults.lineStart),
            elbowEnd: length(.elbowEnd, defaults.elbowEnd),
            elbowRadius: length(.elbowRadius, defaults.elbowRadius),
            rowAnchor: anchor.flatMap { Self.knownAnchors.contains($0) ? $0 : nil } ?? defaults.rowAnchor,
            anchorOffset: container.lenient(Double.self, forKey: .anchorOffset).flatMap { $0.isFinite ? $0 : nil }
                ?? defaults.anchorOffset
        )
    }
}

/// Renders a `thread`: the root, then each reply under its parent, with lines.
public struct ThreadWidget: WidgetView {
    private let content: ThreadContent
    private let context: WidgetContext

    @Environment(\.flowRegistry) private var registry
    @Environment(\.flowTheme) private var theme

    /// Creates the view for a decoded thread.
    public init(content: ThreadContent, context: WidgetContext) {
        self.content = content
        self.context = context
    }

    public var body: some View {
        let rows = ThreadRows.rows(
            root: content.root,
            replies: content.replies,
            collapseAfter: content.collapseAfter,
            isExpanded: isExpanded,
            isShown: isShown
        )
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                rowView(row, isLast: index == rows.count - 1)
                    .anchorPreference(key: ThreadRowFrames.self, value: .bounds) { [index: $0] }
            }
        }
        .overlayPreferenceValue(ThreadRowFrames.self) { anchors in
            GeometryReader { proxy in
                let slots = anchors.reduce(into: [Int: ThreadGeometry.Slot]()) { slots, entry in
                    guard rows.indices.contains(entry.key) else { return }
                    let row = rows[entry.key]
                    let frame = proxy[entry.value]
                    slots[entry.key] = ThreadGeometry.Slot(
                        depth: row.depth,
                        parent: row.parent,
                        isMore: row.isMore,
                        minY: frame.minY,
                        height: frame.height
                    )
                }
                ThreadGeometry.path(for: ThreadGeometry.connectors(slots: slots, style: content.connector))
                    .stroke(lineColor, style: lineStyle)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func rowView(_ row: ThreadRow, isLast: Bool) -> some View {
        Group {
            switch row.kind {
            case .widget(let widget):
                WidgetRowView(widget)
            case let .more(parentID, hidden):
                moreRow(parentID: parentID, hidden: hidden)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if let divider = content.divider, !isLast {
                FlowSeparator(divider).accessibilityHidden(true)
            }
        }
        .padding(.leading, CGFloat(row.depth) * CGFloat(content.connector.indent))
        .modifier(LevelHint(text: row.depth > 0 && !row.isMore ? levelHint(row.depth) : nil))
    }

    private func moreRow(parentID: String, hidden: Int) -> some View {
        let title = content.moreTitle ?? TextData(text: "Show {count} more")
        return Button {
            withAnimation(.spring(duration: 0.3)) {
                context.state.set(true, widgetID: context.widgetID, key: Self.expandedKey(parentID))
            }
        } label: {
            Text(title.text.replacingOccurrences(of: "{count}", with: String(hidden)))
                .font(theme.font(title.font, fallback: .subheadline.weight(.semibold)))
                .foregroundStyle(theme.color(title.color, fallback: theme.defaults.accentColor))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(content.connector.elbowEnd))
    }

    // MARK: State and lookups

    /// The key under the thread's widget id that records a revealed level.
    static func expandedKey(_ parentID: String) -> String {
        "expanded.\(parentID)"
    }

    private func isExpanded(_ parentID: String) -> Bool {
        context.state.value(widgetID: context.widgetID, key: Self.expandedKey(parentID)) ?? false
    }

    /// Unknown and malformed rows render nothing in release builds, so they leave
    /// the thread there rather than leaving a line pointing at an empty row.
    private func isShown(_ widget: AnyWidget) -> Bool {
        guard registry.unknownPolicy == .skip else { return true }
        return !(widget.content is UnknownWidgetContent || widget.content is MalformedWidgetContent)
    }

    private func levelHint(_ level: Int) -> String {
        (content.levelHint ?? "Reply, level {level}").replacingOccurrences(of: "{level}", with: String(level))
    }

    private var lineStyle: StrokeStyle {
        StrokeStyle(lineWidth: CGFloat(content.connector.width), lineJoin: .miter)
    }

    private var lineColor: Color {
        theme.color(content.connector.color, fallback: theme.defaults.separatorColor)
    }
}

/// Each row's bounds by row index, read back once layout is done to draw the lines.
private struct ThreadRowFrames: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]

    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Adds a VoiceOver hint when there is one.
private struct LevelHint: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content.accessibilityHint(Text(text))
        } else {
            content
        }
    }
}

extension KeyedDecodingContainer {
    /// Decodes an optional key that must never fail its parent: a missing key or a
    /// value of the wrong shape is `nil`.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
