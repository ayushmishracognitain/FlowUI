import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// Responses that were requested for one page's content and land after a
/// `switch_page` put another page on screen.
@MainActor
final class PageContentRaceTests: XCTestCase {
    private struct RowContent: WidgetContent {
        static let widgetType = "row"
    }

    private struct RowView: WidgetView {
        init(content: RowContent, context: WidgetContext) {}

        var body: some View {
            Color.clear
        }
    }

    private struct Failure: Error {}

    /// Answers by "<pageID>|<kind>", and can hold any such key until released.
    private final class GateLoader: PageLoader, @unchecked Sendable {
        let lock = NSLock()
        var answers: [String: Data] = [:]
        var held: Set<String> = []
        var waiters: [String: CheckedContinuation<Void, Never>] = [:]
        var log: [String] = []

        static func key(_ request: PageRequest) -> String {
            let kind: String
            switch request.kind {
            case .initial: kind = "initial"
            case .refresh: kind = "refresh"
            case .nextPage: kind = "next"
            case .action: kind = "action"
            }
            return "\(request.pageID)|\(kind)"
        }

        func hold(_ key: String) {
            lock.withLock { _ = held.insert(key) }
        }

        func release(_ key: String) {
            let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                held.remove(key)
                return waiters.removeValue(forKey: key)
            }
            waiter?.resume()
        }

        func requested(_ key: String) -> Bool {
            lock.withLock { log.contains(key) }
        }

