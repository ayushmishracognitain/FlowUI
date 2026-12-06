#if canImport(AppKit)
import XCTest
import SwiftUI
import AppKit
import FlowCore
@testable import FlowRender

/// Renders a page with a `nav` inside a `NavigationStack` in a window, once with
/// each placement, and checks where the first widget lands: below the hand drawn
/// bar under `.page`, at the top of the page under `.systemToolbar`, where the bar
/// is not drawn. Runs on macOS, where a view can be hosted without a simulator.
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

    // MARK: - Helpers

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
