import XCTest
import SwiftUI
import FlowCore
import FlowRender
@testable import FlowWidgets

/// Row order, collapse state and line geometry of the `thread` widget, as pure
/// functions over numbers, plus one render that checks right to left mirroring.
final class ThreadLayoutTests: XCTestCase {

    // MARK: - Rows

    private func reply(_ id: String, _ replies: [ThreadReply] = []) -> ThreadReply {
        ThreadReply(widget: widget(id), replies: replies)
    }

    private func widget(_ id: String) -> AnyWidget {
        AnyWidget(id: id, type: "title_block", content: TitleBlockContent(title: TextData(text: id)))
    }

    private func rows(
        _ replies: [ThreadReply],
        collapseAfter: Int? = nil,
        isExpanded: (String) -> Bool = { _ in false },
        isShown: (AnyWidget) -> Bool = { _ in true }
    ) -> [ThreadRow] {
        ThreadRows.rows(
            root: widget("root"),
            replies: replies,
            collapseAfter: collapseAfter,
            isExpanded: isExpanded,
            isShown: isShown
        )
    }

    /// `id@depth<parent`, or `more(parent id,hidden)@depth<parent`.
    private func summary(_ rows: [ThreadRow]) -> [String] {
        rows.map { row in
            let place = "@\(row.depth)<\(row.parent.map(String.init) ?? "-")"
            switch row.kind {
            case .widget(let widget): return widget.id + place
            case let .more(parentID, hidden): return "more(\(parentID),\(hidden))" + place
            }
        }
    }

    func testRowsFollowReadingOrderWithDepthAndParent() {
        let result = rows([reply("a", [reply("a1", [reply("a1x")]), reply("a2")]), reply("b")])
        XCTAssertEqual(summary(result), ["root@0<-", "a@1<0", "a1@2<1", "a1x@3<2", "a2@2<1", "b@1<0"])
        XCTAssertEqual(Set(result.map(\.id)).count, result.count, "Row ids are unique")
    }

    func testCollapseShowsTheFirstRepliesPerLevelAndAMoreRow() {
        let replies = [reply("a", [reply("a1"), reply("a2"), reply("a3")]), reply("b"), reply("c"), reply("d")]
        XCTAssertEqual(summary(rows(replies, collapseAfter: 2)), [
            "root@0<-", "a@1<0", "a1@2<1", "a2@2<1", "more(a,1)@2<1", "b@1<0", "more(root,2)@1<0"
        ])
        let rootRevealed = rows(replies, collapseAfter: 2, isExpanded: { $0 == "root" })
        XCTAssertEqual(summary(rootRevealed).suffix(3), ["b@1<0", "c@1<0", "d@1<0"])
    }

    func testHiddenReplyTakesItsRepliesWithIt() {
        let result = rows([reply("gone", [reply("child")]), reply("b")], isShown: { $0.id != "gone" })
        XCTAssertEqual(summary(result), ["root@0<-", "b@1<0"])
        XCTAssertTrue(rows([], isShown: { _ in false }).isEmpty, "No root, no thread")
    }

    @MainActor
    func testCollapseStateLivesUnderTheThreadsWidgetID() {
        let store = WidgetStateStore()
        let replies = [reply("a"), reply("b"), reply("c")]
        func visible(in threadID: String) -> Int {
            rows(replies, collapseAfter: 1, isExpanded: {
                store.value(widgetID: threadID, key: ThreadWidget.expandedKey($0)) ?? false
            }).count
        }
        XCTAssertEqual(visible(in: "thread_1"), 3)
        store.set(true, widgetID: "thread_1", key: ThreadWidget.expandedKey("root"))
        XCTAssertEqual(visible(in: "thread_1"), 4, "Revealed replies stay revealed for this thread")
        XCTAssertEqual(visible(in: "thread_2"), 3, "Another thread keeps its own state")
    }

    // MARK: - Geometry

    private func slot(
        _ depth: Int,
        _ parent: Int?,
        _ minY: CGFloat,
        _ height: CGFloat,
        more: Bool = false
    ) -> ThreadGeometry.Slot {
        ThreadGeometry.Slot(depth: depth, parent: parent, isMore: more, minY: minY, height: height)
    }

    private struct AnchorCase {
        let anchor: ThreadRowAnchor
        let offset: CGFloat
        let expected: CGFloat
    }

    func testAnchorY() {
        let cases = [
            AnchorCase(anchor: .center, offset: 0, expected: 132),
            AnchorCase(anchor: .center, offset: 4, expected: 136),
            AnchorCase(anchor: .top, offset: 0, expected: 100),
            AnchorCase(anchor: .top, offset: 24, expected: 124)
        ]
        for testCase in cases {
            XCTAssertEqual(
                ThreadGeometry.anchorY(minY: 100, height: 64, anchor: testCase.anchor, offset: testCase.offset),
                testCase.expected,
                "\(testCase.anchor.rawValue) + \(testCase.offset)"
            )
        }
    }

