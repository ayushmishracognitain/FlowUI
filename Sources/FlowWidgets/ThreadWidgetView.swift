import SwiftUI
import FlowCore
import FlowRender

/// Renders a `thread`: the root, then each reply under its parent, with lines.
///
/// When the thread is `collapsible`, every row with replies opens and closes them
/// the way an `accordion` does, with the same spring, and a chevron at its
/// trailing edge points towards that edge when closed and down when open. The
/// chevron sits in a 44 point strip added to the trailing side of the row's own
/// padding, so the row's background runs under it. The strip and the chevron grow
/// with the user's text size. With Reduce Motion on, rows open, close and appear
/// at once, without the spring.
///
/// - The root is the toggle as a whole. Its own `tap` action is ignored, so a root
///   that also draws its own chevron should turn it off.
/// - A reply with replies keeps its own actions. Without a `tap` action it opens
///   and closes as a whole; with one, only the chevron opens and closes it.
///
/// VoiceOver hears the state as "Expanded" or "Collapsed" with a hint to toggle,
/// and focus stays on the row. The open state is kept in the page's widget state
/// under the thread's id and the row's path, so it survives a fold, a rotation and
/// scrolling away. Each row's widget keeps its own widget state in a scope of the
/// thread's id and the row's path, so a reply id that repeats in another thread
/// or elsewhere on the page never shares state with it.
///
/// A closed row has no line under it. Rows that come and go fade while the rows
/// around them move, and the lines move and fade with them in the same animation,
/// so a line never points at a row that is not on screen.
public struct FlowThreadWidget: WidgetView {
    private let content: FlowThreadContent
    private let context: WidgetContext

