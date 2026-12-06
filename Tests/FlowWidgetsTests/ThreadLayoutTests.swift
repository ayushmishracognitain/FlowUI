import XCTest
import SwiftUI
import FlowCore
import FlowRender
@testable import FlowWidgets

/// Row order, row identity, open and close state, and line geometry of the
/// `thread` widget, as pure functions over numbers, plus one render that checks
/// right to left mirroring.
@MainActor
final class ThreadLayoutTests: XCTestCase {

    // MARK: - Rows

    private func reply(_ id: String, _ replies: [FlowThreadReply] = [], tap: Bool = false) -> FlowThreadReply {
        FlowThreadReply(widget: widget(id, tap: tap), replies: replies)
    }

    private func widget(_ id: String, tap: Bool = false) -> AnyWidget {
        AnyWidget(
            id: id,
            type: "title_block",
            actions: tap ? WidgetActions(all: ["tap": ActionData(type: "toast")]) : .none,
            content: TitleBlockContent(title: TextData(text: id))
        )
    }

    private func rows(_ replies: [FlowThreadReply], style: FlowThreadConnectorStyle = FlowThreadConnectorStyle(),
                      rules: ThreadRows.Rules = ThreadRows.Rules()) -> [ThreadRow] {
        ThreadRows.rows(root: widget("root"), replies: replies, style: style, rules: rules)
    }

    /// `key@depth<parent`, with `+hidden` for a "more" row.
    private func summary(_ rows: [ThreadRow]) -> [String] {
        rows.map { row in
            let place = "@\(row.depth)<\(row.parent.map(String.init) ?? "-")"
            switch row.kind {
            case .widget: return row.id.key + place
            case let .more(hidden, _): return row.id.key + "+\(hidden)" + place
            }
        }
    }

    func testRowsFollowReadingOrderWithDepthParentAndLeading() {
        let result = rows([reply("a", [reply("a1", [reply("a1x")]), reply("a2")]), reply("b")])
        XCTAssertEqual(summary(result), [
            "root@0<-", "root/a@1<0", "root/a/a1@2<1", "root/a/a1/a1x@3<2", "root/a/a2@2<1", "root/b@1<0"
        ])
        XCTAssertEqual(result.map(\.leading), [0, 28, 56, 84, 56, 28])
    }

    func testReplyGeometryAppliesToItsOwnReplies() {
        let platform = FlowThreadReply(
            widget: widget("p"),
            replies: [reply("acc")],
            connector: FlowThreadConnectorOverride(indent: 30, lineOffset: 26)
        )
        let result = rows([platform], style: FlowThreadConnectorStyle(indent: 36, lineOffset: 32))
        XCTAssertEqual(result.map(\.leading), [0, 36, 66])
        XCTAssertEqual(result.map(\.lineStyle.lineOffset), [32, 26, 26])
    }

    func testRowIdentityFollowsIdsNotPositions() {
        let before = rows([reply("a", [reply("a1")]), reply("b")])
        let after = rows([reply("new"), reply("a", [reply("a1")]), reply("b")])
        let idsBefore = Set(before.map(\.id))
        XCTAssertTrue(idsBefore.isSubset(of: Set(after.map(\.id))), "An inserted reply leaves the others' ids alone")

        let repeated = rows([reply("a"), reply("a"), reply("x/y"), reply("x%2Fy")])
        XCTAssertEqual(repeated.map(\.id.key), ["root", "root/a", "root/a#1", "root/x%2Fy", "root/x%252Fy"])
        XCTAssertEqual(Set(repeated.map(\.id)).count, repeated.count)
    }

    func testCollapseAfterShowsTheFirstRepliesAndAMoreRow() {
        let replies = [reply("a", [reply("a1"), reply("a2"), reply("a3")]), reply("b"), reply("c"), reply("d")]
        let limited = rows(replies, rules: ThreadRows.Rules(collapseAfter: 2))
        XCTAssertEqual(summary(limited), [
            "root@0<-", "root/a@1<0", "root/a/a1@2<1", "root/a/a2@2<1", "root/a#more+1@2<1", "root/b@1<0",
            "root#more+2@1<0"
        ])
        guard case let .more(_, firstHidden) = limited[6].kind else { return XCTFail("Expected a more row") }
        XCTAssertEqual(firstHidden.key, "root/c", "Revealing moves VoiceOver to the first reply that was held back")
    }

    func testHiddenReplyTakesItsRepliesWithIt() {
        let rules = ThreadRows.Rules(isShown: { $0.id != "gone" })
        let result = rows([reply("gone", [reply("child")]), reply("b")], rules: rules)
        XCTAssertEqual(summary(result), ["root@0<-", "root/b@1<0"])
        XCTAssertTrue(rows([], rules: ThreadRows.Rules(isShown: { _ in false })).isEmpty, "No root, no thread")
    }

