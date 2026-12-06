#if canImport(AppKit)
import XCTest
import SwiftUI
import AppKit
import FlowCore
@testable import FlowRender

/// Renders a page with a `nav` inside a `NavigationStack` in a window, once with
/// each placement, and checks where the first widget lands: below the hand drawn
/// bar under `.page`, at the top of the page under `.systemToolbar`, where the bar
/// is not drawn. Also checks that under `.systemToolbar` a widget keeps its
/// `@State` when the nav goes away, and that a host's own title stays when the
/// nav has none. Runs on macOS, where a view can be hosted without a simulator.
@MainActor
final class HostedNavigationPlacementTests: XCTestCase {

    /// The top edge, in window coordinates, the probe widget last had.
    @MainActor
    private final class FrameLog {
        static let shared = FrameLog()
        var top: CGFloat?
    }

    private struct TopProbeContent: WidgetContent {
        static let widgetType = "top_probe"
    }

    private struct TopProbeView: WidgetView {
        init(content: TopProbeContent, context: WidgetContext) {}

        var body: some View {
            Color.clear
                .frame(height: 20)
                .background {
                    GeometryReader { proxy in
                        Color.clear.onChange(of: proxy.frame(in: .global).minY, initial: true) { _, top in
                            FrameLog.shared.top = top
                        }
                    }
                }
        }
    }

    private struct StaticLoader: PageLoader {
        let json: String

        func loadPage(_ request: PageRequest) async throws -> Data {
            Data(json.utf8)
        }
    }

    private static let navPage = """
    {
      "page": {
        "id": "home",
        "nav": {
          "title": "Home",
          "right_buttons": [
            { "title": { "text": "" }, "icon": "bell", "action": { "type": "open_alerts" } }
          ]
        },
        "sections": [ { "id": "sec_a", "widgets": [{ "type": "top_probe", "id": "w_top", "data": {} }] } ]
      }
    }
    """

    override func setUp() async throws {
        FrameLog.shared.top = nil
    }

    func testSystemToolbarPlacementDoesNotDrawTheNavBar() async throws {
        let pageTop = try await probeTop(placement: .page)
        let toolbarTop = try await probeTop(placement: .systemToolbar)
        XCTAssertGreaterThan(pageTop, 20, "the hand drawn bar sits above the first widget")
        XCTAssertLessThan(toolbarTop, pageTop, "no hand drawn bar takes space under the system toolbar")
        XCTAssertEqual(pageTop - toolbarTop, Self.navBarHeight(), accuracy: 1)
    }

    // MARK: - Identity across a nav change

    /// The tokens the state probe has shown, one per `@State` the widget was given.
    @MainActor
    private final class StateLog {
        static let shared = StateLog()
        var tokens: [UUID] = []
    }

    private struct StateProbeContent: WidgetContent {
        static let widgetType = "state_probe"
    }

    /// A widget whose `@State` holds a token made once per view identity, so a new
    /// token means SwiftUI rebuilt the widget.
    private struct StateProbeView: WidgetView {
        @State private var token = UUID()

        init(content: StateProbeContent, context: WidgetContext) {}

        var body: some View {
            Color.clear
                .frame(height: 20)
                .onAppear {
                    if StateLog.shared.tokens.last != token {
                        StateLog.shared.tokens.append(token)
                    }
                }
                .onChange(of: token, initial: true) { _, token in
                    if StateLog.shared.tokens.last != token {
                        StateLog.shared.tokens.append(token)
                    }
                }
        }
    }

    /// Serves the given responses in order, then repeats the last one.
    private final class SequenceLoader: PageLoader, @unchecked Sendable {
        private let lock = NSLock()
        private var responses: [String]

        init(_ responses: [String]) {
            self.responses = responses
        }

        func loadPage(_ request: PageRequest) async throws -> Data {
            lock.withLock {
                Data((responses.count > 1 ? responses.removeFirst() : responses[0]).utf8)
            }
        }
    }

    private static func statePage(nav: String?) -> String {
        let navEntry = nav.map { "\"nav\": \($0)," } ?? ""
        return """
        {
          "page": {
            "id": "home",
            \(navEntry)
            "sections": [ { "id": "sec_a", "widgets": [{ "type": "state_probe", "id": "w_state", "data": {} }] } ]
          }
        }
        """
    }

