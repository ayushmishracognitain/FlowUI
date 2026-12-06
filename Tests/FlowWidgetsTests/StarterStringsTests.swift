import XCTest
@testable import FlowWidgets

/// The default texts of the starter widgets come from the module's strings table,
/// and read in English exactly as the payload documentation states them.
@MainActor
final class StarterStringsTests: XCTestCase {

    func testThreadDefaultsReadInEnglish() {
        XCTAssertEqual(ThreadWidget.defaultMoreTitle, "Show {count} more")
        XCTAssertEqual(ThreadWidget.defaultLevelHint, "Reply, level {level}")
    }

    func testThreadDefaultsAreInTheModuleStringsTable() {
        let english = Bundle.module.path(
            forResource: "Localizable",
            ofType: "strings",
            inDirectory: nil,
            forLocalization: "en"
        )
        XCTAssertNotNil(english, "the module ships an English strings table")
        for key in ["Show {count} more", "Reply, level {level}"] {
            XCTAssertEqual(Bundle.module.localizedString(forKey: key, value: "missing", table: nil), key)
        }
    }
}
