import XCTest
@testable import FlowCore

/// A note row payload used by the wire contract tests.
private struct NoteRowContent: WidgetContent, Hashable {
    static let widgetType = "note_row"
    let title: String
}

/// Registers only `note_row`, so the tests decode through a real `WidgetDecoding`.
private struct NoteRegistry: WidgetDecoding {
    func decodeContent(
        type: String,
        from container: KeyedDecodingContainer<WidgetCodingKeys>
    ) throws -> (any WidgetContent)? {
        guard type == NoteRowContent.widgetType else { return nil }
        return try container.decode(NoteRowContent.self, forKey: .data)
    }
}

/// Pins what clients do with every shape of payload, so a change to the decoder
/// cannot quietly alter what old clients tolerate or what new keys are allowed to do.
///
/// The first half pins 1.0.0 behaviour that must never change, including every case
/// where it drops content. The second half checks that the keys added in 1.1 are
/// lenient: a wrong value is ignored with a notice and never costs content.
final class WireContractTests: XCTestCase {

    private func decodePage(_ json: String, diagnostics: DecodeDiagnostics? = nil) throws -> PageModel {
        try FlowDecoder.make(widgetDecoding: NoteRegistry(), diagnostics: diagnostics)
            .decode(PageResponse.self, from: Data(json.utf8))
            .page
    }

    /// A reading list page with two notes, with a placeholder for one extra widget
    /// layout key, one extra section key and one extra section layout key.
    private func readingList(widgetLayout: String = "", section: String = "", sectionLayout: String = "") -> String {
        """
        {"page": {"id": "reading_list", "sections": [{
            "id": "sec_to_read",
            "layout": {"arrangement": "grid", "columns": 2\(sectionLayout)}\(section),
            "widgets": [
                {"type": "note_row", "id": "book_1", "layout": {"width": "fill"\(widgetLayout)},
                 "data": {"title": "A field guide to clouds"}},
                {"type": "note_row", "id": "book_2", "data": {"title": "Letters on rivers"}}
            ]
        }]}}
        """
    }

    // MARK: - 1.0.0 pins

    func testUnknownKeysAreIgnoredAtEveryLevel() throws {
        let page = try decodePage("""
        {"page": {"id": "notes", "future_page_key": {"a": 1},
            "sections": [{"id": "sec_notes", "future_section_key": [1, 2],
                "layout": {"arrangement": "vertical", "future_layout_key": "x"},
                "widgets": [{"type": "note_row", "id": "note_1", "future_widget_key": true,
                    "layout": {"padding": {"top": 4}, "future_widget_layout_key": 3},
                    "data": {"title": "Weekly review"}}]}]}}
        """)
        XCTAssertEqual(page.sections.count, 1)
        XCTAssertEqual(page.sections[0].widgets.map(\.id), ["note_1"])
        XCTAssertEqual(page.sections[0].widgets[0].layout.padding?.top, 4)
    }

