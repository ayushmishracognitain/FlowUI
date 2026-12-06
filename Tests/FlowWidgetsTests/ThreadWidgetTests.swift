import XCTest
import FlowCore
import FlowRender
@testable import FlowWidgets

/// Decoding of the `thread` widget: the one required key, lossy replies, the depth
/// limit and the lenient connector.
final class ThreadWidgetTests: XCTestCase {

    private let registry: WidgetRegistry = {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        FlowWidgets.register(on: registry)
        return registry
    }()

    private func decodeWidget(_ json: String, diagnostics: DecodeDiagnostics? = nil) throws -> AnyWidget {
        let decoder = FlowDecoder.make(widgetDecoding: registry, diagnostics: diagnostics)
        return try decoder.decode(AnyWidget.self, from: Data(json.utf8))
    }

    private func decodeThread(_ data: String, diagnostics: DecodeDiagnostics? = nil) throws -> FlowThreadContent {
        let widget = try decodeWidget(#"{ "type": "thread", "id": "t", "data": \#(data) }"#, diagnostics: diagnostics)
        return try XCTUnwrap(widget.content as? FlowThreadContent, "Expected a thread, got \(widget.content)")
    }

    private func ids(_ replies: [FlowThreadReply]) -> [String] {
        replies.map(\.widget.id)
    }

    func testThreadIsRegisteredWithTheStarterLibrary() {
        XCTAssertTrue(registry.registeredTypes.contains("thread"))
    }

    func testFullPayloadDecodes() throws {
        let content = try decodeThread("""
        {
          "root": { "type": "title_block", "id": "q", "data": { "title": "Is Walden a memoir?" } },
          "replies": [
            { "widget": { "type": "title_block", "id": "r1", "data": { "title": "An argument" } },
              "replies": [ { "widget": { "type": "title_block", "id": "r1a", "data": { "title": "Both" } } } ] },
            { "widget": { "type": "title_block", "id": "r2", "data": { "title": "A year as two" } } }
          ],
          "connector": {
            "color": { "hex": "#D1D1D6", "dark_hex": "#48484D" },
            "width": 2, "indent": 36, "line_offset": 32, "line_start": 20, "elbow_end": 16,
            "elbow_radius": 11, "row_anchor": "top", "anchor_offset": 24
          },
          "divider": { "thickness": 0.5, "insets": { "left": 56 } },
          "collapse_after": 3,
          "replies_padding": { "bottom": 8 },
          "more_title": "Show {count} more replies",
          "level_hint": "Account, level {level}"
        }
        """)

        XCTAssertEqual(content.root.id, "q")
        XCTAssertEqual(ids(content.replies), ["r1", "r2"])
        XCTAssertEqual(ids(content.replies[0].replies), ["r1a"])
        XCTAssertEqual(content.connector, FlowThreadConnectorStyle(
            color: ColorData(hex: "#D1D1D6", darkHex: "#48484D"),
            width: 2, indent: 36, lineOffset: 32, lineStart: 20, elbowEnd: 16,
            elbowRadius: 11, rowAnchor: .top, anchorOffset: 24
        ))
        XCTAssertEqual(content.divider?.thickness, 0.5)
        XCTAssertEqual(content.divider?.insets?.left, 56)
        XCTAssertEqual(content.collapseAfter, 3)
        XCTAssertEqual(content.repliesPadding, EdgeInsetsData(bottom: 8))
        XCTAssertEqual(content.moreTitle?.text, "Show {count} more replies")
        XCTAssertEqual(content.levelHint?.text, "Account, level {level}")
        XCTAssertFalse(content.collapsible)
        XCTAssertFalse(content.initiallyCollapsed)
    }

    func testMinimalPayloadTakesEveryDefault() throws {
        let content = try decodeThread(#"{ "root": { "type": "title_block", "data": { "title": "Alone" } } }"#)
        XCTAssertTrue(content.replies.isEmpty)
        XCTAssertEqual(content.connector, FlowThreadConnectorStyle())
        XCTAssertNil(content.divider)
        XCTAssertNil(content.collapseAfter)
    }

    func testMissingRootIsMalformed() throws {
        let widget = try decodeWidget("""
        {
          "type": "thread",
          "data": { "replies": [ { "widget": { "type": "title_block", "data": { "title": "x" } } } ] }
        }
        """)
        XCTAssertTrue(widget.content is MalformedWidgetContent)
    }

    func testUnknownOrMalformedRootMakesTheThreadMalformed() throws {
        let roots = [
            #"{ "type": "not_registered", "data": { } }"#,
            #"{ "type": "title_block", "data": { "subtitle": "no title" } }"#
        ]
        for root in roots {
            let widget = try decodeWidget(#"{ "type": "thread", "data": { "root": \#(root) } }"#)
            XCTAssertTrue(widget.content is MalformedWidgetContent, root)
        }
    }

    func testCollapseKeysAndReplyGeometryDecode() throws {
        let content = try decodeThread("""
        {
          "root": { "type": "title_block", "data": { "title": "Root" } },
          "collapsible": true,
          "initially_collapsed": true,
          "replies": [
            { "widget": { "type": "title_block", "id": "p", "data": { "title": "Platform" } },
              "connector": { "line_offset": 26, "line_start": 14, "indent": 30, "elbow_end": -1, "width": 9 } }
          ]
        }
        """)
        XCTAssertTrue(content.collapsible)
        XCTAssertTrue(content.initiallyCollapsed)
        XCTAssertEqual(
            content.replies[0].connector,
            FlowThreadConnectorOverride(indent: 30, lineOffset: 26, lineStart: 14)
        )
        let applied = FlowThreadConnectorStyle(elbowEnd: 12).applying(content.replies[0].connector)
        XCTAssertEqual(applied, FlowThreadConnectorStyle(indent: 30, lineOffset: 26, lineStart: 14, elbowEnd: 12))
    }

    func testBadReplyIsDroppedWhileSiblingsStay() throws {
        let diagnostics = DecodeDiagnostics()
        let content = try decodeThread("""
        {
          "root": { "type": "title_block", "data": { "title": "Root" } },
          "replies": [
            { "widget": { "type": "title_block", "id": "a", "data": { "title": "Kept" } } },
            { "no_widget_here": true },
            { "widget": { "data": { "title": "No type" } } },
            "not a reply",
            { "widget": { "type": "title_block", "id": "b", "data": { "title": "Also kept" } },
              "replies": "not a list" }
          ]
        }
        """, diagnostics: diagnostics)

        XCTAssertEqual(ids(content.replies), ["a", "b"])
        XCTAssertTrue(content.replies[1].replies.isEmpty, "A replies key of the wrong shape means no replies")
        XCTAssertEqual(diagnostics.entries.filter { $0.kind == .droppedElement }.count, 3)
    }

    func testRepliesDeeperThanTheLimitAreDroppedAndReported() throws {
        func nest(_ level: Int) -> String {
            let replies = level < 6 ? #", "replies": [ \#(nest(level + 1)) ]"# : ""
            let widget = #"{ "type": "title_block", "id": "l\#(level)", "data": { "title": "\#(level)" } }"#
            return #"{ "widget": \#(widget)\#(replies) }"#
        }
        let diagnostics = DecodeDiagnostics()
        let content = try decodeThread("""
        { "root": { "type": "title_block", "data": { "title": "Root" } }, "replies": [ \(nest(1)) ] }
        """, diagnostics: diagnostics)

        var level = 0
        var replies = content.replies
        var deepest = ""
        while let first = replies.first {
            level += 1
            deepest = first.widget.id
            replies = first.replies
        }
        XCTAssertEqual(level, FlowThreadContent.maximumDepth)
        XCTAssertEqual(deepest, "l4")
        let entry = try XCTUnwrap(diagnostics.entries.first { $0.widgetType == "thread" })
        XCTAssertEqual(entry.kind, .droppedElement)
        XCTAssertTrue(entry.message.contains("Dropped 2 replies"), entry.message)
    }

    func testThreadNestedAsAReplyCountsTowardTheDepthLimit() throws {
        func reply(_ id: String, _ replies: String = "") -> String {
            let more = replies.isEmpty ? "" : #", "replies": [ \#(replies) ]"#
            return #"{ "widget": { "type": "title_block", "id": "\#(id)", "data": { "title": "\#(id)" } }\#(more) }"#
        }
        // A thread at level 3 whose own replies go three deep: only one level fits.
        let nested = """
        { "widget": { "type": "thread", "id": "inner", "data": {
            "root": { "type": "title_block", "data": { "title": "Inner" } },
            "replies": [ \(reply("n1", reply("n2", reply("n3")))) ] } } }
        """
        let diagnostics = DecodeDiagnostics()
        let content = try decodeThread("""
        { "root": { "type": "title_block", "data": { "title": "Root" } },
          "replies": [ \(reply("l1", reply("l2", nested))) ] }
        """, diagnostics: diagnostics)
        let inner = content.replies[0].replies[0].replies[0]
        XCTAssertEqual(inner.widget.id, "inner")
        let innerThread = try XCTUnwrap(inner.widget.content as? FlowThreadContent)
        XCTAssertEqual(ids(innerThread.replies), ["n1"])
        XCTAssertTrue(innerThread.replies[0].replies.isEmpty)
        let entry = try XCTUnwrap(diagnostics.entries.first { $0.widgetType == "thread" })
        XCTAssertTrue(entry.message.contains("Dropped 2 replies"), entry.message)
    }

    func testRowAnchorFallsBackToCenter() throws {
        let cases: [(json: String, expected: FlowThreadRowAnchor)] = [
            (#""top""#, .top),
            (#""TOP""#, .top),
            (#""center""#, .center),
            (#""baseline""#, .center),
            ("7", .center)
        ]
        for testCase in cases {
            let style = try JSONDecoder().decode(
                FlowThreadConnectorStyle.self,
                from: Data(#"{ "row_anchor": \#(testCase.json) }"#.utf8)
            )
            XCTAssertEqual(style.rowAnchor, testCase.expected, "row_anchor \(testCase.json)")
        }
    }

    func testConnectorIsLenientKeyByKey() throws {
        let content = try decodeThread("""
        {
          "root": { "type": "title_block", "data": { "title": "Root" } },
          "connector": {
            "color": 12, "width": "thick", "indent": -4, "line_offset": 0, "line_start": "x",
            "elbow_end": 16, "elbow_radius": 0, "anchor_offset": -6
          },
          "divider": { "thickness": "hairline" },
          "collapse_after": -1,
          "more_title": { "no_text": true }
        }
        """)
        let defaults = FlowThreadConnectorStyle()
        XCTAssertNil(content.connector.color)
        XCTAssertEqual(content.connector.width, defaults.width)
        XCTAssertEqual(content.connector.indent, defaults.indent)
        XCTAssertEqual(content.connector.lineOffset, 0, "Zero is a valid offset")
        XCTAssertEqual(content.connector.lineStart, defaults.lineStart)
        XCTAssertEqual(content.connector.elbowEnd, 16)
        XCTAssertEqual(content.connector.elbowRadius, 0, "Zero gives a square corner")
        XCTAssertEqual(content.connector.anchorOffset, -6)
        XCTAssertNil(content.divider)
        XCTAssertNil(content.collapseAfter)
        XCTAssertNil(content.moreTitle)

        let wrongShape = try decodeThread("""
        { "root": { "type": "title_block", "data": { "title": "R" } }, "connector": "red" }
        """)
        XCTAssertEqual(wrongShape.connector, defaults)
    }
}