    @Environment(\.flowRegistry) private var registry
    @Environment(\.flowTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusedRow: ThreadRowID?
    /// The width of the chevron strip at the user's text size.
    @ScaledMetric(relativeTo: .body) private var toggleStripWidth = FlowThreadWidget.toggleWidth
    /// The chevron's point size at the user's text size.
    @ScaledMetric(relativeTo: .body) private var chevronPointSize = CGFloat(FlowThreadWidget.chevronSize)

    /// The animation an `accordion` opens and closes with.
    static let animation = Animation.spring(duration: 0.3)
    /// The width of the strip that holds a row's open and close chevron, at the
    /// default text size. It grows with the user's text size.
    static let toggleWidth: Double = 44
    /// The chevron's point size at the default text size. It grows with the user's text size.
    static let chevronSize: Double = 13

    /// How rows open, close and appear: the `accordion` spring, or no animation
    /// with Reduce Motion on, since the spring moves every row below.
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// The text of a "more" row for `count` hidden replies when the payload sends
    /// no `more_title`, from the module's strings tables. The plural rule lives in
    /// `Localizable.stringsdict`, so each language inflects it its own way.
    static func defaultMoreTitle(count: Int) -> String {
        String(
            localized: "Show \(count) more",
            bundle: .module,
            comment: "Thread row that reveals hidden replies. The number is how many are hidden."
        )
    }

    /// The text of a "more" row: the payload's `more_title` with `{count}` filled
    /// in, else the localized default for `count`.
    static func moreTitleText(_ moreTitle: TextData?, count: Int) -> String {
        guard let moreTitle else { return defaultMoreTitle(count: count) }
        return moreTitle.text.replacingOccurrences(of: "{count}", with: String(count))
    }

    /// What VoiceOver says for a closed row with replies.
    static var collapsedValue: String {
        String(
            localized: "Collapsed",
            bundle: .module,
            comment: "Accessibility value of a thread row whose replies are hidden."
        )
    }

    /// What VoiceOver says for an open row with replies.
    static var expandedValue: String {
        String(
            localized: "Expanded",
            bundle: .module,
            comment: "Accessibility value of a thread row whose replies show."
        )
    }

    /// The hint VoiceOver gives for a row, or its chevron, that opens and closes replies.
    static var toggleHint: String {
        String(
            localized: "Shows or hides the replies",
            bundle: .module,
            comment: "Accessibility hint of a thread row, or its chevron, that opens and closes its replies."
        )
    }

    /// The label VoiceOver reads for the chevron of a reply that has its own tap action.
    static var repliesLabel: String {
        String(
            localized: "Replies",
            bundle: .module,
            comment: "Accessibility label of the chevron that opens and closes a thread reply's own replies."
        )
    }

    /// What VoiceOver says for a reply's container when the payload sends no
    /// `level_hint`, from the module's strings table. `{level}` stays in every translation.
    static var defaultLevelHint: String {
        String(
            localized: "Reply, level {level}",
            bundle: .module,
            comment: "Spoken label of a thread reply. {level} is its depth, 1 for a direct reply; keep it as is."
        )
    }

    /// Creates the view for a decoded thread.
    public init(content: FlowThreadContent, context: WidgetContext) {
        self.content = content
        self.context = context
    }

    /// The rows in a stack, with the lines drawn over them once they are measured.
    public var body: some View {
        let rows = ThreadRows.rows(
            root: content.root,
            replies: content.replies,
            style: content.connector,
            rules: rules
        )
        let open = rows.count > 1
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                rowView(row, isLast: index == rows.count - 1)
                    .anchorPreference(key: ThreadRowFrames.self, value: .bounds) { [row.id: $0] }
                    .padding(.top, index == 1 ? CGFloat(content.repliesPadding?.top ?? 0) : 0)
                    .transition(.opacity)
            }
            if open, let bottom = content.repliesPadding?.bottom, bottom > 0 {
                Color.clear.frame(height: CGFloat(bottom))
            }
        }
        .overlayPreferenceValue(ThreadRowFrames.self) { anchors in
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    ForEach(linePieces(rows: rows, anchors: anchors, proxy: proxy)) { piece in
                        ThreadPieceShape(piece: piece.piece)
                            .stroke(lineColor, style: lineStyle)
                            .transition(.opacity)
                    }
                }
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
                if content.collapsible && row.hasReplies {
                    toggleRow(widget, row: row)
                } else {
                    WidgetRowView(widget)
                        .modifier(RevealFocus(focus: $focusedRow, row: row.id, isOn: content.collapseAfter != nil))
                }
            case let .more(hidden, firstHidden):
                moreRow(row, hidden: hidden, firstHidden: firstHidden)
            }
        }
        .environment(\.flowStateStore, context.state.scoped(Self.stateScope(threadID: context.widgetID, row: row.id)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if let divider = content.divider, !isLast {
                FlowSeparator(divider).accessibilityHidden(true)
            }
        }
        .padding(.leading, row.leading)
        .modifier(LevelLabel(text: row.depth > 0 && !row.isMore ? levelText(row.depth) : nil))
    }

    @ViewBuilder
    private func toggleRow(_ widget: AnyWidget, row: ThreadRow) -> some View {
        let shown = Self.toggleWidget(widget, isRoot: row.parent == nil, stripWidth: toggleStripWidth)
        let trailing = CGFloat(widget.layout.padding?.right ?? 0)
        let state = Text(verbatim: row.isCollapsed ? Self.collapsedValue : Self.expandedValue)
        if Self.togglesAsWhole(widget, isRoot: row.parent == nil) {
            WidgetRowView(shown)
                .overlay(alignment: .trailing) {
                    chevron(collapsed: row.isCollapsed)
                        .accessibilityHidden(true)
                        .padding(.trailing, trailing)
                }
                .contentShape(Rectangle())
                .onTapGesture { toggle(row) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityValue(state)
                .accessibilityHint(Text(verbatim: Self.toggleHint))
                .accessibilityAction { toggle(row) }
                .modifier(RevealFocus(focus: $focusedRow, row: row.id, isOn: content.collapseAfter != nil))
        } else {
            WidgetRowView(shown)
                .modifier(RevealFocus(focus: $focusedRow, row: row.id, isOn: content.collapseAfter != nil))
                .overlay(alignment: .trailing) {
                    Button {
                        toggle(row)
                    } label: {
                        chevron(collapsed: row.isCollapsed)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: Self.repliesLabel))
                    .accessibilityValue(state)
                    .accessibilityHint(Text(verbatim: Self.toggleHint))
                    .padding(.trailing, trailing)
                }
        }
    }

    /// Points towards the trailing edge when closed and turns to point down when open.
    private func chevron(collapsed: Bool) -> some View {
        Image(systemName: "chevron.forward")
            .font(.system(size: chevronPointSize, weight: .semibold))
            .foregroundStyle(theme.color(content.chevronColor, fallback: theme.defaults.secondaryTextColor))
            .rotationEffect(.degrees(Self.chevronAngle(collapsed: collapsed, layoutDirection: layoutDirection)))
            .frame(width: CGFloat(toggleStripWidth), height: CGFloat(toggleStripWidth))
            .contentShape(Rectangle())
    }

    private func moreRow(_ row: ThreadRow, hidden: Int, firstHidden: ThreadRowID) -> some View {
        let title = content.moreTitle
        return Button {
            withAnimation(Self.animation(reduceMotion: reduceMotion)) {
                context.state.set(true, widgetID: context.widgetID, key: Self.revealKey(parentOf: row.id))
            }
            Task { @MainActor in focusedRow = firstHidden }
        } label: {
            Text(verbatim: Self.moreTitleText(title, count: hidden))
                .font(theme.font(title?.font, fallback: .subheadline.weight(.semibold)))
                .foregroundStyle(theme.color(title?.color, fallback: theme.defaults.accentColor))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(row.lineStyle.elbowEnd))
    }

    private func toggle(_ row: ThreadRow) {
        withAnimation(Self.animation(reduceMotion: reduceMotion)) {
            context.state.set(!row.isCollapsed, widgetID: context.widgetID, key: Self.collapseKey(row.id))
        }
    }

    // MARK: Rules a test can read

    /// The chevron's rotation in degrees: 0 points towards the trailing edge, and
    /// open turns it to point down, clockwise in left to right and the other way
    /// in right to left, where the symbol itself is mirrored.
    static func chevronAngle(collapsed: Bool, layoutDirection: LayoutDirection) -> Double {
        guard !collapsed else { return 0 }
        return layoutDirection == .rightToLeft ? -90 : 90
    }

    /// Whether the whole row opens and closes its replies: always for the root,
    /// and for a reply that has no `tap` action of its own.
    static func togglesAsWhole(_ widget: AnyWidget, isRoot: Bool) -> Bool {
        isRoot || widget.actions.tap == nil
    }

    /// The row as the thread shows it when it opens and closes: `stripWidth` more
    /// trailing padding (the chevron strip at the user's text size), so its
    /// background runs under the chevron and its content stays clear of it, and
    /// for the root no `tap` action, since the row is the toggle.
    static func toggleWidget(_ widget: AnyWidget, isRoot: Bool, stripWidth: Double = toggleWidth) -> AnyWidget {
        var layout = widget.layout
        var padding = layout.padding ?? .zero
        padding.right += stripWidth
        layout.padding = padding
        var actions = widget.actions
        if isRoot {
            actions.all["tap"] = nil
        }
        return AnyWidget(
            id: widget.id,
            type: widget.type,
            layout: layout,
            actions: actions,
            tracking: widget.tracking,
            content: widget.content
        )
    }

    /// The scope of the widget state of one row's widget: the thread's id and the
    /// row's path. Ids inside a thread are not made unique on the page, so two
    /// threads, or a thread and the page, may repeat one; scoped, each keeps its
    /// own state. The widget still sees, and sends with its actions, its own id.
    static func stateScope(threadID: String, row: ThreadRowID) -> String {
        ["thread", threadID, row.key].joined(separator: "\u{1F}")
    }

    /// The key under the thread's widget id that records whether a row is closed.
    static func collapseKey(_ row: ThreadRowID) -> String {
        "collapsed.\(row.key)"
    }

    /// The key under the thread's widget id that records revealed replies of the
    /// row a "more" row belongs to.
    static func revealKey(parentOf moreRow: ThreadRowID) -> String {
        "revealed.\(ThreadRowID(steps: moreRow.steps, isMore: false).key)"
    }

    /// Unknown and malformed rows render nothing in release builds, so they leave
    /// the thread there rather than leaving a line pointing at an empty row.
    static func isShown(_ widget: AnyWidget, policy: UnknownWidgetPolicy) -> Bool {
        guard policy == .skip else { return true }
        return !(widget.content is UnknownWidgetContent || widget.content is MalformedWidgetContent)
    }

    /// What decides which rows show, read from the page's widget state.
    static func rules(for content: FlowThreadContent, state: WidgetStateStore, widgetID: String,
                      policy: UnknownWidgetPolicy) -> ThreadRows.Rules {
        let startsCollapsed = content.initiallyCollapsed
        return ThreadRows.Rules(
            collapseAfter: content.collapseAfter,
            collapsible: content.collapsible,
            isCollapsed: { id, isRoot in
                MainActor.assumeIsolated {
                    state.value(widgetID: widgetID, key: collapseKey(id)) ?? (isRoot && startsCollapsed)
                }
            },
            isRevealed: { id in
                MainActor.assumeIsolated {
                    state.value(widgetID: widgetID, key: revealKey(parentOf: id.more)) ?? false
                }
            },
            isShown: { isShown($0, policy: policy) }
        )
    }

    private var rules: ThreadRows.Rules {
        Self.rules(for: content, state: context.state, widgetID: context.widgetID, policy: registry.unknownPolicy)
    }

    private func levelText(_ level: Int) -> String {
        (content.levelHint?.text ?? Self.defaultLevelHint).replacingOccurrences(of: "{level}", with: String(level))
    }

    // MARK: Lines

    private func linePieces(
        rows: [ThreadRow],
        anchors: [ThreadRowID: Anchor<CGRect>],
        proxy: GeometryProxy
    ) -> [LinePiece] {
        var slots: [Int: ThreadGeometry.Slot] = [:]
        for (index, row) in rows.enumerated() {
            guard let anchor = anchors[row.id] else { continue }
            let frame = proxy[anchor]
            slots[index] = ThreadGeometry.Slot(
                parent: row.parent,
                leading: row.leading,
                minY: frame.minY,
                height: frame.height,
                anchor: row.isMore ? .center : content.connector.rowAnchor,
                anchorOffset: row.isMore ? 0 : CGFloat(content.connector.anchorOffset),
                lineStyle: row.lineStyle
            )
        }
        return ThreadGeometry.pieces(for: ThreadGeometry.connectors(slots: slots)).map {
            LinePiece(id: rows[$0.child].id, piece: $0)
        }
    }

    private var lineStyle: StrokeStyle {
        StrokeStyle(lineWidth: CGFloat(content.connector.width), lineJoin: .miter)
    }

    private var lineColor: Color {
        theme.color(content.connector.color, fallback: theme.defaults.separatorColor)
    }
}