    func testUnknownWidthStringDropsTheWidget() throws {
        let json = readingList().replacingOccurrences(of: #""width": "fill""#, with: #""width": "stretch""#)
        let page = try decodePage(json)
        XCTAssertEqual(page.sections[0].widgets.map(\.id), ["book_2"])
    }

    func testWidthObjectDropsTheWidget() throws {
        let json = readingList().replacingOccurrences(of: #""width": "fill""#, with: #""width": {"compact": "fill"}"#)
        let page = try decodePage(json)
        XCTAssertEqual(page.sections[0].widgets.map(\.id), ["book_2"])
    }

    func testUnknownWidthDecodingStillThrowsOnItsOwn() {
        XCTAssertThrowsError(try JSONDecoder().decode(WidgetLayout.self, from: Data(#"{"width": "stretch"}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(WidgetLayout.self, from: Data(#"{"margin": 4}"#.utf8)))
    }

    func testBadWidthInASectionHeaderDropsTheSection() throws {
        let page = try decodePage("""
        {"page": {"id": "trip", "sections": [
            {"id": "sec_days", "header": {"type": "note_row", "layout": {"width": "stretch"},
                "data": {"title": "Days"}}, "widgets": []},
            {"id": "sec_packing", "widgets": []}
        ]}}
        """)
        XCTAssertEqual(page.sections.map(\.id), ["sec_packing"])
    }

    func testNonActionValueInActionsDropsTheWidget() throws {
        let page = try decodePage("""
        {"page": {"id": "settings", "sections": [{"id": "sec_general", "widgets": [
            {"type": "note_row", "id": "row_sync", "actions": {"tap": "open_sync"}, "data": {"title": "Sync"}},
            {"type": "note_row", "id": "row_theme", "data": {"title": "Theme"}}
        ]}]}}
        """)
        XCTAssertEqual(page.sections[0].widgets.map(\.id), ["row_theme"])
    }

    func testColumnsAsAStringDropsTheSection() throws {
        let page = try decodePage("""
        {"page": {"id": "notes", "sections": [
            {"id": "sec_grid", "layout": {"arrangement": "grid", "columns": "3"}, "widgets": []},
            {"id": "sec_list", "widgets": []}
        ]}}
        """)
        XCTAssertEqual(page.sections.map(\.id), ["sec_list"])
    }

    func testWrongTypedNavFailsThePage() {
        XCTAssertThrowsError(try decodePage(#"{"page": {"id": "notes", "nav": "Notes", "sections": []}}"#))
    }

    func testUnknownArrangementIsVerticalAndKeepsWidthFractions() throws {
        let page = try decodePage("""
        {"page": {"id": "trip", "sections": [{"id": "sec_days",
            "layout": {"arrangement": "masonry"},
            "widgets": [{"type": "note_row", "id": "day_1", "layout": {"width": 0.5}, "data": {"title": "Day one"}}]
        }]}}
        """)
        XCTAssertEqual(page.sections[0].layout.arrangement, .vertical)
        XCTAssertEqual(page.sections[0].widgets[0].layout.width, .fraction(0.5))
    }

    // MARK: - A payload without 1.1 keys

    func testPayloadWithoutNewKeysDecodesAsBefore() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage(readingList(), diagnostics: diagnostics)
        XCTAssertNil(page.layout)
        XCTAssertNil(page.sections[0].layout.minItemWidth)
        XCTAssertTrue(page.sections[0].widgets.allSatisfy { $0.layout.maxWidth == nil })
        XCTAssertEqual(page.sections[0].pane, .primary)
        XCTAssertTrue(diagnostics.notices.isEmpty)
        XCTAssertTrue(diagnostics.isEmpty)
    }

    // MARK: - New keys, correct values

    func testNewKeysDecode() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage("""
        {"page": {"id": "trip",
            "layout": {"max_content_width": 720, "split": {"from": "medium", "primary_fraction": 0.6}},
            "sections": [
                {"id": "sec_itinerary", "pane": "primary",
                 "layout": {"arrangement": "grid", "columns": 1, "min_item_width": 320},
                 "widgets": [{"type": "note_row", "id": "day_1", "layout": {"max_width": 480},
                    "data": {"title": "Day one"}}]},
                {"id": "sec_trip_notes", "pane": "secondary", "widgets": []}
            ]}}
        """, diagnostics: diagnostics)
        XCTAssertEqual(page.layout?.maxContentWidth, 720)
        XCTAssertEqual(page.layout?.split, FlowPageSplit(from: .medium, primaryFraction: 0.6))
        XCTAssertEqual(page.sections[0].layout.minItemWidth, 320)
        XCTAssertEqual(page.sections[0].widgets[0].layout.maxWidth, 480)
        XCTAssertEqual(page.sections.map(\.pane), [.primary, .secondary])
        XCTAssertTrue(diagnostics.notices.isEmpty)
    }

    func testSplitDefaultsToExpandedAndHalf() throws {
        let page = try decodePage(#"{"page": {"id": "trip", "layout": {"split": {}}, "sections": []}}"#)
        XCTAssertEqual(page.layout?.split?.from, .expanded)
        XCTAssertEqual(page.layout?.split?.primaryFraction, 0.5)
    }

    func testPrimaryFractionIsClamped() throws {
        let low = try decodePage(#"{"page": {"id": "a", "layout": {"split": {"primary_fraction": 0.1}}}}"#)
        let high = try decodePage(#"{"page": {"id": "b", "layout": {"split": {"primary_fraction": 0.9}}}}"#)
        XCTAssertEqual(low.layout?.split?.primaryFraction, 0.25)
        XCTAssertEqual(high.layout?.split?.primaryFraction, 0.75)
        XCTAssertEqual(FlowPageSplit(primaryFraction: 2).primaryFraction, 0.75)
    }

    // MARK: - New keys, wrong values

    /// Each new key with a wrong typed value: nothing is dropped, the base layout
    /// is untouched and one notice names the key.
    func testWrongTypedNewKeysAreIgnoredWithANotice() throws {
        let cases: [(name: String, json: String)] = [
            ("min_item_width", readingList(sectionLayout: #", "min_item_width": "wide""#)),
            ("min_item_width", readingList(sectionLayout: #", "min_item_width": -10"#)),
            ("max_width", readingList(widgetLayout: #", "max_width": {"points": 480}"#)),
            ("max_width", readingList(widgetLayout: #", "max_width": 0"#)),
            ("pane", readingList(section: #", "pane": 2"#)),
            ("layout", readingList().replacingOccurrences(of: #""id": "reading_list","#,
                                                          with: #""id": "reading_list", "layout": "wide","#)),
            ("max_content_width", readingList().replacingOccurrences(
                of: #""id": "reading_list","#,
                with: #""id": "reading_list", "layout": {"max_content_width": "720"},"#
            )),
            ("split", readingList().replacingOccurrences(
                of: #""id": "reading_list","#,
                with: #""id": "reading_list", "layout": {"split": {"primary_fraction": "half"}},"#
            ))
        ]
        for (name, json) in cases {
            let diagnostics = DecodeDiagnostics()
            let page = try decodePage(json, diagnostics: diagnostics)
            XCTAssertEqual(page.sections.count, 1, name)
            XCTAssertEqual(page.sections[0].widgets.map(\.id), ["book_1", "book_2"], name)
            XCTAssertEqual(page.sections[0].layout.arrangement, .grid, name)
            XCTAssertEqual(page.sections[0].layout.columns, 2, name)
            XCTAssertEqual(page.sections[0].widgets[0].layout.width, .fill, name)
            XCTAssertNil(page.sections[0].layout.minItemWidth, name)
            XCTAssertNil(page.sections[0].widgets[0].layout.maxWidth, name)
            XCTAssertEqual(page.sections[0].pane, .primary, name)
            XCTAssertNil(page.layout?.split, name)
            XCTAssertNil(page.layout?.maxContentWidth, name)
            XCTAssertEqual(diagnostics.notices.map(\.code), [.keyIgnored], name)
            XCTAssertTrue(diagnostics.notices[0].codingPath.hasSuffix(name), "\(name): \(diagnostics.notices[0])")
            XCTAssertTrue(diagnostics.entries.isEmpty, name)
        }
    }

    func testUnknownPaneIsPrimary() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage(readingList(section: #", "pane": "sidebar""#), diagnostics: diagnostics)
        XCTAssertEqual(page.sections[0].pane, .primary)
        XCTAssertNil(FlowPane(rawValue: "sidebar"))
    }

    func testInvalidSplitIsIgnoredWhole() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage("""
        {"page": {"id": "trip", "layout": {"max_content_width": 720,
            "split": {"from": "huge", "primary_fraction": 0.4}}, "sections": []}}
        """, diagnostics: diagnostics)
        XCTAssertNil(page.layout?.split)
        XCTAssertEqual(page.layout?.maxContentWidth, 720, "A bad split leaves its sibling keys alone")
        XCTAssertEqual(diagnostics.notices.map(\.code), [.keyIgnored])
    }

    func testSplitFromCompactIsRejected() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage(
            #"{"page": {"id": "trip", "layout": {"split": {"from": "compact"}}, "sections": []}}"#,
            diagnostics: diagnostics
        )
        XCTAssertNil(page.layout?.split)
        XCTAssertEqual(diagnostics.notices.count, 1)
        XCTAssertEqual(FlowPageSplit(from: .compact).from, .medium)
    }

    func testSplitWithPaginationRecordsANotice() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage("""
        {"page": {"id": "notes", "layout": {"split": {"from": "expanded"}},
            "pagination": {"has_more": true}, "sections": []}}
        """, diagnostics: diagnostics)
        XCTAssertNotNil(page.layout?.split, "The renderer decides to stay one column")
        XCTAssertTrue(page.paginates)
        XCTAssertEqual(diagnostics.notices.map(\.code), [.splitRefused])
        XCTAssertEqual(diagnostics.notices.first?.message, "Showing one column: a page that paginates does not split")
        XCTAssertEqual(FlowDecodeNotice.Code.splitRefused.rawValue, "split_refused")
    }

    // MARK: - Section ids

    func testDuplicateSectionIdsAreRenamedOnDecode() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage("""
        {"page": {"id": "notes", "sections": [
            {"id": "sec_notes", "widgets": []},
            {"id": "sec_notes", "widgets": []},
            {"id": "sec_archive", "widgets": []},
            {"id": "sec_notes", "widgets": []}
        ]}}
        """, diagnostics: diagnostics)
        XCTAssertEqual(page.sections.map(\.id), ["sec_notes", "sec_notes#2", "sec_archive", "sec_notes#3"])
        XCTAssertEqual(diagnostics.notices.map(\.code), [.duplicateSectionID, .duplicateSectionID])
        XCTAssertEqual(diagnostics.notices.map(\.codingPath), ["sections.1", "sections.3"])
    }

    /// Two responses without section ids both name their first section by position,
    /// so a merge collides. The section on screen keeps its id; only the incoming one moves.
    func testMergeKeepsOnScreenSectionIdsAndRenamesIncomingOnes() throws {
        let json = #"{"page": {"id": "notes", "sections": [{"widgets": []}]}}"#
        var current = try decodePage(json)
        let next = try decodePage(json)
        let onScreen = current.sections.map(\.id)
        XCTAssertEqual(onScreen, next.sections.map(\.id))

        let diagnostics = DecodeDiagnostics()
        current.sections.append(contentsOf: next.sections)
        current.makeSectionIdentifiersUnique(recordingTo: diagnostics)

        XCTAssertEqual(Array(current.sections.map(\.id).prefix(onScreen.count)), onScreen)
        XCTAssertEqual(current.sections.last?.id, "\(onScreen[0])#2")
        XCTAssertEqual(diagnostics.notices.map(\.code), [.duplicateSectionID])
    }

    // MARK: - Client info and requests

    func testClientInfoHeaderFields() {
        let client = FlowClientInfo(widgetTypes: ["note_row", "banner", "note_row", "accordion"])
        XCTAssertEqual(FlowClientInfo.currentSchemaVersion, "1.1")
        XCTAssertEqual(client.schemaVersion, FlowClientInfo.currentSchemaVersion)
        XCTAssertEqual(client.widgetTypes, ["accordion", "banner", "note_row"])
        XCTAssertEqual(client.actionTypes, FlowClientInfo.builtInActionTypes)
        XCTAssertEqual(client.headerFields, [
            "Flow-Schema-Version": "1.1",
            "Flow-Widget-Types": "accordion,banner,note_row",
            "Flow-Action-Types": "api,dismiss,open_bottom_sheet,refresh_page,switch_page,toast"
        ])
    }

    func testClientInfoWithoutActionTypesDecodesAnEmptyList() throws {
        let data = Data(#"{ "schema_version": "1.1", "widget_types": ["banner"] }"#.utf8)
        let client = try JSONDecoder().decode(FlowClientInfo.self, from: data)
        XCTAssertEqual(client.actionTypes, [])
        XCTAssertFalse(client.actionTypes.contains("switch_page"))
    }

    func testClientInfoRoundTripsWithSnakeCaseKeys() throws {
        let client = FlowClientInfo(widgetTypes: ["note_row", "banner"])
        let data = try JSONEncoder().encode(client)
        let object = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(object["schema_version"]?.stringValue, "1.1")
        XCTAssertEqual(object["widget_types"]?[0]?.stringValue, "banner")
        XCTAssertEqual(object["action_types"]?[4]?.stringValue, "switch_page")
        XCTAssertEqual(try JSONDecoder().decode(FlowClientInfo.self, from: data), client)
    }

    func testBothRequestInitializers() {
        let plain = PageRequest(pageID: "notes", kind: .initial)
        XCTAssertNil(plain.client)
        XCTAssertEqual(plain.pageID, "notes")

        let client = FlowClientInfo(widgetTypes: ["note_row"])
        let described = PageRequest(pageID: "notes", kind: .refresh, client: client)
        XCTAssertEqual(described.client, client)
        XCTAssertEqual(described.pageID, "notes")
    }

    // MARK: - Encoding

    func testWidgetLayoutEncodesWhatItDecodes() throws {
        let json = Data(#"{"width": 0.5, "corner_radius": 8, "max_width": 480}"#.utf8)
        let layout = try JSONDecoder().decode(WidgetLayout.self, from: json)
        let again = try JSONDecoder().decode(WidgetLayout.self, from: try JSONEncoder().encode(layout))
        XCTAssertEqual(layout, again)
        XCTAssertEqual(again.maxWidth, 480)
        XCTAssertEqual(again.width, .fraction(0.5))
    }

    func testPageLayoutRoundTrips() throws {
        let layout = FlowPageLayout(maxContentWidth: 720, split: FlowPageSplit(from: .medium, primaryFraction: 0.4))
        let again = try JSONDecoder().decode(FlowPageLayout.self, from: try JSONEncoder().encode(layout))
        XCTAssertEqual(layout, again)
    }

    func testInitializersWithoutNewArgumentsLeaveNewPropertiesUnset() {
        XCTAssertNil(SectionLayout().minItemWidth)
        XCTAssertNil(WidgetLayout().maxWidth)
        XCTAssertNil(PageModel(id: "notes").layout)
        XCTAssertEqual(SectionModel(id: "sec_notes").pane, .primary)
        XCTAssertEqual(SectionLayout(arrangement: .grid, minItemWidth: 160).minItemWidth, 160)
        XCTAssertEqual(WidgetLayout(maxWidth: 480).maxWidth, 480)
        XCTAssertEqual(SectionModel(id: "sec_trip_notes", pane: .secondary).pane, .secondary)
        XCTAssertEqual(PageModel(id: "trip", layout: FlowPageLayout(maxContentWidth: 720)).layout?.maxContentWidth, 720)
    }
}