        func loadPage(_ request: PageRequest) async throws -> Data {
            let key = Self.key(request)
            let mustWait = lock.withLock { () -> Bool in
                log.append(key)
                return held.contains(key)
            }
            if mustWait {
                await withCheckedContinuation { continuation in
                    let stillHeld = lock.withLock { () -> Bool in
                        guard held.contains(key) else { return false }
                        waiters[key] = continuation
                        return true
                    }
                    if !stillHeld {
                        continuation.resume()
                    }
                }
            }
            return try lock.withLock { () throws -> Data in
                guard let data = answers[key] else { throw Failure() }
                return data
            }
        }
    }

    private static func page(_ id: String, rows: [String], more: Bool) -> Data {
        let widgets = rows.map { #"{ "type": "row", "id": "\#($0)" }"# }.joined(separator: ",")
        let pagination = more ? #", "pagination": { "has_more": true, "postback": { "page": 2 } }"# : ""
        let section = #"{ "id": "s_\#(id)", "widgets": [\#(widgets)] }"#
        return Data(#"{ "page": { "id": "\#(id)", "sections": [ \#(section) ]\#(pagination) } }"#.utf8)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(condition(), "timed out")
    }

    private func makeStore(_ loader: GateLoader) -> PageStore {
        let registry = WidgetRegistry()
        registry.register(RowView.self)
        return PageStore(pageID: "all", loader: loader, registry: registry)
    }

    /// The next page of the old page, requested while a switch was in flight, is
    /// not merged into the new page even though both use the same cursor.
    func testPaginationOfTheOldPageIsNotMergedIntoTheSwitchedPage() async throws {
        let loader = GateLoader()
        loader.answers["all|initial"] = Self.page("all", rows: ["a1"], more: true)
        loader.answers["all|next"] = Self.page("all", rows: ["a2_old_page"], more: false)
        loader.answers["unread|initial"] = Self.page("unread", rows: ["u1"], more: true)
        let store = makeStore(loader)
        await store.loadInitial()

        loader.hold("unread|initial")
        loader.hold("all|next")
        let switching = Task { try await store.switchPage(to: "unread") }
        await waitUntil { loader.requested("unread|initial") }
        let paging = Task { await store.loadNextPage() }
        await waitUntil { loader.requested("all|next") }

        loader.release("unread|initial")
        try await switching.value
        XCTAssertEqual(store.currentPageID, "unread")
        loader.release("all|next")
        await paging.value

        let ids = store.page?.allWidgets.map(\.id) ?? []
        XCTAssertEqual(ids, ["u1"])
        XCTAssertEqual(store.page?.pagination?.hasMore, true)
    }

    /// A switch cancels pagination already in flight, so a next page that is
    /// still being fetched when the new page lands never reaches it.
    func testShowingNewContentCancelsPaginationInFlight() async throws {
        let loader = GateLoader()
        loader.answers["all|initial"] = Self.page("all", rows: ["a1"], more: true)
        loader.answers["all|next"] = Self.page("all", rows: ["a2"], more: false)
        loader.answers["unread|initial"] = Self.page("unread", rows: ["u1"], more: false)
        let store = makeStore(loader)
        await store.loadInitial()

        loader.hold("all|next")
        let paging = Task { await store.loadNextPage() }
        await waitUntil { loader.requested("all|next") }
        try await store.switchPage(to: "unread")
        loader.release("all|next")
        await paging.value

        XCTAssertEqual(store.page?.allWidgets.map(\.id), ["u1"])
        XCTAssertFalse(store.isLoadingMore)
    }

    /// An `api` action fired on the old page whose response lands after a switch
    /// leaves the switched page alone, says so, and still shows its toast.
    func testAPIResponseOfTheOldPageIsNotAppliedToTheSwitchedPage() async throws {
        let loader = GateLoader()
        loader.answers["all|initial"] = Self.page("all", rows: ["a1"], more: false)
        loader.answers["unread|initial"] = Self.page("unread", rows: ["u1"], more: false)
        loader.answers["all|action"] = Data(#"""
        { "mutations": [ { "kind": "replace_page", "page": { "id": "all", "sections": [
          { "id": "s_all", "widgets": [ { "type": "row", "id": "a1_replaced" } ] } ] } } ],
          "toast": { "message": "Saved" } }
        """#.utf8)
        let store = makeStore(loader)
        await store.loadInitial()

        var reports: [String] = []
        let dispatcher = ActionDispatcher()
        dispatcher.register(APIActionHandler(report: { reports.append($0) }))
        let presenter = FlowPresenter()
        loader.hold("all|action")
        dispatcher.dispatch(
            ActionData(type: "api"),
            context: ActionContext(sourceWidgetID: "a1", pageStore: store, presenter: presenter)
        )
        await waitUntil { loader.requested("all|action") }
        try await store.switchPage(to: "unread")
        XCTAssertEqual(store.page?.id, "unread")
        loader.release("all|action")
        await waitUntil { dispatcher.log.count == 1 }

        XCTAssertEqual(store.page?.id, "unread")
        XCTAssertEqual(store.page?.allWidgets.map(\.id), ["u1"])
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(presenter.toast?.message, "Saved")
    }

    /// An `api` response still applies when nothing replaced the page meanwhile.
    func testAPIResponseAppliesWhenThePageStayed() async throws {
        let loader = GateLoader()
        loader.answers["all|initial"] = Self.page("all", rows: ["a1"], more: false)
        loader.answers["all|action"] = Data(#"""
        { "mutations": [ { "kind": "replace_widget", "widget": { "type": "row", "id": "a1" } },
          { "kind": "append_sections",
            "sections": [ { "id": "s2", "widgets": [ { "type": "row", "id": "a2" } ] } ] } ] }
        """#.utf8)
        let store = makeStore(loader)
        await store.loadInitial()
        let generation = store.contentGeneration

        let dispatcher = ActionDispatcher()
        dispatcher.dispatch(
            ActionData(type: "api"),
            context: ActionContext(sourceWidgetID: "a1", pageStore: store, presenter: FlowPresenter())
        )
        await waitUntil { store.page?.allWidgets.count == 2 }
        XCTAssertEqual(store.contentGeneration, generation, "a mutation is not new page content")
    }

    /// Every load, refresh and switch that shows a page moves the generation on.
    func testShowingContentAdvancesTheGeneration() async throws {
        let loader = GateLoader()
        loader.answers["all|initial"] = Self.page("all", rows: ["a1"], more: false)
        loader.answers["all|refresh"] = Self.page("all", rows: ["a1"], more: false)
        loader.answers["unread|initial"] = Self.page("unread", rows: ["u1"], more: false)
        let store = makeStore(loader)
        let start = store.contentGeneration
        await store.loadInitial()
        let loaded = store.contentGeneration
        XCTAssertGreaterThan(loaded, start)
        await store.refresh()
        let refreshed = store.contentGeneration
        XCTAssertGreaterThan(refreshed, loaded)
        try await store.switchPage(to: "unread")
        XCTAssertGreaterThan(store.contentGeneration, refreshed)
    }
}
