import XCTest
import FlowCore
@testable import FlowWidgets

/// The default texts of the starter widgets come from the module's strings table,
/// and read in English exactly as the payload documentation states them.
@MainActor
final class StarterStringsTests: XCTestCase {

    func testThreadDefaultsReadInEnglish() {
        XCTAssertEqual(ThreadWidget.defaultMoreTitle(count: 1), "Show 1 more")
        XCTAssertEqual(ThreadWidget.defaultMoreTitle(count: 3), "Show 3 more")
        XCTAssertEqual(ThreadWidget.defaultLevelHint, "Reply, level {level}")
        XCTAssertEqual(ThreadWidget.collapsedValue, "Collapsed")
        XCTAssertEqual(ThreadWidget.expandedValue, "Expanded")
        XCTAssertEqual(ThreadWidget.toggleHint, "Shows or hides the replies")
        XCTAssertEqual(ThreadWidget.repliesLabel, "Replies")
    }

    func testPayloadMoreTitleWinsOverThePluralDefault() {
        XCTAssertEqual(ThreadWidget.moreTitleText(TextData(text: "{count} hidden"), count: 2), "2 hidden")
        XCTAssertEqual(ThreadWidget.moreTitleText(nil, count: 2), "Show 2 more")
    }

    func testMoreTitleHasAPluralRule() throws {
        let path = try XCTUnwrap(Bundle.module.path(
            forResource: "Localizable",
            ofType: "stringsdict",
            inDirectory: nil,
            forLocalization: "en"
        ))
        let table = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: Any])
        let entry = try XCTUnwrap(table["Show %lld more"] as? [String: Any])
        let rule = try XCTUnwrap(entry["hidden"] as? [String: String])
        XCTAssertEqual(rule["NSStringFormatSpecTypeKey"], "NSStringPluralRuleType")
        XCTAssertEqual(rule["one"], "Show %lld more")
        XCTAssertEqual(rule["other"], "Show %lld more")
    }

    func testThreadDefaultsAreInTheModuleStringsTable() {
        let english = Bundle.module.path(
            forResource: "Localizable",
            ofType: "strings",
            inDirectory: nil,
            forLocalization: "en"
        )
        XCTAssertNotNil(english, "the module ships an English strings table")
        for key in ["Reply, level {level}", "Collapsed", "Expanded", "Shows or hides the replies", "Replies"] {
            XCTAssertEqual(Bundle.module.localizedString(forKey: key, value: "missing", table: nil), key)
        }
    }
}
