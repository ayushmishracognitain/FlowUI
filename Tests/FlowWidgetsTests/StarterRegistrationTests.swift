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

    func testHostWidgetRegisteredAfterTheLibraryWins() throws {
        let registry = WidgetRegistry(unknownPolicy: .skip)
        FlowWidgets.register(on: registry)
        registry.register(HostThreadWidget.self)

        XCTAssertTrue(try decodeContent("thread", on: registry) is HostThreadContent)
    }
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
