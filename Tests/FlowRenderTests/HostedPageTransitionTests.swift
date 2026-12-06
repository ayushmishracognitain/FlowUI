#if canImport(AppKit)
import XCTest
import SwiftUI
import AppKit
import FlowCore
@testable import FlowRender

/// Renders a real `FlowPageView` in a window and checks what happens when new
/// content lands: a split page's first frame and a short page's next page.
@MainActor
final class HostedPageTransitionTests: XCTestCase {

    /// Every context each probe widget saw, in order, by widget id.
    @MainActor
    private final class ContextLog {
        static let shared = ContextLog()
        var contexts: [String: [FlowLayoutContext]] = [:]
    }

    private struct ProbeContent: WidgetContent {
        static let widgetType = "probe"
    }

    private struct ProbeView: WidgetView {
        let widgetID: String
        @Environment(\.flowLayoutContext) private var layout

        init(content: ProbeContent, context: WidgetContext) {
            widgetID = context.widgetID
        }

        var body: some View {
            Color.clear
                .frame(height: 20)
                .onChange(of: layout, initial: true) { _, layout in
                    ContextLog.shared.contexts[widgetID, default: []].append(layout)
                }
        }
    }

    /// Answers each page id from a table and records every request.
    private final class TableLoader: PageLoader, @unchecked Sendable {
        private let lock = NSLock()
        private let pages: [String: Data]
        private var log: [PageRequest] = []

        init(_ pages: [String: String]) {
            self.pages = pages.mapValues { Data($0.utf8) }
        }

        var requests: [PageRequest] {
            lock.withLock { log }
        }

        func loadPage(_ request: PageRequest) async throws -> Data {
            lock.withLock { log.append(request) }
            let key: String
            if case .nextPage = request.kind {
                key = request.pageID + "|next"
            } else {
                key = request.pageID
            }
            guard let data = pages[key] else { throw URLError(.fileDoesNotExist) }
            return data
        }
    }

    override func setUp() async throws {
        ContextLog.shared.contexts = [:]
    }

    private func registry() -> WidgetRegistry {
        let registry = WidgetRegistry()
        registry.register(ProbeView.self)
        return registry
    }

    private static func shortPage(_ id: String, more: Bool) -> String {
        let pagination = more ? #", "pagination": { "has_more": true, "postback": { "page": 2 } }"# : ""
        return """
        { "page": { "id": "\(id)", "sections": [ { "id": "s_\(id)",
          "widgets": [ { "type": "probe", "id": "\(id)_1", "data": {} } ] } ]\(pagination) } }
        """
    }

    private static let plainPage = """
    { "page": { "id": "plain", "sections": [
      { "id": "sec_a", "widgets": [ { "type": "probe", "id": "w_a", "data": {} } ] } ] } }
    """

    private static let splitPage = """
    {
      "page": {
        "id": "trip",
        "layout": { "split": { "from": "expanded" } },
        "sections": [
          { "id": "sec_primary", "pane": "primary", "widgets": [ { "type": "probe", "id": "w_day", "data": {} } ] },
          { "id": "sec_secondary", "pane": "secondary", "widgets": [ { "type": "probe", "id": "w_tip", "data": {} } ] }
        ]
      }
    }
    """

    /// A switch to another short page that has more lands while the sentinel is
    /// still on screen; the new page loads its own next page.
    func testShortSwitchedPageLoadsItsNextPage() async throws {
        let loader = TableLoader([
            "all": Self.shortPage("all", more: true),
            "all|next": Self.shortPage("all_more", more: true),
            "unread": Self.shortPage("unread", more: true),
            "unread|next": Self.shortPage("unread_more", more: false)
        ])
        let store = PageStore(pageID: "all", loader: loader, registry: registry())
        let window = host(FlowPageView(store: store), size: CGSize(width: 400, height: 800))
        defer { window.close() }

        await waitUntil { loader.requests.contains { $0.pageID == "all" && Self.isNext($0) } }
        try await store.switchPage(to: "unread")

        await waitUntil { loader.requests.contains { $0.pageID == "unread" && Self.isNext($0) } }
        await waitUntil { store.page?.allWidgets.map(\.id) == ["unread_1", "unread_more_1"] }
    }

    /// The first frame of a split page that replaces a plain page already shows
    /// its panes: no widget of it is ever laid out in one full width column.
    func testSplitPageThatLandsShowsItsPanesFromTheFirstFrame() async throws {
        let loader = TableLoader(["plain": Self.plainPage, "trip": Self.splitPage])
        let store = PageStore(pageID: "plain", loader: loader, registry: registry())
        let window = host(FlowPageView(store: store), size: CGSize(width: 867, height: 669))
        defer { window.close() }

        await waitUntil { ContextLog.shared.contexts["w_a"]?.last?.widthClass == .expanded }
        try await store.switchPage(to: "trip")
        await waitUntil { ContextLog.shared.contexts["w_tip"]?.contains { $0.pane == .secondary } == true }

        for id in ["w_day", "w_tip"] {
            let seen = ContextLog.shared.contexts[id] ?? []
            XCTAssertFalse(seen.isEmpty)
            XCTAssertTrue(seen.allSatisfy { $0.pane != nil }, "\(id) saw \(seen)")
        }
    }

    // MARK: - Helpers

    private static func isNext(_ request: PageRequest) -> Bool {
        if case .nextPage = request.kind { return true }
        return false
    }

    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Timed out waiting", file: file, line: line)
    }

    private func host<Content: View>(_ view: Content, size: CGSize) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(size)
        window.orderFront(nil)
        return window
    }
}
#endif