    // MARK: - State

    private func content(
        _ replies: [FlowThreadReply],
        collapsible: Bool = true,
        collapseAfter: Int? = nil
    ) -> FlowThreadContent {
        FlowThreadContent(
            root: widget("root"),
            replies: replies,
            collapsible: collapsible,
            collapseAfter: collapseAfter
        )
    }

    @MainActor
    private func visible(_ content: FlowThreadContent, in store: WidgetStateStore, thread: String) -> [String] {
        let rules = FlowThreadWidget.rules(for: content, state: store, widgetID: thread, policy: .skip)
        return ThreadRows.rows(root: content.root, replies: content.replies, style: content.connector, rules: rules)
            .map(\.id.key)
    }

    @MainActor
    func testRevealIsKeyedByThreadIDAndPath() {
        // Two parents share the id "p"; revealing one leaves the other held back.
        let children = [reply("x"), reply("y"), reply("z")]
        let thread = content([reply("p", children), reply("p", children)], collapsible: false, collapseAfter: 2)
        let store = WidgetStateStore()
        let first = visible(thread, in: store, thread: "t1")
        XCTAssertEqual(first, [
            "root", "root/p", "root/p/x", "root/p/y", "root/p#more",
            "root/p#1", "root/p#1/x", "root/p#1/y", "root/p#1#more"
        ])
        let parent = ThreadRowID.root("root").child("p", occurrence: 0)
        store.set(true, widgetID: "t1", key: FlowThreadWidget.revealKey(parentOf: parent.more))
        XCTAssertEqual(visible(thread, in: store, thread: "t1"), [
            "root", "root/p", "root/p/x", "root/p/y", "root/p/z",
            "root/p#1", "root/p#1/x", "root/p#1/y", "root/p#1#more"
        ])
        XCTAssertEqual(visible(thread, in: store, thread: "t2"), first, "Another thread keeps its own state")
    }

    @MainActor
    func testClosingIsKeyedByThreadIDAndPathAndShowsNoRepliesAndNoLine() {
        let thread = content([reply("p", [reply("a1"), reply("a2")]), reply("q", [reply("b1")])])
        let store = WidgetStateStore()
        XCTAssertEqual(visible(thread, in: store, thread: "t1").count, 6, "Collapsible threads start open")

        let platform = ThreadRowID.root("root").child("p", occurrence: 0)
        store.set(true, widgetID: "t1", key: FlowThreadWidget.collapseKey(platform))
        XCTAssertEqual(visible(thread, in: store, thread: "t1"), ["root", "root/p", "root/q", "root/q/b1"])

        store.set(true, widgetID: "t1", key: FlowThreadWidget.collapseKey(.root("root")))
        XCTAssertEqual(visible(thread, in: store, thread: "t1"), ["root"])
        XCTAssertEqual(visible(thread, in: store, thread: "t2").count, 6)

        // A closed root has no rows under it, so it has no line: not even a stub under its icon.
        let slots = [0: slot(nil, 0, 0, 64)]
        XCTAssertTrue(ThreadGeometry.connectors(slots: slots).isEmpty)
    }

    @MainActor
    func testInitiallyCollapsedClosesOnlyTheRoot() {
        let thread = FlowThreadContent(root: widget("root"), replies: [reply("p", [reply("a")])],
                                   collapsible: true, initiallyCollapsed: true)
        let store = WidgetStateStore()
        XCTAssertEqual(visible(thread, in: store, thread: "t"), ["root"])
        store.set(false, widgetID: "t", key: FlowThreadWidget.collapseKey(.root("root")))
        XCTAssertEqual(visible(thread, in: store, thread: "t"), ["root", "root/p", "root/p/a"])
    }

    @MainActor
    func testTheRootIsTheToggleAndItsTapActionIsIgnored() {
        let root = AnyWidget(
            id: "root", type: "title_block",
            layout: WidgetLayout(padding: EdgeInsetsData(right: 8)),
            actions: WidgetActions(all: ["tap": ActionData(type: "toast"), "long_press": ActionData(type: "toast")]),
            content: TitleBlockContent(title: TextData(text: "Root"))
        )
        let shown = FlowThreadWidget.toggleWidget(root, isRoot: true)
        XCTAssertNil(shown.actions.tap)
        XCTAssertNotNil(shown.actions.longPress)
        XCTAssertEqual(shown.layout.padding?.right, 8 + FlowThreadWidget.toggleWidth)
        XCTAssertTrue(FlowThreadWidget.togglesAsWhole(root, isRoot: true))

        let tappableReply = widget("p", tap: true)
        let shownReply = FlowThreadWidget.toggleWidget(tappableReply, isRoot: false)
        XCTAssertNotNil(shownReply.actions.tap, "A reply keeps its actions")
        XCTAssertFalse(FlowThreadWidget.togglesAsWhole(tappableReply, isRoot: false))
        XCTAssertTrue(FlowThreadWidget.togglesAsWhole(widget("q"), isRoot: false))
    }

