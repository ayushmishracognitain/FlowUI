import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// Table driven checks of how a page's `nav` maps onto system toolbar items, and of
/// the placement a page gets when the host sets none.
final class NavToolbarMappingTests: XCTestCase {

    private let search = ActionData(type: "open_search")
    private let alerts = ActionData(type: "open_alerts")
    private let red = ColorData(hex: "#FF0000")

    func testDefaultPlacementIsPage() {
        XCTAssertEqual(EnvironmentValues().flowNavigationPlacement, .page)
        XCTAssertFalse(FlowNavigationPlacement.page.usesSystemToolbar)
        XCTAssertTrue(FlowNavigationPlacement.systemToolbar.usesSystemToolbar)
        XCTAssertNotEqual(FlowNavigationPlacement.page, .systemToolbar)
    }

    private struct ButtonRow {
        let name: String
        let button: ButtonData
        let symbol: String?
        let title: String?
        let label: String?

        init(_ name: String, _ button: ButtonData, _ symbol: String?, _ title: String?, _ label: String?) {
            self.name = name
            self.button = button
            self.symbol = symbol
            self.title = title
            self.label = label
        }
    }

    private struct NavRow {
        let name: String
        let nav: NavModel
        let expected: [NavToolbarItem]

        init(_ name: String, _ nav: NavModel, _ expected: [NavToolbarItem]) {
            self.name = name
            self.nav = nav
            self.expected = expected
        }
    }

    func testButtonMapping() {
        let table: [ButtonRow] = [
            ButtonRow("icon and title",
             ButtonData(title: TextData(text: "Search"), icon: IconData(symbol: "magnifyingglass")),
             "magnifyingglass", "Search", "Search"),
            ButtonRow("blank title with icon",
             ButtonData(title: TextData(text: " "), icon: IconData(symbol: "bell.badge.fill")),
             "bell.badge.fill", nil, "Bell badge"),
            ButtonRow("title only",
             ButtonData(title: TextData(text: "Done")),
             nil, "Done", "Done"),
            ButtonRow("empty title with icon",
             ButtonData(title: TextData(text: ""), icon: IconData(symbol: "square_and_arrow.up")),
             "square_and_arrow.up", nil, "Square and arrow up"),
            ButtonRow("neither title nor icon",
             ButtonData(title: TextData(text: "")),
             nil, nil, nil)
        ]
        for row in table {
            let item = NavToolbarItem.item(for: row.button, role: .trailing, defaultAction: nil)
            XCTAssertEqual(item?.symbol, row.symbol, row.name)
            XCTAssertEqual(item?.title, row.title, row.name)
            XCTAssertEqual(item?.accessibilityLabel, row.label, row.name)
            XCTAssertEqual(item == nil, row.label == nil, row.name)
        }
    }

    func testEmptyTitleJSONIsAbsent() throws {
        let json = #"{ "title": { "text": "" }, "icon": "bell", "action": { "type": "open_alerts" } }"#
        let button = try JSONDecoder().decode(ButtonData.self, from: Data(json.utf8))
        let item = try XCTUnwrap(NavToolbarItem.item(for: button, role: .trailing, defaultAction: nil))
        XCTAssertNil(item.title)
        XCTAssertEqual(item.symbol, "bell")
        XCTAssertEqual(item.accessibilityLabel, "Bell")
        XCTAssertEqual(item.action?.type, "open_alerts")
    }

    func testNavMapping() {
        let searchButton = ButtonData(
            title: TextData(text: "Search"),
            icon: IconData(symbol: "magnifyingglass"),
            action: search
        )
        let alertsButton = ButtonData(
            title: TextData(text: ""),
            icon: IconData(symbol: "bell", color: red),
            isDisabled: true,
            action: alerts
        )
        let searchItem = NavToolbarItem(
            role: .trailing, symbol: "magnifyingglass", title: "Search",
            accessibilityLabel: "Search", action: search, isDisabled: false, tint: nil
        )
        let alertsItem = NavToolbarItem(
            role: .trailing, symbol: "bell", title: nil,
            accessibilityLabel: "Bell", action: alerts, isDisabled: true, tint: red
        )
        let table: [NavRow] = [
            NavRow("left button absent, two right buttons in order",
             NavModel(title: TextData(text: "Home"), rightButtons: [searchButton, alertsButton]),
             [searchItem, alertsItem]),
            NavRow("left button with no action dismisses",
             NavModel(leftButton: ButtonData(title: TextData(text: "Close"))),
             [NavToolbarItem(
                role: .leading, symbol: nil, title: "Close",
                accessibilityLabel: "Close", action: ActionData(type: "dismiss"), isDisabled: false, tint: nil
             )]),
            NavRow("left button leads, right buttons follow",
             NavModel(
                leftButton: ButtonData(
                    title: TextData(text: "Back", color: red),
                    icon: IconData(symbol: "chevron.left"),
                    action: search
                ),
                rightButtons: [alertsButton]
             ),
             [NavToolbarItem(
                role: .leading, symbol: "chevron.left", title: "Back",
                accessibilityLabel: "Back", action: search, isDisabled: false, tint: red
             ), alertsItem]),
            NavRow("no buttons", NavModel(title: TextData(text: "Home")), [])
        ]
        for row in table {
            XCTAssertEqual(NavToolbarItem.items(for: row.nav), row.expected, row.name)
        }
    }

    func testRightButtonWithoutActionDoesNothing() {
        let item = NavToolbarItem.item(
            for: ButtonData(title: TextData(text: "Edit")),
            role: .trailing,
            defaultAction: nil
        )
        XCTAssertNil(item?.action)
    }

    func testTitleAndSubtitleText() {
        XCTAssertEqual(NavToolbarItem.text(TextData(text: "Home")), "Home")
        XCTAssertNil(NavToolbarItem.text(TextData(text: "")))
        XCTAssertNil(NavToolbarItem.text(nil))
    }

    func testHumanisedSymbols() {
        let table: [(symbol: String, expected: String)] = [
            ("bell", "Bell"),
            ("bell.badge.fill", "Bell badge"),
            ("person.crop.circle", "Person crop circle"),
            ("magnifyingglass", "Magnifyingglass"),
            ("fill", "fill")
        ]
        for row in table {
            XCTAssertEqual(NavToolbarItem.humanised(symbol: row.symbol), row.expected, row.symbol)
        }
    }
}