/// The lines to one child, identified by the child's row.
private struct LinePiece: Identifiable {
    let id: ThreadRowID
    let piece: ThreadGeometry.Piece
}

/// Draws one piece and animates its numbers, so a line moves with the rows it
/// joins when they move.
private struct ThreadPieceShape: Shape {
    var piece: ThreadGeometry.Piece

    var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(piece.x, piece.startY),
                AnimatablePair(AnimatablePair(piece.elbow.y, piece.elbow.endX), piece.elbow.radius)
            )
        }
        set {
            piece = ThreadGeometry.Piece(
                child: piece.child,
                x: newValue.first.first,
                startY: newValue.first.second,
                elbow: ThreadGeometry.Elbow(
                    child: piece.elbow.child,
                    y: newValue.second.first.first,
                    endX: newValue.second.first.second,
                    radius: newValue.second.second
                ),
                isLast: piece.isLast
            )
        }
    }

    func path(in rect: CGRect) -> Path {
        piece.path
    }
}

/// Each row's bounds by row id, read back once layout is done to draw the lines.
private struct ThreadRowFrames: PreferenceKey {
    static let defaultValue: [ThreadRowID: Anchor<CGRect>] = [:]

    static func reduce(value: inout [ThreadRowID: Anchor<CGRect>], nextValue: () -> [ThreadRowID: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Lets VoiceOver move to a reply that a "more" row just revealed. Only threads
/// that hold replies back carry it, since nothing else moves focus.
private struct RevealFocus: ViewModifier {
    let focus: AccessibilityFocusState<ThreadRowID?>.Binding
    let row: ThreadRowID
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityFocused(focus, equals: row)
        } else {
            content
        }
    }
}

/// Makes a reply a container VoiceOver names by its level, with the reply's own
/// elements inside it.
private struct LevelLabel: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(text))
        } else {
            content
        }
    }
}
