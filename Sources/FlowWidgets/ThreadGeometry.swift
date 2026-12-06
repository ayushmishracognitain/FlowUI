import SwiftUI
import FlowCore

/// A row's place in the thread: the widget ids from the root down to it.
///
/// Identity follows the content, not the position, so a reply inserted above
/// another is a new row and the rows after it keep their state. A sibling that
/// repeats an id is told apart by how many times the id came before it.
struct ThreadRowID: Hashable {
    /// One widget on the way down.
    struct Step: Hashable {
        let id: String
        /// 0 for the first sibling with this id, 1 for the second, and so on.
        let occurrence: Int
    }

    let steps: [Step]
    /// Whether this is the row that reveals the replies held back under `steps`.
    let isMore: Bool

    static func root(_ id: String) -> ThreadRowID {
        ThreadRowID(steps: [Step(id: id, occurrence: 0)], isMore: false)
    }

    func child(_ id: String, occurrence: Int) -> ThreadRowID {
        ThreadRowID(steps: steps + [Step(id: id, occurrence: occurrence)], isMore: false)
    }

    /// The row that reveals this row's held back replies.
    var more: ThreadRowID {
        ThreadRowID(steps: steps, isMore: true)
    }

    /// An unambiguous string for the widget state store: `/` and `#` inside an id
    /// are escaped, so no two paths share a key.
    var key: String {
        let path = steps.map { step in
            let id = step.id
                .replacingOccurrences(of: "%", with: "%25")
                .replacingOccurrences(of: "/", with: "%2F")
                .replacingOccurrences(of: "#", with: "%23")
            return step.occurrence == 0 ? id : "\(id)#\(step.occurrence)"
        }
        .joined(separator: "/")
        return isMore ? path + "#more" : path
    }
}

/// One visible row of a thread, in reading order: the root, a reply, or the row
/// that reveals replies held back by `collapse_after`.
struct ThreadRow: Identifiable {
    /// What the row shows.
    enum Kind {
        /// A widget from the payload: the root or a reply.
        case widget(AnyWidget)
        /// The row that reveals `hidden` more replies, the first of them `firstHidden`.
        case more(hidden: Int, firstHidden: ThreadRowID)
    }

    let id: ThreadRowID
    let kind: Kind
    /// 0 for the root, 1 for its direct replies, and so on.
    let depth: Int
    /// The index of the row this one hangs from, `nil` for the root.
    let parent: Int?
    /// The row's leading edge from the thread's leading edge.
    let leading: CGFloat
    /// The geometry of the lines that hang from this row.
    let lineStyle: FlowThreadConnectorStyle
    /// Whether the row has replies to show or hide.
    let hasReplies: Bool
    /// Whether those replies are hidden.
    let isCollapsed: Bool

    var isMore: Bool {
        if case .more = kind { return true }
        return false
    }
}

/// Turns the reply tree into the flat list of rows a thread shows.
enum ThreadRows {
    /// What decides which rows show.
    struct Rules {
        /// The replies shown per parent before a "more" row, `nil` for all.
        var collapseAfter: Int?
        /// Whether rows with replies open and close.
        var collapsible = false
        /// Whether a row's replies are hidden; the flag says whether it is the root.
        var isCollapsed: (ThreadRowID, Bool) -> Bool = { _, _ in false }
        /// Whether the replies held back under a row were revealed.
        var isRevealed: (ThreadRowID) -> Bool = { _ in false }
        /// Whether a widget renders at all; a hidden reply takes its own replies
        /// with it, so no line ever points at an empty row.
        var isShown: (AnyWidget) -> Bool = { _ in true }
    }

    /// Where a row goes and how the lines from it are drawn.
    private struct Place {
        let depth: Int
        let parent: Int?
        let leading: CGFloat
        let lineStyle: FlowThreadConnectorStyle
    }

    /// The visible rows in reading order: each reply follows its parent and comes
    /// before the parent's next sibling.
    static func rows(
        root: AnyWidget,
        replies: [FlowThreadReply],
        style: FlowThreadConnectorStyle,
        rules: Rules = Rules()
    ) -> [ThreadRow] {
        guard rules.isShown(root) else { return [] }
        var rows: [ThreadRow] = []

        func append(_ widget: AnyWidget, id: ThreadRowID, replies: [FlowThreadReply], at place: Place) {
            let (depth, parent, leading, lineStyle) = (place.depth, place.parent, place.leading, place.lineStyle)
            let shown = replies.filter { rules.isShown($0.widget) }
            let collapsed = rules.collapsible && !shown.isEmpty && rules.isCollapsed(id, parent == nil)
            rows.append(ThreadRow(
                id: id, kind: .widget(widget), depth: depth, parent: parent, leading: leading,
                lineStyle: lineStyle, hasReplies: !shown.isEmpty, isCollapsed: collapsed
            ))
            guard !collapsed else { return }
            let index = rows.count - 1
            let childLeading = leading + CGFloat(lineStyle.indent)
            var limit = shown.count
            if let collapseAfter = rules.collapseAfter, !rules.isRevealed(id) {
                limit = min(limit, collapseAfter)
            }
            var seen: [String: Int] = [:]
            var childIDs: [ThreadRowID] = []
            for reply in shown {
                let occurrence = seen[reply.widget.id, default: 0]
                seen[reply.widget.id] = occurrence + 1
                childIDs.append(id.child(reply.widget.id, occurrence: occurrence))
            }
            for (reply, childID) in zip(shown, childIDs).prefix(limit) {
                append(reply.widget, id: childID, replies: reply.replies, at: Place(
                    depth: depth + 1, parent: index, leading: childLeading,
                    lineStyle: lineStyle.applying(reply.connector)
                ))
            }
            if shown.count > limit {
                rows.append(ThreadRow(
                    id: id.more, kind: .more(hidden: shown.count - limit, firstHidden: childIDs[limit]),
                    depth: depth + 1, parent: index, leading: childLeading,
                    lineStyle: lineStyle, hasReplies: false, isCollapsed: false
                ))
            }
        }

        append(root, id: .root(root.id), replies: replies, at: Place(depth: 0, parent: nil, leading: 0, lineStyle: style))
        return rows
    }
}

