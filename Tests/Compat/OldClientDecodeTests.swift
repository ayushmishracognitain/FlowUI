import XCTest
import FlowCore
import FlowRender
import FlowWidgets

// Built only inside a copy of the 1.0.0 release (see run.sh), never with the current
// package. It decodes every JSON fixture of the current tree with the 1.0.0 decoder
// and the 1.0.0 starter widgets, and fails when a fixture throws, loses a section or
// a widget, or reports a diagnostic that is not declared below.

/// The fixture folders, relative to the repository root.
private let fixtureDirectories = [
    "Examples/FlowDemo/FlowDemo/Fixtures",
    "Tests/FlowCoreTests/Fixtures",
    "Tests/Compat/Fixtures"
]

/// What a 1.0.0 client reports for one fixture. A fixture not listed in
/// `expectations` must decode with no diagnostics at all.
private struct Report: Equatable, CustomStringConvertible {
    var unknownTypes: Set<String> = []
    var malformedTypes: Set<String> = []
    var droppedElements = 0
    var duplicateIDs = 0
    var lostSections = 0
    var lostWidgets = 0

    var description: String {
        "unknown \(unknownTypes.sorted()), malformed \(malformedTypes.sorted()), "
            + "dropped \(droppedElements), duplicate ids \(duplicateIDs), "
            + "lost sections \(lostSections), lost widgets \(lostWidgets)"
    }
}

/// Every fixture that a 1.0.0 client does not decode cleanly, and why that is expected.
private let expectations: [String: Report] = [
    // Widget types the demo app registers itself; the framework never shipped them.
    "Examples/FlowDemo/FlowDemo/Fixtures/home.json": Report(unknownTypes: ["itinerary_card"]),
    "Examples/FlowDemo/FlowDemo/Fixtures/trip_dates.json": Report(unknownTypes: ["date_picker_row"]),
    // Broken on purpose: an unknown type, a card without its title, a widget without a type.
    "Examples/FlowDemo/FlowDemo/Fixtures/problems.json": Report(
        unknownTypes: ["hologram_projector"], malformedTypes: ["image_text_card"],
        droppedElements: 1, lostWidgets: 1
    ),
    // `test_text` is registered only by the FlowCore tests.
    "Tests/FlowCoreTests/Fixtures/page_basic.json": Report(unknownTypes: ["test_text"]),
    // Repeats two widget ids on purpose to test the rename that keeps ids unique.
    "Tests/FlowCoreTests/Fixtures/page_identity.json": Report(unknownTypes: ["test_text"], duplicateIDs: 2),
    "Tests/FlowCoreTests/Fixtures/sheet_basic.json": Report(unknownTypes: ["test_text"]),
    // Broken on purpose, like problems.json, with test types.
    "Tests/FlowCoreTests/Fixtures/page_problem_widgets.json": Report(
        unknownTypes: ["test_text", "mystery_widget"], droppedElements: 1, lostWidgets: 1
    ),
    // `thread` arrived in 1.1; a 1.0.0 client keeps its slot and renders nothing.
    "Tests/Compat/Fixtures/reading_list.json": Report(unknownTypes: ["thread"]),
    "Tests/Compat/Fixtures/trip_planner.json": Report(unknownTypes: ["thread"])
]

final class OldClientDecodeTests: XCTestCase {
    func testEveryFixtureDecodesOnTheOldClient() throws {
        let root = try repositoryRoot()
        var checked: Set<String> = []
        for directory in fixtureDirectories {
            let folder = root.appendingPathComponent(directory)
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { $0.hasSuffix(".json") }
                .sorted()
            XCTAssertFalse(names.isEmpty, "No fixtures in \(directory)")
            for name in names {
                let path = directory + "/" + name
                checked.insert(path)
                let data = try Data(contentsOf: folder.appendingPathComponent(name))
                let report = try decodeFixture(data, path: path)
                XCTAssertEqual(report, expectations[path] ?? Report(), path)
                print("checked \(path): \(report)")
            }
        }
        let stale = Set(expectations.keys).subtracting(checked)
        XCTAssertTrue(stale.isEmpty, "Expectations for missing fixtures: \(stale.sorted())")
        print("checked \(checked.count) fixtures")
    }
}