    @MainActor
    func testToggleStripFollowsTheScaledWidth() {
        let shown = FlowThreadWidget.toggleWidget(widget("reply"), isRoot: false, stripWidth: 66)
        XCTAssertEqual(shown.layout.padding?.right, 66, "the strip grows with the text size")
        XCTAssertEqual(FlowThreadWidget.toggleWidth, 44)
        XCTAssertEqual(FlowThreadWidget.chevronSize, 13)
    }

    func testRowsOpenAndCloseWithoutTheSpringUnderReduceMotion() {
        XCTAssertNil(FlowThreadWidget.animation(reduceMotion: true))
        XCTAssertEqual(FlowThreadWidget.animation(reduceMotion: false), FlowThreadWidget.animation)
    }

    func testChevronPointsForwardWhenClosedAndDownWhenOpen() {
        XCTAssertEqual(FlowThreadWidget.chevronAngle(collapsed: true, layoutDirection: .leftToRight), 0)
        XCTAssertEqual(FlowThreadWidget.chevronAngle(collapsed: false, layoutDirection: .leftToRight), 90)
        XCTAssertEqual(FlowThreadWidget.chevronAngle(collapsed: true, layoutDirection: .rightToLeft), 0)
        XCTAssertEqual(FlowThreadWidget.chevronAngle(collapsed: false, layoutDirection: .rightToLeft), -90)
    }

    // MARK: - Geometry

    private func slot(
        _ parent: Int?,
        _ leading: CGFloat,
        _ minY: CGFloat,
        _ height: CGFloat,
        style: FlowThreadConnectorStyle = FlowThreadConnectorStyle(),
        more: Bool = false
    ) -> ThreadGeometry.Slot {
        ThreadGeometry.Slot(
            parent: parent, leading: leading, minY: minY, height: height,
            anchor: more ? .center : style.rowAnchor,
            anchorOffset: more ? 0 : CGFloat(style.anchorOffset),
            lineStyle: style
        )
    }

    func testAnchorY() {
        XCTAssertEqual(ThreadGeometry.anchorY(minY: 100, height: 64, anchor: .center, offset: 0), 132)
        XCTAssertEqual(ThreadGeometry.anchorY(minY: 100, height: 64, anchor: .center, offset: 4), 136)
        XCTAssertEqual(ThreadGeometry.anchorY(minY: 100, height: 64, anchor: .top, offset: 24), 124)
    }

    func testLineRunsFromBelowTheParentToTheLastElbow() {
        let style = FlowThreadConnectorStyle(
            width: 2, indent: 36, lineOffset: 32, lineStart: 20, elbowEnd: 12, elbowRadius: 11
        )
        // A 64 point root, then three replies of different heights.
        let slots = [
            0: slot(nil, 0, 0, 64, style: style), 1: slot(0, 36, 64, 48, style: style),
            2: slot(0, 36, 112, 90, style: style), 3: slot(0, 36, 202, 48, style: style)
        ]
        let connectors = ThreadGeometry.connectors(slots: slots)
        XCTAssertEqual(connectors, [
            ThreadGeometry.Connector(x: 32, top: 52, elbows: [
                .init(child: 1, y: 88, endX: 48, radius: 11),
                .init(child: 2, y: 157, endX: 48, radius: 11),
                .init(child: 3, y: 226, endX: 48, radius: 11)
            ])
        ])
        XCTAssertEqual(connectors.first?.bottom, 226, "The line stops at the last child's elbow")
    }

    func testEachLevelStepsInAndUsesItsOwnLineGeometry() {
        let root = FlowThreadConnectorStyle(indent: 36, lineOffset: 32, lineStart: 20, elbowEnd: 12, elbowRadius: 11)
        let platform = root.applying(FlowThreadConnectorOverride(indent: 30, lineOffset: 26, lineStart: 14))
        let slots = [
            0: slot(nil, 0, 0, 64, style: root), 1: slot(0, 36, 64, 48, style: platform),
            2: slot(1, 66, 112, 64, style: platform), 3: slot(1, 66, 176, 64, style: platform),
            4: slot(0, 36, 240, 44, style: platform, more: true)
        ]
        let connectors = ThreadGeometry.connectors(slots: slots)
        XCTAssertEqual(connectors.map(\.x), [32, 62])
        XCTAssertEqual(connectors.map(\.top), [52, 102])
        XCTAssertEqual(connectors[0].elbows.map(\.y), [88, 262], "A more row anchors at its centre")
        XCTAssertEqual(connectors[1].elbows.map(\.endX), [78, 78])
    }

