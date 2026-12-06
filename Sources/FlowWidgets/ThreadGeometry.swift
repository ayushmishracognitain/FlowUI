import SwiftUI
import FlowCore

/// One visible row of a thread, in reading order: the root, a reply, or the row
/// that reveals replies held back by `collapse_after`.
struct ThreadRow: Identifiable {
    /// What the row shows.
    enum Kind {
        /// A widget from the payload: the root or a reply.
        case widget(AnyWidget)
        /// The row that reveals `hidden` more replies of the widget with id `parentID`.
        case more(parentID: String, hidden: Int)
    }

    /// The row's structural path, such as `0.2.more`: unique within the thread even
    /// when the backend repeats a widget id.
    let id: String
    let kind: Kind
    /// 0 for the root, 1 for its direct replies, and so on.
    let depth: Int
    /// The index of the row this one hangs from, `nil` for the root.
    let parent: Int?

    var isMore: Bool {
        if case .more = kind { return true }
        return false
    }
}

/// Turns the reply tree into the flat list of rows a thread shows.
enum ThreadRows {
    /// The visible rows in reading order: each reply follows its parent and comes
    /// before the parent's next sibling.
    ///
    /// - Parameters:
    ///   - collapseAfter: the number of replies shown per level before a "more" row,
    ///     `nil` to show every reply.
    ///   - isExpanded: whether the replies of the widget with this id were revealed.
    ///   - isShown: whether a widget renders at all; a hidden reply takes its own
    ///     replies with it, so no line ever points at an empty row.
    static func rows(
        root: AnyWidget,
        replies: [ThreadReply],
        collapseAfter: Int?,
        isExpanded: (String) -> Bool,
        isShown: (AnyWidget) -> Bool
    ) -> [ThreadRow] {
        guard isShown(root) else { return [] }
        var rows = [ThreadRow(id: "0", kind: .widget(root), depth: 0, parent: nil)]

        func visit(_ replies: [ThreadReply], parentID: String, parentIndex: Int, depth: Int, path: String) {
            let shown = replies.filter { isShown($0.widget) }
            var limit = shown.count
            if let collapseAfter, !isExpanded(parentID) {
                limit = min(limit, collapseAfter)
            }
            for (offset, reply) in shown.prefix(limit).enumerated() {
                let rowPath = "\(path).\(offset)"
                rows.append(ThreadRow(id: rowPath, kind: .widget(reply.widget), depth: depth, parent: parentIndex))
                visit(reply.replies, parentID: reply.widget.id, parentIndex: rows.count - 1, depth: depth + 1, path: rowPath)
            }
            if shown.count > limit {
                rows.append(ThreadRow(
                    id: "\(path).more",
                    kind: .more(parentID: parentID, hidden: shown.count - limit),
                    depth: depth,
                    parent: parentIndex
                ))
            }
        }

        visit(replies, parentID: root.id, parentIndex: 0, depth: 1, path: "0")
        return rows
    }
}

/// The connector lines of a thread as plain numbers, computed from the rows'
/// measured frames so they stay right whatever height each row turns out to be.
///
/// Every x is measured from the thread's leading edge. SwiftUI mirrors the drawn
/// path in a right to left layout, so the same numbers serve both directions.
enum ThreadGeometry {
    /// Where a row sits vertically, as measured after layout.
    struct Slot {
        let depth: Int
        let parent: Int?
        /// A "more" row anchors at its centre whatever the style says, because it
        /// has no avatar to line up with.
        let isMore: Bool
        let minY: CGFloat
        let height: CGFloat
    }

    /// The short horizontal stroke from a parent's line to one child.
    struct Elbow: Equatable {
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
        /// Where the vertical line starts, just below the parent's anchor.
        let top: CGFloat
        /// In row order; the line ends at the last one.
        let elbows: [Elbow]

        /// The vertical line ends at the last child's elbow and never runs past it.
        var bottom: CGFloat { elbows.last?.y ?? top }
    }

    /// The y of a row's anchor: its centre or its top, moved down by `anchor_offset`.
    static func anchorY(minY: CGFloat, height: CGFloat, anchor: ThreadRowAnchor, offset: CGFloat) -> CGFloat {
        switch anchor {
        case .top: minY + offset
        default: minY + height / 2 + offset
        }
    }

    /// The connectors for every row that has visible children. Rows missing from
    /// `slots` (not measured yet) are skipped rather than guessed.
    static func connectors(slots: [Int: Slot], style: ThreadConnectorStyle) -> [Connector] {
        var children: [Int: [Int]] = [:]
        for (index, slot) in slots {
            if let parent = slot.parent { children[parent, default: []].append(index) }
        }
        let indent = CGFloat(style.indent)
        return children.keys.sorted().compactMap { parentIndex in
            guard let parent = slots[parentIndex] else { return nil }
            let x = CGFloat(parent.depth) * indent + CGFloat(style.lineOffset)
            let parentAnchor = anchorY(of: parent, style: style)
            let ordered = children[parentIndex, default: []].sorted()
            let anchors = ordered.compactMap { slots[$0] }.map { anchorY(of: $0, style: style) }
            guard let last = anchors.last else { return nil }
            let top = min(parentAnchor + CGFloat(style.lineStart), last)
            let elbows = zip(ordered, anchors).compactMap { index, y -> Elbow? in
                guard let child = slots[index] else { return nil }
                let endX = max(x, CGFloat(child.depth) * indent + CGFloat(style.elbowEnd))
                let radius = max(0, min(CGFloat(style.elbowRadius), endX - x, y - top))
                return Elbow(y: y, endX: endX, radius: radius)
            }
            return Connector(x: x, top: top, elbows: elbows)
        }
    }

    /// One path holding every line and elbow, stroked once so a translucent
    /// colour never doubles up where an elbow leaves the line.
    static func path(for connectors: [Connector]) -> Path {
        var path = Path()
        for connector in connectors {
            guard let last = connector.elbows.last else { continue }
            path.move(to: CGPoint(x: connector.x, y: connector.top))
            addElbow(last, from: connector.x, to: &path)
            for elbow in connector.elbows.dropLast() {
                path.move(to: CGPoint(x: connector.x, y: elbow.y - elbow.radius))
                addElbow(elbow, from: connector.x, to: &path)
            }
        }
        return path
    }

    private static func anchorY(of slot: Slot, style: ThreadConnectorStyle) -> CGFloat {
        if slot.isMore {
            return anchorY(minY: slot.minY, height: slot.height, anchor: .center, offset: 0)
        }
        return anchorY(
            minY: slot.minY,
            height: slot.height,
            anchor: style.rowAnchor,
            offset: CGFloat(style.anchorOffset)
        )
    }

    /// Continues the path down the line to the elbow's corner, around it, and out to its end.
    private static func addElbow(_ elbow: Elbow, from x: CGFloat, to path: inout Path) {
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