/// The connector lines of a thread as plain numbers, computed from the rows'
/// measured frames so they stay right whatever height each row turns out to be.
///
/// Every x is measured from the thread's leading edge. SwiftUI mirrors the drawn
/// path in a right to left layout, so the same numbers serve both directions.
enum ThreadGeometry {
    /// Where a row sits, as measured after layout, and how its lines are drawn.
    struct Slot {
        let parent: Int?
        let leading: CGFloat
        let minY: CGFloat
        let height: CGFloat
        let anchor: FlowThreadRowAnchor
        let anchorOffset: CGFloat
        /// The geometry of the lines that hang from this row.
        let lineStyle: FlowThreadConnectorStyle

        var anchorY: CGFloat {
            ThreadGeometry.anchorY(minY: minY, height: height, anchor: anchor, offset: anchorOffset)
        }
    }

    /// The short horizontal stroke from a parent's line to one child.
    struct Elbow: Equatable {
        /// The index of the child row.
        let child: Int
        /// The child's anchor: where the stroke meets the row.
        let y: CGFloat
        /// Where the stroke stops, at or after the line.
        let endX: CGFloat
        /// The corner radius, already clamped to the room the elbow has.
        let radius: CGFloat
    }

    /// One parent's vertical line and the elbows to each of its visible children.
    struct Connector: Equatable {
        let x: CGFloat
        /// Where the vertical line starts: just below the parent's anchor, and never
        /// below the first elbow.
        let top: CGFloat
        /// In row order; the line ends at the last one.
        let elbows: [Elbow]

        /// The vertical line ends at the last child's elbow and never runs past it.
        var bottom: CGFloat { elbows.last?.y ?? top }
    }

    /// The part of the lines that belongs to one child: the stretch of the parent's
    /// line down to the child's elbow, and the elbow. It comes and goes with the
    /// child's row, and its numbers animate with the rows when they move.
    struct Piece: Equatable {
        /// The index of the child row.
        let child: Int
        let x: CGFloat
        /// Where this stretch of the line starts: the line's top, or the elbow before.
        let startY: CGFloat
        let elbow: Elbow
        /// Whether the line ends at this elbow; otherwise it runs on to the next child.
        let isLast: Bool

        /// The stretch of line and the elbow as one path.
        var path: Path {
            var path = Path()
            path.move(to: CGPoint(x: x, y: startY))
            if isLast {
                ThreadGeometry.addElbow(elbow, from: x, to: &path)
            } else {
                path.addLine(to: CGPoint(x: x, y: elbow.y))
                path.move(to: CGPoint(x: x, y: elbow.y - elbow.radius))
                ThreadGeometry.addElbow(elbow, from: x, to: &path)
            }
            return path
        }
    }

    /// The y of a row's anchor: its center or its top, moved down by `offset`.
    static func anchorY(minY: CGFloat, height: CGFloat, anchor: FlowThreadRowAnchor, offset: CGFloat) -> CGFloat {
        switch anchor {
        case .top: minY + offset
        default: minY + height / 2 + offset
        }
    }

    /// The connectors for every row that has visible children. Rows missing from
    /// `slots` (not measured yet) are skipped rather than guessed.
    static func connectors(slots: [Int: Slot]) -> [Connector] {
        var children: [Int: [Int]] = [:]
        for (index, slot) in slots {
            if let parent = slot.parent { children[parent, default: []].append(index) }
        }
        return children.keys.sorted().compactMap { parentIndex in
            guard let parent = slots[parentIndex] else { return nil }
            let style = parent.lineStyle
            let x = parent.leading + CGFloat(style.lineOffset)
            let ordered = children[parentIndex, default: []].sorted()
            guard let first = ordered.first.flatMap({ slots[$0] }) else { return nil }
            let top = min(parent.anchorY + CGFloat(style.lineStart), first.anchorY)
            var previous = top
            let elbows = ordered.compactMap { index -> Elbow? in
                guard let child = slots[index] else { return nil }
                let y = child.anchorY
                let endX = max(x, child.leading + CGFloat(style.elbowEnd))
                let radius = max(0, min(CGFloat(style.elbowRadius), endX - x, y - previous))
                previous = y
                return Elbow(child: index, y: y, endX: endX, radius: radius)
            }
            return Connector(x: x, top: top, elbows: elbows)
        }
    }

    /// Splits every connector into one piece per child, so the line to a child
    /// appears and disappears with that child's row.
    static func pieces(for connectors: [Connector]) -> [Piece] {
        connectors.flatMap { connector in
            var previous = connector.top
            return connector.elbows.enumerated().map { offset, elbow in
                defer { previous = elbow.y }
                return Piece(
                    child: elbow.child,
                    x: connector.x,
                    startY: previous,
                    elbow: elbow,
                    isLast: offset == connector.elbows.count - 1
                )
            }
        }
    }

    /// Continues the path down the line to the elbow's corner, around it, and out to its end.
    static func addElbow(_ elbow: Elbow, from x: CGFloat, to path: inout Path) {
        let corner = CGPoint(x: x, y: elbow.y)
        let end = CGPoint(x: elbow.endX, y: elbow.y)
        if elbow.radius > 0 {
            path.addArc(tangent1End: corner, tangent2End: end, radius: elbow.radius)
        } else {
            path.addLine(to: corner)
        }
        path.addLine(to: end)
    }
}