    func testLineNeverStartsBelowTheFirstElbow() {
        // line_start reaches past the first child's anchor: the line starts there instead.
        let style = FlowThreadConnectorStyle(lineStart: 60)
        let connector = ThreadGeometry.connectors(slots: [0: slot(nil, 0, 0, 40, style: style), 1: slot(0, 28, 40, 40)])
        XCTAssertEqual(connector.first?.top, 60)
        XCTAssertEqual(connector.first?.elbows.first?.y, 60)
        XCTAssertEqual(connector.first?.elbows.first?.radius, 0)
    }

    func testElbowRadiusIsClampedToTheRoomItHas() {
        // (radius asked, the child's top, radius drawn): the elbow is 8 long and the
        // line starts at 20, so a child at 23 leaves 3 points of room.
        let cases: [[CGFloat]] = [[8, 100, 8], [20, 100, 8], [8, 23, 3], [0, 100, 0]]
        for testCase in cases {
            let style = FlowThreadConnectorStyle(elbowRadius: Double(testCase[0]))
            let slots = [0: slot(nil, 0, 0, 40, style: style), 1: slot(0, 28, testCase[1], 0)]
            let elbow = ThreadGeometry.connectors(slots: slots).first?.elbows.first
            XCTAssertEqual(elbow?.radius, testCase[2], "\(testCase)")
        }
    }

    func testUnmeasuredRowsAreSkipped() {
        XCTAssertTrue(ThreadGeometry.connectors(slots: [1: slot(0, 28, 40, 40)]).isEmpty)
    }

    func testPiecesSplitTheLineAtEachElbow() {
        let connector = ThreadGeometry.Connector(x: 32, top: 52, elbows: [
            .init(child: 1, y: 88, endX: 48, radius: 11), .init(child: 2, y: 157, endX: 48, radius: 11)
        ])
        let pieces = ThreadGeometry.pieces(for: [connector])
        XCTAssertEqual(pieces.map(\.child), [1, 2])
        XCTAssertEqual(pieces.map(\.startY), [52, 88])
        XCTAssertEqual(pieces.map(\.isLast), [false, true])
        let first = pieces[0].path.boundingRect
        XCTAssertEqual(first.minY, 52, accuracy: 0.01)
        XCTAssertEqual(first.maxY, 88, accuracy: 0.01)
        XCTAssertEqual(first.maxX, 48, accuracy: 0.01)
        XCTAssertEqual(pieces[1].path.boundingRect.maxY, 157, accuracy: 0.01)
    }

    // MARK: - Rendering

    /// Draws a 200 point wide thread of two empty 40 point rows with a 4 point red
    /// line, and reports whether the pixel at (`x`, 50), halfway down the line, is red.
    @MainActor
    private func lineIsDrawn(atX x: Int, direction: LayoutDirection) throws -> Bool {
        let registry = WidgetRegistry()
        FlowWidgets.register(on: registry)
        func space(_ id: String) -> AnyWidget {
            AnyWidget(id: id, type: "separator",
                      content: SeparatorContent(separator: SeparatorData(style: "space", thickness: 40)))
        }
        let thread = FlowThreadWidget(
            content: FlowThreadContent(
                root: space("root"),
                replies: [FlowThreadReply(widget: space("reply"))],
                connector: FlowThreadConnectorStyle(
                    color: ColorData(hex: "#FF0000"),
                    width: 4,
                    indent: 40,
                    lineOffset: 20
                )
            ),
            context: .inert()
        )
        .frame(width: 200)
        .environment(\.flowRegistry, registry)
        .environment(\.layoutDirection, direction)
        let renderer = ImageRenderer(content: thread)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Core Graphics counts rows from the bottom: this puts image row 50 on the one pixel.
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 51), width: image.width, height: image.height))
        let pixel = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
        return pixel[0] > 200 && pixel[1] < 60 && pixel[3] > 200
    }

    @MainActor
    func testLinesMirrorInRightToLeft() throws {
        XCTAssertTrue(try lineIsDrawn(atX: 20, direction: .leftToRight))
        XCTAssertFalse(try lineIsDrawn(atX: 179, direction: .leftToRight))
        XCTAssertTrue(try lineIsDrawn(atX: 179, direction: .rightToLeft))
        XCTAssertFalse(try lineIsDrawn(atX: 20, direction: .rightToLeft))
    }
}
