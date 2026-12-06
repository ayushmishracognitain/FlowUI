import XCTest
@testable import FlowCore

/// Ids the backend sent are kept where the rules allow it, and a client
/// description keeps its lists sorted and unique.
final class SentIdentifierTests: XCTestCase {

    private struct NoteContent: WidgetContent {
        static let widgetType = "note"
    }

    private struct NoteRegistry: WidgetDecoding {
        func decodeContent(
            type: String,
            from container: KeyedDecodingContainer<WidgetCodingKeys>
        ) throws -> (any WidgetContent)? {
            type == NoteContent.widgetType ? NoteContent() : nil
        }
    }

    private func decodePage(_ json: String, diagnostics: DecodeDiagnostics? = nil) throws -> PageModel {
        try FlowDecoder.make(widgetDecoding: NoteRegistry(), diagnostics: diagnostics)
            .decode(PageResponse.self, from: Data(json.utf8))
            .page
    }

    /// A renamed section skips every id the backend sent, so the section that was
    /// sent as `sec_notes#2` keeps it.
    func testRenamedSectionNeverTakesAnIDThatWasSent() throws {
        let diagnostics = DecodeDiagnostics()
        let page = try decodePage("""
        {"page": {"id": "notes", "sections": [
            {"id": "sec_notes", "widgets": []},
            {"id": "sec_notes", "widgets": []},
            {"widgets": []},
            {"id": "sec_notes#2", "widgets": []}
        ]}}
        """, diagnostics: diagnostics)
        let ids = page.sections.map(\.id)
        XCTAssertEqual(ids[0], "sec_notes")
        XCTAssertEqual(ids[1], "sec_notes#3")
        XCTAssertEqual(ids[3], "sec_notes#2")
        XCTAssertEqual(Set(ids).count, 4)
        XCTAssertEqual(diagnostics.notices.map(\.codingPath), ["sections.1"])
    }

    /// Widget ids keep the 1.0 rule: a suffix may take an id a later widget was
    /// sent with, and that widget is renamed in turn.
    func testWidgetRenamesKeepTheOneZeroRule() throws {
        let page = try decodePage("""
        {"page": {"id": "notes", "sections": [{"id": "sec_notes", "widgets": [
            {"type": "note", "id": "note", "data": {}},
            {"type": "note", "id": "note", "data": {}},
            {"type": "note", "id": "note#2", "data": {}}
        ]}]}}
        """)
        XCTAssertEqual(page.sections[0].widgets.map(\.id), ["note", "note#2", "note#2#2"])
    }

    func testClientInfoListsStaySortedAndUniqueHoweverTheyArrive() throws {
        let made = FlowClientInfo(
            schemaVersion: "1.2",
            widgetTypes: ["b", "a", "b"],
            actionTypes: ["toast", "api", "toast"]
        )
        XCTAssertEqual(made.widgetTypes, ["a", "b"])
        XCTAssertEqual(made.actionTypes, ["api", "toast"])
        let data = Data(#"{ "widget_types": ["b", "a", "a"], "action_types": ["toast", "api"] }"#.utf8)
        let decoded = try JSONDecoder().decode(FlowClientInfo.self, from: data)
        XCTAssertEqual(decoded.schemaVersion, FlowClientInfo.currentSchemaVersion)
        XCTAssertEqual(decoded.widgetTypes, ["a", "b"])
        XCTAssertEqual(decoded.actionTypes, ["api", "toast"])
    }
}
