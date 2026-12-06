import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// Mutations applied through `PageStore.apply(_:)` keep section and widget ids
/// unique, and rename only what the mutation brought in.
@MainActor
final class PageStoreMutationTests: XCTestCase {

    private struct RowContent: WidgetContent {
        static let widgetType = "row"
    }

    private struct RowView: WidgetView {
        init(content: RowContent, context: WidgetContext) {}

        var body: some View {
            Color.clear.frame(height: 10)
        }
    }

    private struct StaticLoader: PageLoader {
        func loadPage(_ request: PageRequest) async throws -> Data {
            Data("""
            {
              "page": {
                "id": "feed",
                "sections": [ { "id": "sec_top", "widgets": [{ "type": "row", "data": {}, "id": "w_top" }] } ],
                "footer": { "widgets": [{ "type": "row", "data": {}, "id": "w_footer" }] }
              }
            }
            """.utf8)
        }
    }

    private var store: PageStore!

    override func setUp() async throws {
        let registry = WidgetRegistry()
        registry.register(RowView.self)
        store = PageStore(pageID: "feed", loader: StaticLoader(), registry: registry)
        await store.loadInitial()
        XCTAssertEqual(store.page?.sections.map(\.id), ["sec_top"])
    }

    /// Decodes one `api` response and applies its mutations, the way the `api` action does.
    private func applyResponse(_ json: String) async throws {
        let response = try await store.decodeActionResponse(from: Data(json.utf8))
        for instruction in response.mutations {
            store.apply(instruction.pageMutation)
        }
    }

    /// One mutation of `kind` carrying one section without an id, holding one widget without an id.
    private static func idlessSections(_ kind: String) -> String {
        #"{ "mutations": [ { "kind": "\#(kind)", "sections": [ { "widgets": [{ "type": "row", "data": {} }] } ] } ] }"#
    }

    private var sectionIDs: [String] {
        store.page?.sections.map(\.id) ?? []
    }

    private var widgetIDs: [String] {
        store.page?.allWidgets.map(\.id) ?? []
    }

    func testAppendingIdlessSectionsTwiceKeepsIdsUnique() async throws {
        try await applyResponse(Self.idlessSections("append_sections"))
        let first = try XCTUnwrap(store.page?.sections.last?.id)
        let firstWidget = try XCTUnwrap(store.page?.sections.last?.widgets.first?.id)

        try await applyResponse(Self.idlessSections("append_sections"))

        XCTAssertEqual(sectionIDs, ["sec_top", first, first + "#2"])
        XCTAssertEqual(Set(sectionIDs).count, sectionIDs.count)
        XCTAssertEqual(store.page?.sections[1].widgets.first?.id, firstWidget, "the widget on screen keeps its id")
        XCTAssertEqual(store.page?.sections[2].widgets.first?.id, firstWidget + "#2")
        XCTAssertEqual(Set(widgetIDs).count, widgetIDs.count)
        XCTAssertEqual(store.diagnostics.notices.filter { $0.code == .duplicateSectionID }.count, 1)
        XCTAssertEqual(store.diagnostics.entries.filter { $0.kind == .duplicateID }.count, 1)
    }

    func testPrependingIdlessSectionsTwiceRenamesOnlyTheIncomingOnes() async throws {
        try await applyResponse(Self.idlessSections("prepend_sections"))
        let first = try XCTUnwrap(store.page?.sections.first?.id)
        let firstWidget = try XCTUnwrap(store.page?.sections.first?.widgets.first?.id)

        try await applyResponse(Self.idlessSections("prepend_sections"))

        // The new section comes first in the array, yet the one on screen keeps its id.
        XCTAssertEqual(sectionIDs, [first + "#2", first, "sec_top"])
        XCTAssertEqual(store.page?.sections[0].widgets.first?.id, firstWidget + "#2")
        XCTAssertEqual(store.page?.sections[1].widgets.first?.id, firstWidget, "the widget on screen keeps its id")
        XCTAssertEqual(Set(widgetIDs).count, widgetIDs.count)
    }

    func testIncomingWidgetNeverRenamesTheFooterOnScreen() async throws {
        try await applyResponse("""
        { "mutations": [ { "kind": "append_sections", "sections": [
          { "id": "sec_more", "widgets": [{ "type": "row", "data": {}, "id": "w_footer" }] }
        ] } ] }
        """)

        XCTAssertEqual(store.page?.footer?.widgets.first?.id, "w_footer")
        XCTAssertEqual(store.page?.sections.last?.widgets.first?.id, "w_footer#2")
    }

    func testReplacementCarryingAnIdOnScreenIsTheOneRenamed() async throws {
        try await applyResponse("""
        { "mutations": [
          { "kind": "replace_widget", "id": "w_top", "widget": { "type": "row", "data": {}, "id": "w_footer" } }
        ] }
        """)

        XCTAssertEqual(store.page?.footer?.widgets.first?.id, "w_footer")
        XCTAssertEqual(store.page?.sections.first?.widgets.first?.id, "w_footer#2")
    }

    func testAMutationWithoutCollisionsRenamesNothing() async throws {
        try await applyResponse("""
        { "mutations": [
          { "kind": "append_sections", "sections": [
            { "id": "sec_more", "widgets": [{ "type": "row", "data": {}, "id": "w_more" }] }
          ] },
          { "kind": "remove_widget", "id": "w_top" }
        ] }
        """)

        XCTAssertEqual(sectionIDs, ["sec_top", "sec_more"])
        XCTAssertEqual(widgetIDs, ["w_more", "w_footer"])
        XCTAssertTrue(store.diagnostics.notices.isEmpty)
        XCTAssertTrue(store.diagnostics.isEmpty)
    }
}
