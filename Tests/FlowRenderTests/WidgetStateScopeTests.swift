import XCTest
@testable import FlowRender

/// `WidgetStateStore.scoped(_:)`: separate entries for one id, one shared reset.
@MainActor
final class WidgetStateScopeTests: XCTestCase {

    func testScopedViewsKeepSeparateValuesForOneID() {
        let store = WidgetStateStore()
        let first = store.scoped("first")
        let second = store.scoped("second")
        first.set(1, widgetID: "stepper", key: "count")
        second.set(2, widgetID: "stepper", key: "count")

        XCTAssertEqual(first.value(widgetID: "stepper", key: "count"), 1)
        XCTAssertEqual(second.value(widgetID: "stepper", key: "count"), 2)
        XCTAssertNil(store.value(widgetID: "stepper", key: "count") as Int?)
        XCTAssertEqual(store.scoped("first").value(widgetID: "stepper", key: "count"), 1, "a view of a scope sees it")
        XCTAssertNil(first.scoped("inner").value(widgetID: "stepper", key: "count") as Int?)
    }

    func testResetClearsEveryScope() {
        let store = WidgetStateStore()
        let scoped = store.scoped("thread")
        scoped.set(true, widgetID: "row", key: "open")
        store.set(true, widgetID: "row", key: "open")

        scoped.reset()

        XCTAssertNil(store.value(widgetID: "row", key: "open") as Bool?)
        XCTAssertNil(store.scoped("thread").value(widgetID: "row", key: "open") as Bool?)
    }
}
