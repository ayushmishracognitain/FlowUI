import XCTest
import SwiftUI
import FlowCore
import FlowRender
@testable import FlowWidgets

/// Widget state of the widgets inside a `thread`: scoped by the thread's id and
/// the row's path, while the widgets keep the ids of the payload.
@MainActor
final class ThreadStateScopeTests: XCTestCase {

    /// What each rendered probe saw: its own id and the count in its state.
    @MainActor
    private final class Seen {
        static let shared = Seen()
        var entries: [(id: String, count: Int?)] = []
    }

    private struct CountProbeContent: WidgetContent {
        static let widgetType = "count_probe"
    }

    /// A stateful host widget that reads its count the way a stepper does.
    private struct CountProbeView: WidgetView {
        let context: WidgetContext

        init(content: CountProbeContent, context: WidgetContext) {
            self.context = context
        }

        var body: some View {
            let count: Int? = context.state.value(widgetID: context.widgetID, key: "count")
            Seen.shared.entries.append((context.widgetID, count))
            return Color.clear.frame(width: 10, height: 10)
        }
    }

    override func setUp() async throws {
        Seen.shared.entries = []
    }

    private func probe(_ id: String) -> AnyWidget {
        AnyWidget(id: id, type: CountProbeContent.widgetType, content: CountProbeContent())
    }

    /// Renders a thread whose root is "post" with one reply "reply", against `store`.
    private func render(threadID: String, store: WidgetStateStore) {
        let registry = WidgetRegistry()
        FlowWidgets.register(on: registry)
        registry.register(CountProbeView.self)
        let thread = FlowThreadWidget(
            content: FlowThreadContent(root: probe("post"), replies: [FlowThreadReply(widget: probe("reply"))]),
            context: WidgetContext(widgetID: threadID, actions: .none, state: store) { _, _ in }
        )
        .frame(width: 200)
        .environment(\.flowRegistry, registry)
        .environment(\.flowStateStore, store)
        _ = ImageRenderer(content: thread).cgImage
    }

    func testRepliesWithTheSameIDInTwoThreadsKeepSeparateState() {
        let store = WidgetStateStore()
        let reply = ThreadRowID.root("post").child("reply", occurrence: 0)
        let scope = FlowThreadWidget.stateScope(threadID: "thread_a", row: reply)
        store.scoped(scope).set(3, widgetID: "reply", key: "count")
        store.set(9, widgetID: "reply", key: "count")

        render(threadID: "thread_a", store: store)
        let inA = Seen.shared.entries.last { $0.id == "reply" }
        XCTAssertEqual(inA?.count, 3)

        Seen.shared.entries = []
        render(threadID: "thread_b", store: store)
        let inB = Seen.shared.entries.last { $0.id == "reply" }
        XCTAssertNotNil(inB, "the reply rendered with the id of the payload")
        XCTAssertNil(inB?.count, "another thread's reply, and the page's own widget, keep their state")
    }

    func testScopesDifferByThreadAndByPath() {
        let root = ThreadRowID.root("post")
        let reply = root.child("reply", occurrence: 0)
        let scopes: Set<String> = [
            FlowThreadWidget.stateScope(threadID: "a", row: root),
            FlowThreadWidget.stateScope(threadID: "a", row: reply),
            FlowThreadWidget.stateScope(threadID: "b", row: reply),
            FlowThreadWidget.stateScope(threadID: "a", row: root.child("reply", occurrence: 1))
        ]
        XCTAssertEqual(scopes.count, 4)
    }
}
