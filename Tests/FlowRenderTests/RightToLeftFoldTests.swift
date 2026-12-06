import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// The fold is reported with x growing to the right and used from the leading
/// edge, so a right to left layout mirrors it.
final class RightToLeftFoldTests: XCTestCase {
    /// A fold 300 to 320 points from the left of an 800 point container: far
    /// from the middle, so a missed mirror shows.
    private let raw = FoldRegionFrame(minX: 300, maxX: 320, minY: 0, maxY: 600, isActive: true)
    private let size = CGSize(width: 800, height: 600)

    func testLeftToRightKeepsTheFoldWhereItIs() {
        let fold = FoldRegionReader.normalized(raw, containerSize: size, containerOriginInGlobal: .zero)
        XCTAssertEqual(fold, FoldRegion(minX: 300, maxX: 320))
    }

    func testRightToLeftMeasuresTheFoldFromTheLeadingEdge() {
        let fold = FoldRegionReader.normalized(
            raw,
            containerSize: size,
            containerOriginInGlobal: .zero,
            layoutDirection: .rightToLeft
        )
        XCTAssertEqual(fold, FoldRegion(minX: 480, maxX: 500))
    }

    func testRightToLeftPanesSitOnEitherSideOfTheFold() throws {
        let fold = FoldRegionReader.normalized(
            raw,
            containerSize: size,
            containerOriginInGlobal: .zero,
            layoutDirection: .rightToLeft
        )
        let widths = FlowLayoutResolver.paneWidths(
            containerWidth: 800,
            split: FlowPageSplit(from: .expanded, primaryFraction: 0.6),
            fold: fold
        )
        // The primary pane leads, so it is the 480 points right of the fold.
        XCTAssertEqual(widths, PaneWidths(primary: 480, secondary: 300, gap: 20))
    }

    func testNoFoldStaysNoFoldInEitherDirection() {
        let wide = FoldRegionFrame(minX: 100, maxX: 400, minY: 0, maxY: 600, isActive: true)
        XCTAssertNil(FoldRegionReader.normalized(
            wide,
            containerSize: size,
            containerOriginInGlobal: .zero,
            layoutDirection: .rightToLeft
        ))
    }
}
