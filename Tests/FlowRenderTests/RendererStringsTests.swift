import XCTest
@testable import FlowRender

/// The texts the renderer shows on its own come from the module's strings table,
/// and read in English as they always have.
@MainActor
final class RendererStringsTests: XCTestCase {

    func testSwitchPageStringsReadInEnglish() {
        XCTAssertEqual(SwitchPageActionHandler.failureMessage, "Could not load this view. Try again.")
        XCTAssertEqual(SwitchIndicator.label, "Loading")
    }

    func testSwitchPageStringsAreInTheModuleStringsTable() {
        let english = Bundle.module.path(
            forResource: "Localizable",
            ofType: "strings",
            inDirectory: nil,
            forLocalization: "en"
        )
        XCTAssertNotNil(english, "the module ships an English strings table")
        for key in ["Could not load this view. Try again.", "Loading"] {
            XCTAssertEqual(Bundle.module.localizedString(forKey: key, value: "missing", table: nil), key)
        }
    }
}