/// The repository whose fixtures are checked, passed in by run.sh.
private func repositoryRoot() throws -> URL {
    let path = try XCTUnwrap(
        ProcessInfo.processInfo.environment["FLOWUI_REPOSITORY_ROOT"],
        "Set FLOWUI_REPOSITORY_ROOT to the repository being checked"
    )
    return URL(fileURLWithPath: path)
}

private func makeDecoder(_ diagnostics: DecodeDiagnostics) -> JSONDecoder {
    let registry = WidgetRegistry()
    FlowWidgets.register(on: registry)
    return FlowDecoder.make(widgetDecoding: registry, diagnostics: diagnostics)
}

/// Decodes a page or sheet fixture and every sheet inlined in its actions, which a
/// client decodes only when the action runs.
private func decodeFixture(_ data: Data, path: String) throws -> Report {
    let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any], path)
    let diagnostics = DecodeDiagnostics()
    let decoder = makeDecoder(diagnostics)
    var report = Report()
    if let page = json["page"] as? [String: Any] {
        let model = try decoder.decode(PageResponse.self, from: data).page
        compare(page, Surface(header: model.header, sections: model.sections, footer: model.footer), into: &report)
    } else {
        let sheet = try XCTUnwrap(json["sheet"] as? [String: Any], "\(path) holds neither a page nor a sheet")
        try decodeSheet(sheet, decoder: decoder, into: &report)
    }
    for sheet in inlineSheets(in: json) {
        try decodeSheet(sheet, decoder: decoder, into: &report)
    }
    for entry in diagnostics.entries {
        switch entry.kind {
        case .unknownType: report.unknownTypes.insert(entry.widgetType ?? "?")
        case .malformedPayload: report.malformedTypes.insert(entry.widgetType ?? "?")
        case .droppedElement: report.droppedElements += 1
        case .duplicateID: report.duplicateIDs += 1
        }
    }
    return report
}

private func decodeSheet(_ sheet: [String: Any], decoder: JSONDecoder, into report: inout Report) throws {
    let data = try JSONSerialization.data(withJSONObject: sheet)
    let model = try decoder.decode(SheetModel.self, from: data)
    compare(sheet, Surface(header: model.header, sections: model.sections, footer: model.footer), into: &report)
}

/// The parts a page and a sheet share.
private struct Surface {
    var header: PageBar?
    var sections: [SectionModel]
    var footer: PageBar?
}

/// Counts the sections and widget slots in the JSON that the decoded model lost.
private func compare(_ json: [String: Any], _ decoded: Surface, into report: inout Report) {
    func barCount(_ value: Any?) -> Int {
        ((value as? [String: Any])?["widgets"] as? [Any])?.count ?? 0
    }
    let sections = json["sections"] as? [[String: Any]] ?? []
    var widgets = barCount(json["header"]) + barCount(json["footer"])
    for section in sections {
        widgets += (section["header"] == nil ? 0 : 1) + ((section["widgets"] as? [Any])?.count ?? 0)
    }
    var decodedWidgets = (decoded.header?.widgets.count ?? 0) + (decoded.footer?.widgets.count ?? 0)
    for section in decoded.sections {
        decodedWidgets += (section.header == nil ? 0 : 1) + section.widgets.count
    }
    report.lostSections += sections.count - decoded.sections.count
    report.lostWidgets += widgets - decodedWidgets
}

/// Every sheet inlined in an `open_bottom_sheet` action anywhere in the JSON.
private func inlineSheets(in value: Any) -> [[String: Any]] {
    if let object = value as? [String: Any] {
        var found: [[String: Any]] = []
        if object["type"] as? String == "open_bottom_sheet", let sheet = object["sheet"] as? [String: Any] {
            found.append(sheet)
        }
        return found + object.keys.sorted().flatMap { inlineSheets(in: object[$0] as Any) }
    }
    if let array = value as? [Any] {
        return array.flatMap { inlineSheets(in: $0) }
    }
    return []
}
