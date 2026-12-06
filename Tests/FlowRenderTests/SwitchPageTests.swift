import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// The `switch_page` action and `PageStore.switchPage(to:)`: a page swapped in
/// place, with the old content kept until the new one lands.
@MainActor
final class SwitchPageTests: XCTestCase {

    // MARK: - Fixtures

    private struct RowContent: WidgetContent {
        static let widgetType = "row"
    }

    private struct RowView: WidgetView {
        init(content: RowContent, context: WidgetContext) {}

        var body: some View {
            Color.clear.frame(height: 10)
        }
    }

    private struct LoaderFailure: Error {}

    /// A loader that records every request, answers from a table of pages, can
    /// hold a page until released, and can fail a page.
    private final class SpyLoader: PageLoader, @unchecked Sendable {
        private let lock = NSLock()
        private var pages: [String: Data] = [:]
        private var failing: Set<String> = []
        private var held: Set<String> = []
        private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]
        private var log: [PageRequest] = []

        var requests: [PageRequest] {
            lock.withLock { log }
        }

        func serve(_ id: String, _ data: Data) {
            lock.withLock { pages[id] = data }
        }

        func fail(_ id: String) {
            lock.withLock { _ = failing.insert(id) }
        }

        func hold(_ id: String) {
            lock.withLock { _ = held.insert(id) }
        }

