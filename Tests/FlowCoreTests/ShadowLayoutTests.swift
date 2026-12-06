import XCTest
@testable import FlowCore

/// The optional `shadow` key of a widget layout: decoded when present, ignored with
/// a notice when it has the wrong type, and absent from a layout that never sent it.
final class ShadowLayoutTests: XCTestCase {

    private func decodeLayout(_ json: String, diagnostics: DecodeDiagnostics) throws -> WidgetLayout {
        try FlowDecoder.make(diagnostics: diagnostics).decode(WidgetLayout.self, from: Data(json.utf8))
    }

    func testShadowDecodes() throws {
        let diagnostics = DecodeDiagnostics()
        let layout = try decodeLayout("""
        { "corner_radius": 18,
          "shadow": { "color": { "hex": "#0F000000", "dark_hex": "#80000000" }, "radius": 1, "x": 0, "y": 1 } }
        """, diagnostics: diagnostics)
        XCTAssertEqual(layout.shadow, FlowShadowData(
            color: ColorData(hex: "#0F000000", darkHex: "#80000000"), radius: 1, x: 0, y: 1
        ))
        XCTAssertTrue(diagnostics.notices.isEmpty)
    }

    func testLayoutWithoutShadowHasNone() throws {
        let diagnostics = DecodeDiagnostics()
        let layout = try decodeLayout(#"{ "padding": { "top": 8 }, "corner_radius": 12 }"#, diagnostics: diagnostics)
        XCTAssertNil(layout.shadow)
        XCTAssertTrue(diagnostics.notices.isEmpty)
        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(layout), encoding: .utf8))
        XCTAssertFalse(encoded.contains("shadow"), "A layout without a shadow encodes without one")
    }

    func testWrongTypedShadowIsIgnoredWithANoticeAndKeepsTheLayout() throws {
        let diagnostics = DecodeDiagnostics()
        let layout = try decodeLayout(#"{ "corner_radius": 18, "shadow": "soft" }"#, diagnostics: diagnostics)
        XCTAssertNil(layout.shadow)
        XCTAssertEqual(layout.cornerRadius, CornerRadiusData(uniform: 18))
        XCTAssertEqual(diagnostics.notices.map(\.code), [.keyIgnored])
        XCTAssertTrue(diagnostics.notices[0].codingPath.hasSuffix("shadow"), diagnostics.notices[0].codingPath)
    }

    func testBadShadowValuesFallBackOneByOne() throws {
        let diagnostics = DecodeDiagnostics()
        let layout = try decodeLayout(#"{ "shadow": { "color": 3, "radius": -2, "x": "left", "y": 1 } }"#,
                                      diagnostics: diagnostics)
        XCTAssertEqual(layout.shadow, FlowShadowData(y: 1))
        XCTAssertTrue(diagnostics.notices.isEmpty)
    }
}
