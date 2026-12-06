import XCTest
import CoreGraphics
import FlowCore
@testable import FlowRender

/// Table driven checks of every layout decision, using the container sizes the
/// renderer meets in practice: phones, a narrow cover display, wider containers
/// upright and on their side, and the thresholds themselves.
final class FlowLayoutResolverTests: XCTestCase {

    // MARK: - Width and height classes

    func testWidthClassesAtRealWidths() {
        let table: [(width: Double, expected: FlowWidthClass)] = [
            (382, .compact),
            (393, .compact),
            (402, .compact),
            (430, .compact),
            (440, .compact),
            (669, .medium),
            (867, .expanded)
        ]
        for row in table {
            XCTAssertEqual(FlowWidthClass(width: row.width), row.expected, "width \(row.width)")
        }
    }

    func testWidthClassThresholds() {
        let table: [(width: Double, expected: FlowWidthClass)] = [
            (599.9, .compact),
            (600, .medium),
            (839.9, .medium),
            (840, .expanded)
        ]
        for row in table {
            XCTAssertEqual(FlowWidthClass(width: row.width), row.expected, "width \(row.width)")
        }
    }

    func testWidthClassesAreOrdered() {
        XCTAssertLessThan(FlowWidthClass.compact, .medium)
        XCTAssertLessThan(FlowWidthClass.medium, .expanded)
        XCTAssertEqual(FlowWidthClass(width: .nan), .compact)
    }

    func testHeightThreshold() {
        XCTAssertTrue(FlowLayoutResolver.heightIsCompact(479.9))
        XCTAssertFalse(FlowLayoutResolver.heightIsCompact(480))
    }

    func testLayoutContextDefaultsToCompactAndNoPane() {
        XCTAssertEqual(FlowLayoutContext.unspecified.containerSize, .zero)
        XCTAssertEqual(FlowLayoutContext.unspecified.widthClass, .compact)
        XCTAssertNil(FlowLayoutContext.unspecified.pane)
    }

    // MARK: - Grid columns

    /// Without `min_item_width` the count is the 1.0.0 rule at every width.
    func testGridWithoutMinimumKeepsTheOldRuleAtEveryWidth() {
        let widths: [CGFloat] = [0, 280, 350, 382, 430, 637, 669, 835, 867, 1400]
        for columns in [nil, 0, 1, 2, 3, 5] as [Int?] {
            for width in widths {
                let count = FlowLayoutResolver.gridColumnCount(
                    columns: columns,
                    minItemWidth: nil,
                    availableWidth: width,
                    spacing: 12,
                    textScale: 1
                )
                XCTAssertEqual(count, max(columns ?? 2, 1), "columns \(String(describing: columns)), width \(width)")
            }
        }
    }

    func testGridWithMinimumFollowsTheWidth() {
        let table: [(available: CGFloat, expected: Int)] = [
            (350, 2),
            (637, 3),
            (835, 4)
        ]
        for row in table {
            let count = FlowLayoutResolver.gridColumnCount(
                columns: 2,
                minItemWidth: 160,
                availableWidth: row.available,
                spacing: 12,
                textScale: 1
            )
            XCTAssertEqual(count, row.expected, "available \(row.available)")
        }
    }

    func testGridNeverDropsBelowColumns() {
        let count = FlowLayoutResolver.gridColumnCount(
            columns: 3,
            minItemWidth: 320,
            availableWidth: 350,
            spacing: 12,
            textScale: 1
        )
        XCTAssertEqual(count, 3)
    }

    func testGridScalesTheMinimumWithTheTextSize() {
        let count = FlowLayoutResolver.gridColumnCount(
            columns: 1,
            minItemWidth: 160,
            availableWidth: 835,
            spacing: 12,
            textScale: 2
        )
        XCTAssertEqual(count, 2)
    }