        func release(_ id: String) {
            let resumed = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                held.remove(id)
                return waiters.removeValue(forKey: id) ?? []
            }
            resumed.forEach { $0.resume() }
        }

        func loadPage(_ request: PageRequest) async throws -> Data {
            let id = request.pageID
            let mustWait = lock.withLock { () -> Bool in
                log.append(request)
                return held.contains(id)
            }
            if mustWait {
                await withCheckedContinuation { continuation in
                    let stillHeld = lock.withLock { () -> Bool in
                        guard held.contains(id) else { return false }
                        waiters[id, default: []].append(continuation)
                        return true
                    }
                    if !stillHeld {
                        continuation.resume()
                    }
                }
            }
            return try lock.withLock { () throws -> Data in
                if failing.contains(id) {
                    throw LoaderFailure()
                }
                guard let data = pages[id] else {
                    throw LoaderFailure()
                }
                return data
            }
        }
    }

    /// A page with a filter rail in a sticky header and one section of rows. The
    /// rail and the section keep their ids across every variant.
    private static func page(_ id: String, rows: [String], paginates: Bool = false) -> Data {
        let rowJSON = rows.map { #"{ "type": "row", "id": "\#($0)" }"# }.joined(separator: ",")
        let pagination = paginates ? #", "pagination": { "has_more": true, "postback": { "after": 1 } }"# : ""
        return Data("""
        {
          "page": {
            "id": "\(id)",
            "header": {
              "sticky": true,
              "widgets": [
                {
                  "type": "row",
                  "id": "filter_rail",
                  "actions": { "tap": { "type": "switch_page", "page_id": "reading_unread" } }
                }
              ]
            },
            "sections": [ { "id": "sec_rows", "widgets": [\(rowJSON)] } ]\(pagination)
          }
        }
        """.utf8)
    }

    private var loader: SpyLoader!
    private var store: PageStore!
    /// Held by the test, since a dispatcher drops the actions of its own that
    /// are still routing once it is released.
    private var dispatcher: ActionDispatcher?

    override func setUp() async throws {
        loader = SpyLoader()
        loader.serve("reading_all", Self.page("reading_all", rows: ["book_1", "book_2", "book_3"]))
        loader.serve("reading_unread", Self.page("reading_unread", rows: ["book_2"], paginates: true))
        loader.serve("reading_finished", Self.page("reading_finished", rows: ["book_1", "book_3"]))
        let registry = WidgetRegistry()
        registry.register(RowView.self)
        store = PageStore(pageID: "reading_all", loader: loader, registry: registry)
        await store.loadInitial()
        XCTAssertEqual(store.page?.id, "reading_all")
    }

    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), "Timed out waiting", file: file, line: line)
    }

    private func rowIDs() -> [String] {
        store.page?.sections.first?.widgets.map(\.id) ?? []
    }

    private func kindName(_ kind: PageRequest.Kind) -> String {
        switch kind {
        case .initial: "initial"
        case .refresh: "refresh"
        case .nextPage: "next_page"
        case .action: "action"
        }
    }

    // MARK: - The store

    func testSwitchRequestsTheNewPage() async throws {
        try await store.switchPage(to: "reading_unread")

        let last = try XCTUnwrap(loader.requests.last)
        XCTAssertEqual(last.pageID, "reading_unread")
        XCTAssertEqual(kindName(last.kind), "initial")
        XCTAssertEqual(store.page?.id, "reading_unread")
        XCTAssertEqual(rowIDs(), ["book_2"])
    }

    func testCurrentPageIDFollowsTheSwitchWhilePageIDStays() async throws {
        XCTAssertEqual(store.currentPageID, "reading_all")
        try await store.switchPage(to: "reading_finished")

        XCTAssertEqual(store.pageID, "reading_all")
        XCTAssertEqual(store.currentPageID, "reading_finished")
    }

    func testOldContentStaysWhileTheNewPageIsInFlight() async throws {
        loader.hold("reading_unread")
        let switching = Task { try await store.switchPage(to: "reading_unread") }
        await waitUntil { self.loader.requests.count == 2 }

        XCTAssertTrue(store.isSwitchingPage)
        XCTAssertEqual(store.page?.id, "reading_all")
        XCTAssertEqual(rowIDs(), ["book_1", "book_2", "book_3"])
        XCTAssertEqual(store.currentPageID, "reading_all")

        loader.release("reading_unread")
        try await switching.value
        XCTAssertFalse(store.isSwitchingPage)
        XCTAssertEqual(store.page?.id, "reading_unread")
    }

    func testFailedSwitchKeepsTheCurrentPage() async {
        loader.fail("reading_finished")
        store.stateStore.set(4, widgetID: "book_1", key: "count")

        do {
            try await store.switchPage(to: "reading_finished")
            XCTFail("The switch should have thrown")
        } catch {
            XCTAssertFalse(error is CancellationError)
        }

        guard case .loaded(let page) = store.state else {
            return XCTFail("A failed switch replaced a healthy page with \(store.state)")
        }
        XCTAssertEqual(page.id, "reading_all")
        XCTAssertEqual(store.currentPageID, "reading_all")
        XCTAssertFalse(store.isSwitchingPage)
        XCTAssertEqual(store.stateStore.value(widgetID: "book_1", key: "count"), 4)
    }

    func testTwoQuickSwitchesEndOnTheSecond() async throws {
        loader.hold("reading_unread")
        let first = Task { try await store.switchPage(to: "reading_unread") }
        await waitUntil { self.loader.requests.count == 2 }

        try await store.switchPage(to: "reading_finished")
        XCTAssertEqual(store.page?.id, "reading_finished")

        // The older response lands after the newer one and must not win.
        loader.release("reading_unread")
        do {
            try await first.value
            XCTFail("The superseded switch should report cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(store.page?.id, "reading_finished")
        XCTAssertEqual(store.currentPageID, "reading_finished")
    }

    func testRefreshNextPageAndActionsUseTheNewPage() async throws {
        try await store.switchPage(to: "reading_unread")

        await store.refresh()
        var last = try XCTUnwrap(loader.requests.last)
        XCTAssertEqual(last.pageID, "reading_unread")
        XCTAssertEqual(kindName(last.kind), "refresh")

        await store.loadNextPage()
        last = try XCTUnwrap(loader.requests.last)
        XCTAssertEqual(last.pageID, "reading_unread")
        XCTAssertEqual(kindName(last.kind), "next_page")

        _ = try? await store.performAction(payload: .object(["type": .string("api")]))
        last = try XCTUnwrap(loader.requests.last)
        XCTAssertEqual(last.pageID, "reading_unread")
        XCTAssertEqual(kindName(last.kind), "action")

        await store.retry()
        last = try XCTUnwrap(loader.requests.last)
        XCTAssertEqual(last.pageID, "reading_unread")
    }

    func testSwitchResetsWidgetState() async throws {
        store.stateStore.set(4, widgetID: "book_2", key: "count")
        try await store.switchPage(to: "reading_unread")

        let count: Int? = store.stateStore.value(widgetID: "book_2", key: "count")
        XCTAssertNil(count)
    }

    func testRequestsListSwitchPageAmongTheActionTypes() async throws {
        try await store.switchPage(to: "reading_unread")
        let client = try XCTUnwrap(loader.requests.last?.client)
        XCTAssertTrue(client.actionTypes.contains("switch_page"))
        XCTAssertEqual(client.headerFields["Flow-Action-Types"]?.contains("switch_page"), true)
    }

    // MARK: - The action

    @discardableResult
    private func dispatch(
        _ json: String,
        handler: SwitchPageActionHandler? = nil,
        presenter: FlowPresenter = FlowPresenter(),
        fromSheet sheetID: String? = nil
    ) -> FlowPresenter {
        let dispatcher = ActionDispatcher()
        self.dispatcher = dispatcher
        if let handler {
            dispatcher.register(handler)
        }
        let action = try? JSONDecoder().decode(ActionData.self, from: Data(json.utf8))
        guard let action else {
            XCTFail("The action did not decode: \(json)")
            return presenter
        }
        let context = ActionContext(
            sourceWidgetID: "filter_rail",
            pageStore: store,
            presenter: presenter,
            sourceSheetID: sheetID
        )
        dispatcher.dispatch(action, context: context)
        return presenter
    }

    func testActionSwitchesInPlaceWithoutTouchingThePresenter() async {
        let presenter = dispatch(#"{ "type": "switch_page", "page_id": "reading_finished" }"#)
        await waitUntil { self.store.page?.id == "reading_finished" }

        XCTAssertNil(presenter.toast)
        XCTAssertNil(presenter.activeSheet)
        XCTAssertFalse(presenter.dismissRequested)
    }

    func testActionFailureKeepsThePageAndShowsAToast() async {
        loader.fail("reading_finished")
        let presenter = dispatch(#"{ "type": "switch_page", "page_id": "reading_finished" }"#)
        await waitUntil { presenter.toast != nil }

        XCTAssertEqual(presenter.toast?.message, SwitchPageActionHandler.failureMessage)
        XCTAssertEqual(store.page?.id, "reading_all")
        XCTAssertEqual(store.currentPageID, "reading_all")
    }

    func testActionWithoutPageIDDoesNothingAndReports() async {
        var reports: [String] = []
        let handler = SwitchPageActionHandler(report: { reports.append($0) })
        let presenter = dispatch(#"{ "type": "switch_page" }"#, handler: handler)
        await waitUntil { !reports.isEmpty }

        XCTAssertEqual(reports.count, 1)
        XCTAssertTrue(reports.first?.contains("page_id") == true)
        XCTAssertEqual(loader.requests.count, 1)
        XCTAssertEqual(store.page?.id, "reading_all")
        XCTAssertNil(presenter.toast)
    }

    func testActionDecodesWithAndWithoutPageID() throws {
        let decoder = JSONDecoder()
        func action(_ json: String) throws -> ActionData {
            try decoder.decode(ActionData.self, from: Data(json.utf8))
        }
        let full = try action(#"{ "type": "switch_page", "page_id": "notes" }"#)
        XCTAssertEqual(full.type, "switch_page")
        XCTAssertEqual(try full.payload(FlowSwitchPageAction.self).pageID, "notes")

        let bare = try action(#"{ "type": "switch_page" }"#)
        XCTAssertEqual(bare.type, "switch_page")
        XCTAssertNil(try bare.payload(FlowSwitchPageAction.self).pageID)

        let empty = try action(#"{ "type": "switch_page", "page_id": "" }"#)
        XCTAssertNil(try empty.payload(FlowSwitchPageAction.self).pageID)

        let wrongType = try action(#"{ "type": "switch_page", "page_id": 7 }"#)
        XCTAssertNil(try wrongType.payload(FlowSwitchPageAction.self).pageID)
    }

    func testWidgetCarryingTheActionDecodesWithAndWithoutPageID() async throws {
        let json = Data("""
        {
          "page": {
            "id": "reading_all",
            "sections": [ { "id": "sec_rows", "widgets": [
              { "type": "row", "id": "with_id", "actions": { "tap": { "type": "switch_page", "page_id": "notes" } } },
              { "type": "row", "id": "without_id", "actions": { "tap": { "type": "switch_page" } } }
            ] } ]
          }
        }
        """.utf8)
        loader.serve("reading_all", json)
        await store.refresh()

        let widgets = try XCTUnwrap(store.page?.sections.first?.widgets)
        XCTAssertEqual(widgets.map(\.id), ["with_id", "without_id"])
        XCTAssertEqual(try widgets[0].actions.tap?.payload(FlowSwitchPageAction.self).pageID, "notes")
        XCTAssertEqual(widgets[1].actions.tap?.type, "switch_page")
        XCTAssertNil(try widgets[1].actions.tap?.payload(FlowSwitchPageAction.self).pageID)
    }
}

/// `switch_page` fired from a widget inside a presented sheet.
extension SwitchPageTests {
    private static let switchToFinished = #"{ "type": "switch_page", "page_id": "reading_finished" }"#

    private func presenterShowingFilterSheet() -> FlowPresenter {
        let presenter = FlowPresenter()
        presenter.present(sheet: SheetModel(id: "filters"))
        return presenter
    }

    func testSwitchFromTheSheetClosesItOnceTheNewPageLands() async {
        let presenter = presenterShowingFilterSheet()
        loader.hold("reading_finished")
        dispatch(Self.switchToFinished, presenter: presenter, fromSheet: "filters")
        await waitUntil { self.loader.requests.count == 2 }

        // Still in flight: the sheet stays over the old page.
        XCTAssertEqual(presenter.activeSheet?.id, "filters")
        XCTAssertEqual(store.page?.id, "reading_all")

        loader.release("reading_finished")
        await waitUntil { presenter.activeSheet == nil }
        XCTAssertEqual(store.page?.id, "reading_finished")
        XCTAssertFalse(presenter.dismissRequested)
        XCTAssertNil(presenter.toast)
    }

    func testFailedSwitchFromTheSheetKeepsItOpenAndShowsAToast() async {
        let presenter = presenterShowingFilterSheet()
        loader.fail("reading_finished")
        dispatch(Self.switchToFinished, presenter: presenter, fromSheet: "filters")
        await waitUntil { presenter.toast != nil }

        XCTAssertEqual(presenter.toast?.message, SwitchPageActionHandler.failureMessage)
        XCTAssertEqual(presenter.activeSheet?.id, "filters")
        XCTAssertEqual(store.page?.id, "reading_all")
    }

    func testSwitchFromThePageLeavesAPresentedSheetOpen() async {
        let presenter = presenterShowingFilterSheet()
        dispatch(Self.switchToFinished, presenter: presenter)
        await waitUntil { self.store.page?.id == "reading_finished" }

        XCTAssertEqual(presenter.activeSheet?.id, "filters")
    }

    func testSwitchFromAnEarlierSheetLeavesTheCurrentSheetOpen() async {
        let presenter = FlowPresenter()
        presenter.present(sheet: SheetModel(id: "sort_options"))
        dispatch(Self.switchToFinished, presenter: presenter, fromSheet: "filters")
        await waitUntil { self.store.page?.id == "reading_finished" }

        XCTAssertEqual(presenter.activeSheet?.id, "sort_options")
    }

    func testSwitchFromASheetThatWasClosedAndReopenedLeavesTheReopenedSheetOpen() async {
        let presenter = presenterShowingFilterSheet()
        loader.hold("reading_finished")
        dispatch(Self.switchToFinished, presenter: presenter, fromSheet: "filters")
        await waitUntil { self.loader.requests.count == 2 }

        presenter.activeSheet = nil
        presenter.present(sheet: SheetModel(id: "filters"))
        loader.release("reading_finished")
        await waitUntil { self.store.page?.id == "reading_finished" }

        XCTAssertEqual(presenter.activeSheet?.id, "filters")
    }
}

// MARK: - Diagnostics

extension SwitchPageTests {

    func testSupersededSwitchLeavesTheDiagnosticsOfThePageOnScreen() async throws {
        // A page with a widget type nobody registered, so its decode records a problem.
        loader.serve("reading_noisy", Data("""
        { "page": { "id": "reading_noisy", "sections": [ { "id": "sec_rows", "widgets": [
          { "type": "row", "id": "book_1" }, { "type": "mystery", "id": "odd" }
        ] } ] } }
        """.utf8))
        loader.hold("reading_noisy")
        let first = Task { try await store.switchPage(to: "reading_noisy") }
        await waitUntil { self.loader.requests.count == 2 }

        try await store.switchPage(to: "reading_finished")
        let shown = store.diagnostics
        let shownEntries = shown.entries.map(\.message)

        // The superseded response decodes after the newer page landed.
        loader.release("reading_noisy")
        _ = try? await first.value
        XCTAssertEqual(store.page?.id, "reading_finished")
        XCTAssertTrue(store.diagnostics === shown, "the diagnostics belong to the page on screen")
        XCTAssertEqual(store.diagnostics.entries.map(\.message), shownEntries)
        XCTAssertFalse(store.diagnostics.entries.contains { $0.kind == .unknownType })
    }

    func testSwitchThatLandsBringsItsOwnDiagnostics() async throws {
        loader.serve("reading_noisy", Data("""
        { "page": { "id": "reading_noisy", "sections": [ { "id": "sec_rows", "widgets": [
          { "type": "row", "id": "book_1" }, { "type": "mystery", "id": "odd" }
        ] } ] } }
        """.utf8))
        let before = store.diagnostics

        try await store.switchPage(to: "reading_noisy")

        XCTAssertFalse(store.diagnostics === before)
        XCTAssertTrue(store.diagnostics.entries.contains { $0.kind == .unknownType })
    }
}