    func testLineRunsFromBelowTheParentToTheLastElbow() {
        let style = ThreadConnectorStyle(
            width: 2, indent: 36, lineOffset: 36, lineStart: 20, elbowEnd: 16, elbowRadius: 11
        )
        // A 64 point root, then three replies of different heights.
        let slots = [0: slot(0, nil, 0, 64), 1: slot(1, 0, 64, 62), 2: slot(1, 0, 126, 90), 3: slot(1, 0, 216, 62)]
        let connectors = ThreadGeometry.connectors(slots: slots, style: style)
        XCTAssertEqual(connectors, [
            ThreadGeometry.Connector(x: 36, top: 52, elbows: [
                .init(y: 95, endX: 52, radius: 11),
                .init(y: 171, endX: 52, radius: 11),
                .init(y: 247, endX: 52, radius: 11)
            ])
        ])
        XCTAssertEqual(connectors.first?.bottom, 247, "The line stops at the last child's elbow")
    }

    func testEachLevelStepsInByTheIndent() {
        let style = ThreadConnectorStyle(
            indent: 44, lineOffset: 16, lineStart: 18, elbowRadius: 10, rowAnchor: .top, anchorOffset: 24
        )
        let slots = [
            0: slot(0, nil, 0, 80), 1: slot(1, 0, 80, 60), 2: slot(2, 1, 140, 60), 3: slot(3, 2, 200, 60),
            4: slot(1, 0, 260, 44, more: true)
        ]
        let connectors = ThreadGeometry.connectors(slots: slots, style: style)
        XCTAssertEqual(connectors.map(\.x), [16, 60, 104])
        XCTAssertEqual(connectors.map(\.top), [42, 122, 182])
        XCTAssertEqual(connectors[0].elbows.map(\.y), [104, 282], "A more row anchors at its centre")
        XCTAssertEqual(connectors[0].elbows.map(\.endX), [44, 44])
        XCTAssertEqual(connectors[1].elbows, [.init(y: 164, endX: 88, radius: 10)])
        XCTAssertEqual(connectors[2].elbows, [.init(y: 224, endX: 132, radius: 10)])
    }

    private struct RadiusCase {
        let radius: Double
        let childMinY: CGFloat
        let expected: CGFloat
    }

    func testElbowRadiusIsClampedToTheRoomItHas() {
        let cases = [
            RadiusCase(radius: 8, childMinY: 100, expected: 8),   // room enough
            RadiusCase(radius: 20, childMinY: 100, expected: 8),  // the elbow is 8 long: indent 28, line offset 20
            RadiusCase(radius: 8, childMinY: 23, expected: 3),    // the child's anchor is 3 below the line's top
            RadiusCase(radius: 0, childMinY: 100, expected: 0)    // square
        ]
        for testCase in cases {
            let style = ThreadConnectorStyle(elbowRadius: testCase.radius)
            let slots = [0: slot(0, nil, 0, 40), 1: slot(1, 0, testCase.childMinY, 0)]
            let elbow = ThreadGeometry.connectors(slots: slots, style: style).first?.elbows.first
            let message = "radius \(testCase.radius), child at \(testCase.childMinY)"
            XCTAssertEqual(elbow?.radius, testCase.expected, message)
        }
    }

    func testUnmeasuredRowsAreSkipped() {
        let style = ThreadConnectorStyle()
        XCTAssertTrue(ThreadGeometry.connectors(slots: [1: slot(1, 0, 40, 40)], style: style).isEmpty)
        XCTAssertTrue(ThreadGeometry.connectors(slots: [0: slot(0, nil, 0, 40)], style: style).isEmpty)
    }

    func testPathCoversTheLineAndEveryElbow() {
        let connector = ThreadGeometry.Connector(x: 36, top: 52, elbows: [
            .init(y: 95, endX: 52, radius: 11), .init(y: 171, endX: 52, radius: 11)
        ])
        let bounds = ThreadGeometry.path(for: [connector]).boundingRect
        XCTAssertEqual(bounds.minX, 36, accuracy: 0.01)
        XCTAssertEqual(bounds.maxX, 52, accuracy: 0.01)
        XCTAssertEqual(bounds.minY, 52, accuracy: 0.01)
        XCTAssertEqual(bounds.maxY, 171, accuracy: 0.01)
    }

    // MARK: - Rendering

    /// Draws a 200 point wide thread of two empty 40 point rows with a 4 point red
    /// line, and reports whether the pixel at (`x`, 50), halfway down the line, is red.
    @MainActor
    private func lineIsDrawn(atX x: Int, direction: LayoutDirection) throws -> Bool {
        let registry = WidgetRegistry()
        FlowWidgets.register(on: registry)
        func space(_ id: String) -> AnyWidget {
            AnyWidget(
                id: id,
                type: "separator",
                content: SeparatorContent(separator: SeparatorData(style: "space", thickness: 40))
            )
        }
        let thread = ThreadWidget(
            content: ThreadContent(
                root: space("root"),
                replies: [ThreadReply(widget: space("reply"))],
                connector: ThreadConnectorStyle(color: ColorData(hex: "#FF0000"), width: 4, indent: 40, lineOffset: 20)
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
