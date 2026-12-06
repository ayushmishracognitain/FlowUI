#if canImport(AppKit)
import XCTest
import SwiftUI
import AppKit
import FlowCore
@testable import FlowRender

/// Renders a real `FlowPageView` in a window and checks that it measures its
/// container, decides the split from it, and follows a live resize without a
/// new request. Runs on macOS, where a view can be hosted without a simulator.
@MainActor
final class HostedPageLayoutTests: XCTestCase {

    /// The contexts each probe widget last saw, by widget id.
    @MainActor
    private final class ContextLog {
        static let shared = ContextLog()
        var contexts: [String: FlowLayoutContext] = [:]
    }

    private struct ContextProbeContent: WidgetContent {
        static let widgetType = "context_probe"
    }

    /// A host widget that reads `\.flowLayoutContext`, the way an app's own widget may.
    private struct ContextProbeView: WidgetView {
        let widgetID: String
        @Environment(\.flowLayoutContext) private var layout

        init(content: ContextProbeContent, context: WidgetContext) {
            widgetID = context.widgetID
        }

        var body: some View {
            Color.clear
                .frame(height: 20)
                .onChange(of: layout, initial: true) { _, layout in
                    ContextLog.shared.contexts[widgetID] = layout
                }
        }
    }

    override func setUp() async throws {
        ContextLog.shared.contexts = [:]
    }

    private func probeRegistry() -> WidgetRegistry {
        let registry = WidgetRegistry()
        registry.register(ContextProbeView.self)
        return registry
    }

    private final class CountingLoader: PageLoader, @unchecked Sendable {
        private let lock = NSLock()
        private let data: Data
        private var count = 0

        init(json: String) {
            data = Data(json.utf8)
        }

        var requests: Int {
            lock.lock()
            defer { lock.unlock() }
            return count
        }

        func loadPage(_ request: PageRequest) async throws -> Data {
            lock.withLock { count += 1 }
            return data
        }
    }

    private static let splitPage = """
    {
      "page": {
        "id": "trip",
        "layout": { "split": { "from": "expanded", "primary_fraction": 0.6 } },
        "sections": [
          { "id": "sec_itinerary", "pane": "primary",
            "widgets": [{ "type": "context_probe", "id": "w_day", "data": {} }] },
          { "id": "sec_trip_notes", "pane": "secondary",
            "widgets": [{ "type": "context_probe", "id": "w_tip", "data": {} }] }
        ]
      }
    }
    """

    private static let plainPage = """
    { "page": { "id": "plain", "sections": [ { "id": "sec_a", "widgets": [{ "type": "note", "id": "w_a" }] } ] } }
    """

    private static let cappedPage = """
    {
      "page": {
        "id": "notes",
        "layout": { "max_content_width": 640 },
        "sections": [ { "id": "sec_a", "widgets": [{ "type": "context_probe", "id": "w_note", "data": {} }] } ]
      }
    }
    """

    func testPageMeasuresItsContainerAndSplitsLive() async throws {
        let loader = CountingLoader(json: Self.splitPage)
        let store = PageStore(pageID: "trip", loader: loader, registry: probeRegistry())
        let window = host(FlowPageView(store: store), size: CGSize(width: 867, height: 669))
        defer { window.close() }

        let observer = try await waitForObserver(of: store) { $0.traits.showsPanes }
        XCTAssertEqual(observer.metrics.size, CGSize(width: 867, height: 669))
        XCTAssertEqual(observer.traits.widthClass, .expanded)

        let day = try await waitForContext("w_day") { $0.pane == .primary }
        XCTAssertEqual(day.containerSize.width, 519.6, accuracy: 0.001)
        XCTAssertEqual(day.widthClass, .compact)
        let tip = try await waitForContext("w_tip") { $0.pane == .secondary }
        XCTAssertEqual(tip.containerSize.width, 346.4, accuracy: 0.001)

        window.setContentSize(CGSize(width: 382, height: 644))
        _ = try await waitForObserver(of: store) { $0.traits.split == .single(.belowWidthClass) }
        XCTAssertEqual(observer.traits.widthClass, .compact)
        let stacked = try await waitForContext("w_tip") { $0.pane == nil }
        XCTAssertEqual(stacked.containerSize, CGSize(width: 382, height: 644))

        window.setContentSize(CGSize(width: 956, height: 440))
        _ = try await waitForObserver(of: store) { $0.traits.split == .single(.heightCompact) }

        window.setContentSize(CGSize(width: 867, height: 669))
        _ = try await waitForObserver(of: store) { $0.traits.showsPanes }
        XCTAssertEqual(loader.requests, 1, "a resize never fetches")
    }

    func testPlainPageNeverSplits() async throws {
        let store = PageStore(pageID: "plain", loader: CountingLoader(json: Self.plainPage), registry: WidgetRegistry())
        let window = host(FlowPageView(store: store), size: CGSize(width: 867, height: 669))
        defer { window.close() }

        let observer = try await waitForObserver(of: store) { $0.traits.widthClass == .expanded }
        XCTAssertEqual(observer.traits.split, .single(.notDeclared))
        XCTAssertEqual(observer.splitInput, .none)
    }

    func testContentColumnIsTheContainerOfItsWidgets() async throws {
        let store = PageStore(pageID: "notes", loader: CountingLoader(json: Self.cappedPage), registry: probeRegistry())
        let window = host(FlowPageView(store: store), size: CGSize(width: 867, height: 669))
        defer { window.close() }

        let column = try await waitForContext("w_note") { $0.containerSize.width == 640 }
        XCTAssertEqual(column.widthClass, .medium)
        XCTAssertNil(column.pane)

        window.setContentSize(CGSize(width: 382, height: 644))
        let narrow = try await waitForContext("w_note") { $0.containerSize.width == 382 }
        XCTAssertEqual(narrow.widthClass, .compact)
    }

    // MARK: - Helpers

    private func waitForContext(
        _ widgetID: String,
        until condition: (FlowLayoutContext) -> Bool
    ) async throws -> FlowLayoutContext {
        for _ in 0..<200 {
            if let context = ContextLog.shared.contexts[widgetID], condition(context) {
                return context
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("\(widgetID) last saw \(String(describing: ContextLog.shared.contexts[widgetID]))")
        return .unspecified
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

    /// Lets layout run until the page's observer satisfies `condition`, or fails after two seconds.
    private func waitForObserver(
        of store: PageStore,
        until condition: (FlowLayoutObserver) -> Bool
    ) async throws -> FlowLayoutObserver {
        for _ in 0..<200 {
            if let observer = store.layoutObserver, condition(observer) {
                return observer
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        let observer = try XCTUnwrap(store.layoutObserver, "the page never attached its observer")
        XCTFail("condition not met; traits \(observer.traits), size \(observer.metrics.size)")
        return observer
    }
}
#endif