    private static let titledNav = #"{ "title": "Home", "right_buttons": [{ "title": "Alerts", "icon": "bell" }] }"#
    private static let untitledNav = #"{ "right_buttons": [{ "title": "Alerts", "icon": "bell" }] }"#

    func testWidgetStateSurvivesANavThatGoesAwayUnderTheSystemToolbar() async throws {
        StateLog.shared.tokens = []
        let registry = WidgetRegistry()
        registry.register(StateProbeView.self)
        let loader = SequenceLoader([Self.statePage(nav: Self.titledNav), Self.statePage(nav: nil)])
        let store = PageStore(pageID: "home", loader: loader, registry: registry)
        let window = host(NavigationStack {
            FlowPageView(store: store)
                .flowNavigationPlacement(.systemToolbar)
        })
        defer { window.close() }

        try await waitUntil { store.page != nil && !StateLog.shared.tokens.isEmpty }
        // The window takes the title from the scene on a later pass than the widget's
        // first appearance, and on a slow machine that pass comes well after it.
        try await settle { window.title == "Home" }
        XCTAssertEqual(window.title, "Home")
        XCTAssertNotNil(store.page?.nav)

        await store.refresh()
        try await waitUntil { store.page?.nav == nil }
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(StateLog.shared.tokens.count, 1, "the widget kept its @State when the nav went away")
    }

    func testHostTitleStaysWhenTheNavHasNoTitle() async throws {
        let registry = WidgetRegistry()
        registry.register(StateProbeView.self)
        let loader = SequenceLoader([
            Self.statePage(nav: Self.untitledNav),
            Self.statePage(nav: nil),
            Self.statePage(nav: Self.titledNav)
        ])
        let store = PageStore(pageID: "home", loader: loader, registry: registry)
        let window = host(NavigationStack {
            FlowPageView(store: store)
                .flowNavigationPlacement(.systemToolbar)
                .navigationTitle("Host")
        })
        defer { window.close() }

        try await waitUntil { store.page?.nav != nil }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(window.title, "Host", "a nav without a title keeps the host's title")

        await store.refresh()
        try await waitUntil { store.page?.nav == nil }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(window.title, "Host", "a page without a nav keeps the host's title")

        await store.refresh()
        try await waitUntil { store.page?.nav?.title != nil }
        try await settle { window.title == "Home" }
        XCTAssertEqual(window.title, "Home", "the nav's title applies inside the host's, as `navigationTitle` does")
    }

    // MARK: - Helpers

    /// Shows `view` in a titled window that hands navigation titles to the window.
    private func host(_ view: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        hosting.sceneBridgingOptions = .all
        window.contentView = hosting
        window.orderFront(nil)
        return window
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("the condition never held")
    }

    /// Waits up to three seconds for `condition`, without failing, so the assertion
    /// after it reports the value that was actually there.
    private func settle(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The height `FlowNavBar` takes for the test page's nav, measured on its own.
    private static func navBarHeight() -> CGFloat {
        let nav = NavModel(
            title: TextData(text: "Home"),
            rightButtons: [ButtonData(title: TextData(text: ""), icon: IconData(symbol: "bell"))]
        )
        let hosting = NSHostingView(rootView: FlowNavBar(nav).frame(width: 600))
        return hosting.fittingSize.height
    }

    private func probeTop(placement: FlowNavigationPlacement) async throws -> CGFloat {
        FrameLog.shared.top = nil
        let registry = WidgetRegistry()
        registry.register(TopProbeView.self)
        let store = PageStore(pageID: "home", loader: StaticLoader(json: Self.navPage), registry: registry)
        let page = NavigationStack {
            FlowPageView(store: store)
                .flowNavigationPlacement(placement)
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: page)
        window.orderFront(nil)
        defer { window.close() }

        for _ in 0..<200 {
            if let top = FrameLog.shared.top, store.page != nil {
                // One more pass so the frame settles after the nav arrives with the page.
                try await Task.sleep(for: .milliseconds(50))
                return FrameLog.shared.top ?? top
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try XCTUnwrap(FrameLog.shared.top, "the probe widget never rendered")
    }
}
#endif
