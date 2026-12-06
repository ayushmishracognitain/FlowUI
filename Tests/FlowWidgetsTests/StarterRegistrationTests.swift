import XCTest
import SwiftUI
import FlowCore
import FlowRender
@testable import FlowWidgets

/// How the starter library treats widget types a host registered first.
final class StarterRegistrationTests: XCTestCase {

    private func decodeContent(_ type: String, on registry: WidgetRegistry) throws -> any WidgetContent {
        let json = #"{ "type": "\#(type)", "id": "w", "data": { "label": "host" } }"#
        let decoder = FlowDecoder.make(widgetDecoding: registry, diagnostics: nil)
        return try decoder.decode(AnyWidget.self, from: Data(json.utf8)).content
    }

    func testHostThreadRegisteredFirstIsKept() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        registry.register(HostThreadWidget.self)
        FlowWidgets.register(on: registry)

        XCTAssertTrue(try decodeContent("thread", on: registry) is HostThreadContent)
    }

    func testStarterThreadIsUsedWhenTheHostHasNone() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        FlowWidgets.register(on: registry)

        XCTAssertTrue(registry.registeredTypes.contains("thread"))
    }

    func testFirstReleaseStartersStillReplaceAHostWidgetRegisteredFirst() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        registry.register(HostBannerWidget.self)
        FlowWidgets.register(on: registry)

        XCTAssertFalse(try decodeContent("banner", on: registry) is HostBannerContent)
    }

    func testFirstReleaseIsTheOneZeroLibrary() {
        let names = FlowWidgets.firstRelease.map { $0.typeName }
        XCTAssertEqual(names, [
            "title_block", "image_text_card", "separator", "button_row",
            "tag_rail", "banner", "stepper_row", "accordion"
        ])
    }

    func testAllContainsFirstReleaseThenTheLaterStarters() {
        let all = FlowWidgets.all.map { $0.typeName }
        let first = FlowWidgets.firstRelease.map { $0.typeName }
        XCTAssertEqual(Array(all.prefix(first.count)), first)
        XCTAssertTrue(all.contains("thread"))
        XCTAssertEqual(Set(all).count, all.count)
    }

    func testOnlyStartersOutsideTheFirstReleaseYield() {
        for type in FlowWidgets.firstRelease {
            XCTAssertFalse(FlowWidgets.shipsAfterFirstRelease(type), type.typeName)
        }
        let later = FlowWidgets.all.filter(FlowWidgets.shipsAfterFirstRelease)
        XCTAssertEqual(later.map { $0.typeName }, ["thread"])
    }

    func testEveryLaterStarterYieldsToAHostWidgetRegisteredFirst() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        registry.register(HostThreadWidget.self)
        FlowWidgets.register(on: registry)

        for type in FlowWidgets.all where FlowWidgets.shipsAfterFirstRelease(type) {
            XCTAssertTrue(registry.registeredTypes.contains(type.typeName))
        }
        XCTAssertTrue(try decodeContent("thread", on: registry) is HostThreadContent)
        XCTAssertFalse(try decodeContent("banner", on: registry) is HostBannerContent)
    }

    func testRegisteringAllDirectlyReplacesAHostThread() throws {
        // The reason `register(on:)` is the documented way: `all` on its own does not yield.
        let registry = WidgetRegistry(unknownPolicy: .skip)
        registry.register(HostThreadWidget.self)
        registry.register(FlowWidgets.all)

        XCTAssertFalse(try decodeContent("thread", on: registry) is HostThreadContent)
    }

    func testHostWidgetRegisteredAfterTheLibraryWins() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        FlowWidgets.register(on: registry)
        registry.register(HostThreadWidget.self)

        XCTAssertTrue(try decodeContent("thread", on: registry) is HostThreadContent)
    }
}

private extension WidgetView {
    nonisolated static var typeName: String { Content.widgetType }
}

private struct HostThreadContent: WidgetContent {
    static let widgetType = "thread"
    var label: String?
}

private struct HostThreadWidget: WidgetView {
    let content: HostThreadContent
    init(content: HostThreadContent, context: WidgetContext) { self.content = content }
    var body: some View { Text(content.label ?? "") }
}

private struct HostBannerContent: WidgetContent {
    static let widgetType = "banner"
    var label: String?
}

private struct HostBannerWidget: WidgetView {
    let content: HostBannerContent
    init(content: HostBannerContent, context: WidgetContext) { self.content = content }
    var body: some View { Text(content.label ?? "") }
}