    func testListBecomesTwoColumnsFromMediumWidths() {
        func count(_ width: CGFloat) -> Int {
            FlowLayoutResolver.gridColumnCount(
                columns: 1,
                minItemWidth: 320,
                availableWidth: width,
                spacing: 12,
                textScale: 1
            )
        }
        XCTAssertEqual(count(402), 1)
        XCTAssertEqual(count(669), 2)
    }

    // MARK: - Content column

    func testContentColumnWidth() {
        XCTAssertNil(FlowLayoutResolver.contentColumnWidth(containerWidth: 867, maxContentWidth: nil))
        XCTAssertNil(FlowLayoutResolver.contentColumnWidth(containerWidth: 430, maxContentWidth: 640))
        XCTAssertNil(FlowLayoutResolver.contentColumnWidth(containerWidth: 640, maxContentWidth: 640))
        XCTAssertEqual(FlowLayoutResolver.contentColumnWidth(containerWidth: 867, maxContentWidth: 640), 640)
    }

    // MARK: - Split decision

    private func decide(
        _ split: FlowPageSplit? = FlowPageSplit(from: .expanded, primaryFraction: 0.5),
        width: CGFloat,
        height: CGFloat = 800,
        hasPrimary: Bool = true,
        hasSecondary: Bool = true,
        paginates: Bool = false,
        accessibility: Bool = false
    ) -> SplitDecision {
        FlowLayoutResolver.splitDecision(
            split: split,
            hasPrimary: hasPrimary,
            hasSecondary: hasSecondary,
            paginates: paginates,
            containerSize: CGSize(width: width, height: height),
            isAccessibilityTextSize: accessibility,
            gap: 16
        )
    }

    func testSplitDecisionTable() {
        let table: [(name: String, outcome: (decision: SplitDecision, expected: SplitDecision))] = [
            ("expanded and tall", (decide(width: 867), .split)),
            ("not declared", (decide(nil, width: 867), .single(.notDeclared))),
            ("landscape phone", (decide(width: 956, height: 440), .single(.heightCompact))),
            ("medium below expanded", (decide(width: 669), .single(.belowWidthClass))),
            ("phone", (decide(width: 430), .single(.belowWidthClass))),
            ("paginates", (decide(width: 867, paginates: true), .single(.paginates))),
            ("no secondary", (decide(width: 867, hasSecondary: false), .single(.paneEmpty))),
            ("no primary", (decide(width: 867, hasPrimary: false), .single(.paneEmpty))),
            ("accessibility text", (decide(width: 867, accessibility: true), .single(.accessibilityTextSize))),
            ("medium declared", (decide(FlowPageSplit(from: .medium), width: 669), .split)),
            (
                "pane too narrow",
                (decide(FlowPageSplit(from: .expanded, primaryFraction: 0.25), width: 867), .single(.paneTooNarrow))
            )
        ]
        for row in table {
            XCTAssertEqual(row.outcome.decision, row.outcome.expected, row.name)
        }
    }

    // MARK: - Pane widths

    func testPaneWidthsFromTheFraction() {
        let panes = FlowLayoutResolver.paneWidths(
            containerWidth: 867,
            primaryFraction: 0.4,
            gap: 16,
            divisionMinX: nil,
            divisionMaxX: nil
        )
        XCTAssertEqual(panes.primary, 340.4, accuracy: 0.001)
        XCTAssertEqual(panes.secondary, 510.6, accuracy: 0.001)
        XCTAssertEqual(panes.gap, 16)
        XCTAssertEqual(panes.primary + panes.gap + panes.secondary, 867, accuracy: 0.001)
    }

    func testPaneWidthsFollowADivision() {
        let panes = FlowLayoutResolver.paneWidths(
            containerWidth: 867,
            primaryFraction: 0.4,
            gap: 16,
            divisionMinX: 474,
            divisionMaxX: 476
        )
        XCTAssertEqual(panes.primary, 474)
        XCTAssertEqual(panes.secondary, 391)
        XCTAssertEqual(panes.gap, 2)
    }

