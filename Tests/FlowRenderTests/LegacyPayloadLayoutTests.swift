import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// Every fixture written for 1.0 gets exactly the 1.0 layout decisions at every
/// container size, with or without a fold, at any text size: one column, no
/// content cap, no panes, grids at `columns` (2 when absent), and no widget cap.
///
/// The fixtures are read from where the repository keeps them (the core test
/// fixtures and the demo app's pages), so a fixture added there is covered here.
final class LegacyPayloadLayoutTests: XCTestCase {

    /// The keys a payload uses to opt in to adaptive layout. A 1.0 fixture contains none of them.
    private static let adaptiveKeys: Set<String> = [
        "min_item_width", "max_width", "max_content_width", "split", "pane", "primary_fraction"
    ]

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let fixtureDirectories = [
        "Tests/FlowCoreTests/Fixtures",
        "Examples/FlowDemo/FlowDemo/Fixtures"
    ]

    private func fixtureURLs() throws -> [URL] {
        var urls: [URL] = []
        for directory in Self.fixtureDirectories {
            let folder = Self.repositoryRoot.appendingPathComponent(directory)
            let contents = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            urls += contents
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        return urls
    }

    func testFixturesAreFound() throws {
        let names = try fixtureURLs().map(\.lastPathComponent)
        XCTAssertTrue(names.contains("page_basic.json"))
        XCTAssertTrue(names.contains("home.json"))
        XCTAssertGreaterThanOrEqual(names.count, 11)
    }

    func testOneZeroFixturesUseNoAdaptiveKey() throws {
        for url in try fixtureURLs() {
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
            let found = Self.keys(in: json).intersection(Self.adaptiveKeys)
            XCTAssertTrue(found.isEmpty, "\(url.lastPathComponent) uses \(found.sorted())")
        }
    }

    func testOneZeroPagesGetTheOneZeroDecisionsEverywhere() throws {
        let folds: [FoldRegion?] = [nil, FoldRegion(minX: 474, maxX: 476)]
        let textSizes: [DynamicTypeSize] = [.large, .accessibility3]
        var pagesChecked = 0
        for url in try fixtureURLs() {
            let data = try Data(contentsOf: url)
            guard let page = try? FlowDecoder.make().decode(PageResponse.self, from: data).page else { continue }
            pagesChecked += 1
            let name = url.lastPathComponent
            XCTAssertNil(page.layout, name)
            XCTAssertEqual(SplitInput(page: page, isAccessibilityTextSize: true), .none, name)

            for size in AdaptiveRenderingTests.containers {
                for fold in folds {
                    for textSize in textSizes {
                        let plan = PageLayoutPlan.make(
                            page: page,
                            containerSize: size,
                            fold: fold,
                            hostMaxContentWidth: nil,
                            dynamicTypeSize: textSize
                        )
                        let label = "\(name) at \(size), fold \(String(describing: fold)), \(textSize)"
                        XCTAssertEqual(plan, Self.oneZeroPlan(for: page, size: size), label)
                    }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(pagesChecked, 9)
    }

    func testOneZeroSheetSectionsKeepTheirColumns() throws {
        let url = Self.repositoryRoot.appendingPathComponent("Tests/FlowCoreTests/Fixtures/sheet_basic.json")
        let sheet = try FlowDecoder.make().decode(SheetResponse.self, from: Data(contentsOf: url)).sheet
        for section in sheet.sections {
            XCTAssertNil(section.layout.minItemWidth)
            XCTAssertEqual(section.pane, .primary)
            XCTAssertTrue(section.widgets.allSatisfy { $0.layout.maxWidth == nil })
        }
    }

    /// The decisions a 1.0 client takes: the same at every size, except the width
    /// class, which is a measurement and not a decision.
    private static func oneZeroPlan(for page: PageModel, size: CGSize) -> PageLayoutPlan {
        PageLayoutPlan(
            traits: LayoutTraits(
                isMeasured: true,
                widthClass: FlowWidthClass(width: Double(size.width)),
                heightIsCompact: FlowLayoutResolver.heightIsCompact(size.height),
                split: .single(.notDeclared)
            ),
            contentColumnWidth: nil,
            panes: nil,
            gridColumns: page.sections.filter { $0.layout.arrangement == .grid }.map {
                PageLayoutPlan.GridColumns(sectionID: $0.id, columns: max($0.layout.columns ?? 2, 1))
            },
            cappedWidgetCount: 0
        )
    }

    private static func keys(in json: Any) -> Set<String> {
        if let object = json as? [String: Any] {
            return object.reduce(into: Set(object.keys)) { result, entry in
                result.formUnion(keys(in: entry.value))
            }
        }
        if let array = json as? [Any] {
            return array.reduce(into: Set<String>()) { result, element in
                result.formUnion(keys(in: element))
            }
        }
        return []
    }
}