    func testDivisionOutsideTheContainerIsIgnored() {
        let table: [(minX: CGFloat, maxX: CGFloat)] = [(0, 2), (865, 867), (-4, 10), (900, 910), (480, 470)]
        for row in table {
            let panes = FlowLayoutResolver.paneWidths(
                containerWidth: 867,
                primaryFraction: 0.5,
                gap: 16,
                divisionMinX: row.minX,
                divisionMaxX: row.maxX
            )
            XCTAssertEqual(panes.primary, 425.5, accuracy: 0.001, "division \(row.minX) to \(row.maxX)")
            XCTAssertEqual(panes.gap, 16)
        }
    }

    // MARK: - Widget cap

    func testCappedWidth() {
        XCTAssertEqual(FlowLayoutResolver.cappedWidth(resolved: 800, maxWidth: 480), 480)
        XCTAssertEqual(FlowLayoutResolver.cappedWidth(resolved: 300, maxWidth: 480), 300)
        XCTAssertEqual(FlowLayoutResolver.cappedWidth(resolved: 300, maxWidth: nil), 300)
        XCTAssertEqual(FlowLayoutResolver.cappedWidth(resolved: nil, maxWidth: 480), 480)
        XCTAssertNil(FlowLayoutResolver.cappedWidth(resolved: nil, maxWidth: nil))
        XCTAssertEqual(FlowLayoutResolver.cappedWidth(resolved: 300, maxWidth: 0), 300)
    }

    // MARK: - Sweep

    /// Every width a container can plausibly have, through every resolver: nothing
    /// traps, no grid has fewer than one column, and no pane has a negative width.
    func testSweepNeverTrapsAndNeverReturnsLessThanOne() {
        for step in 0...1120 {
            let width = CGFloat(280 + step)
            for columns in [nil, 1, 2, 4] as [Int?] {
                for minimum in [nil, 1, 160, 320, 2000] as [CGFloat?] {
                    let count = FlowLayoutResolver.gridColumnCount(
                        columns: columns,
                        minItemWidth: minimum,
                        availableWidth: width,
                        spacing: 12,
                        textScale: 1.5
                    )
                    XCTAssertGreaterThanOrEqual(count, 1)
                    XCTAssertGreaterThanOrEqual(count, columns ?? 1)
                }
            }
            for height: CGFloat in [400, 900] {
                _ = decide(width: width, height: height)
                _ = decide(FlowPageSplit(from: .medium, primaryFraction: 0.75), width: width, height: height)
            }
            let panes = FlowLayoutResolver.paneWidths(
                containerWidth: width,
                primaryFraction: 0.4,
                gap: 16,
                divisionMinX: width / 2 - 1,
                divisionMaxX: width / 2 + 1
            )
            XCTAssertGreaterThanOrEqual(panes.primary, 0)
            XCTAssertGreaterThanOrEqual(panes.secondary, 0)
            XCTAssertEqual(FlowLayoutResolver.contentColumnWidth(containerWidth: width, maxContentWidth: 640) ?? width,
                           min(width, 640))
        }
    }

    func testDegenerateInputsDoNotTrap() {
        let values: [CGFloat] = [0, -1, .nan, .infinity, -.infinity, .greatestFiniteMagnitude]
        for value in values {
            XCTAssertGreaterThanOrEqual(
                FlowLayoutResolver.gridColumnCount(
                    columns: 2,
                    minItemWidth: value,
                    availableWidth: value,
                    spacing: value,
                    textScale: value
                ),
                1
            )
            _ = FlowLayoutResolver.paneWidths(
                containerWidth: value,
                primaryFraction: value,
                gap: value,
                divisionMinX: value,
                divisionMaxX: value
            )
            _ = decide(width: value, height: value)
            _ = FlowLayoutResolver.cappedWidth(resolved: value, maxWidth: value)
        }
    }
}
