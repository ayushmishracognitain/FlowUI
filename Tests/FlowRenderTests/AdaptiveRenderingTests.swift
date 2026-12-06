import XCTest
import SwiftUI
import Observation
import FlowCore
@testable import FlowRender

/// Table driven checks of the decisions the renderer takes from a measured
/// container: fold clean up, content column, pane contexts, pane assignment and
/// the discrete traits a page body depends on.
final class AdaptiveRenderingTests: XCTestCase {

    /// Containers the renderer meets: a narrow cover display, a phone in portrait,
    /// a wide container upright and on its side, and a phone on its side.
    static let containers: [CGSize] = [
        CGSize(width: 382, height: 644),
        CGSize(width: 393, height: 852),
        CGSize(width: 669, height: 951),
        CGSize(width: 867, height: 669),
        CGSize(width: 956, height: 440)
    ]

    // MARK: - Fold region

    func testFoldNormalisation() {
        let wide = CGSize(width: 867, height: 669)
        let offset = CGPoint(x: 40, y: 40)
        let fold = FoldRegion(minX: 474, maxX: 476)
        let table: [FoldCase] = [
            FoldCase("local division", frame(474, 476, 0, 669), wide, expected: fold),
            FoldCase("local division, container offset", frame(474, 476, 0, 669), wide, offset, expected: fold),
            FoldCase("global division offset by 40", frame(514, 516, 40, 709), wide, offset, expected: fold),
            FoldCase("too wide", frame(400, 500, 0, 669), wide),
            FoldCase("missing", nil, wide),
            FoldCase("inactive", frame(474, 476, 0, 669, active: false), wide),
            FoldCase("short of the height", frame(474, 476, 0, 300), wide),
            FoldCase("outside in both spaces", frame(920, 922, 0, 669), wide, offset),
            FoldCase("taller than the container above and below", frame(474, 476, -100, 800), wide, expected: fold),
            FoldCase("starts 60 above the container, under a bar", frame(474, 476, -60, 669), wide, expected: fold),
            FoldCase(
                "global display region, container below a bar",
                frame(474, 476, 0, 951),
                CGSize(width: 867, height: 807),
                CGPoint(x: 0, y: 60),
                expected: fold
            ),
            FoldCase("global container region, offset by 40", frame(514, 516, 40, 709), wide, offset, expected: fold),
            FoldCase("overlaps half the height", frame(474, 476, 334, 1100), wide),
            FoldCase("overlaps half the height in both spaces", frame(474, 476, 334, 1100), wide, offset),
            FoldCase("80 points wide", frame(440, 520, -60, 900), wide, expected: FoldRegion(minX: 440, maxX: 520)),
            FoldCase("outside the container horizontally", frame(-30, -28, 0, 669), wide),
            FoldCase("narrow cover", frame(474, 476, 0, 644), Self.containers[0]),
            FoldCase("phone", frame(474, 476, 0, 852), Self.containers[1]),
            FoldCase("across the width, upright", frame(0, 669, 474, 476), Self.containers[2]),
            FoldCase("phone on its side", nil, Self.containers[4]),
            FoldCase("not a number", frame(.nan, 476, 0, 669), wide),
            FoldCase("no container", frame(474, 476, 0, 669), .zero)
        ]
        for row in table {
            XCTAssertEqual(
                FoldRegionReader.normalized(row.raw, containerSize: row.size, containerOriginInGlobal: row.origin),
                row.expected,
                row.name
            )
        }
    }

    func testFoldDrivesThePaneWidths() {
        let split = FlowPageSplit(from: .expanded, primaryFraction: 0.6)
        let fold = FoldRegionReader.normalized(
            frame(514, 516, 40, 709),
            containerSize: CGSize(width: 867, height: 669),
            containerOriginInGlobal: CGPoint(x: 40, y: 40)
        )
        XCTAssertEqual(
            FlowLayoutResolver.paneWidths(containerWidth: 867, split: split, fold: fold),
            PaneWidths(primary: 474, secondary: 391, gap: 2)
        )
        let withoutFold = FlowLayoutResolver.paneWidths(containerWidth: 867, split: split, fold: nil)
        XCTAssertEqual(withoutFold.primary, 519.6, accuracy: 0.001)
        XCTAssertEqual(withoutFold.secondary, 346.4, accuracy: 0.001)
        XCTAssertEqual(withoutFold.gap, FlowLayoutResolver.paneGap)
    }

    // MARK: - Content column

    func testContentColumnContextAtRealSizes() {
        let expectedWidths: [CGFloat] = [382, 393, 640, 640, 640]
        let expectedClasses: [FlowWidthClass] = [.compact, .compact, .medium, .medium, .medium]
        for (index, size) in Self.containers.enumerated() {
            let page = FlowLayoutResolver.context(for: size)
            let column = FlowLayoutResolver.contentColumnContext(page, maxContentWidth: 640)
            XCTAssertEqual(column.containerSize, CGSize(width: expectedWidths[index], height: size.height), "\(size)")
            XCTAssertEqual(column.widthClass, expectedClasses[index], "\(size)")
            XCTAssertNil(column.pane)
            XCTAssertEqual(FlowLayoutResolver.contentColumnContext(page, maxContentWidth: nil), page, "\(size)")
        }
    }

    func testContentCapComesFromThePageThenTheHost() {
        XCTAssertNil(FlowLayoutResolver.maxContentWidth(page: nil, host: nil))
        XCTAssertNil(FlowLayoutResolver.maxContentWidth(page: FlowPageLayout(), host: nil))
        XCTAssertEqual(FlowLayoutResolver.maxContentWidth(page: nil, host: 720), 720)
        XCTAssertEqual(FlowLayoutResolver.maxContentWidth(page: FlowPageLayout(maxContentWidth: 640), host: 720), 640)
        XCTAssertNil(FlowLayoutResolver.maxContentWidth(page: nil, host: 0))
        XCTAssertNil(FlowLayoutResolver.maxContentWidth(page: nil, host: .infinity))
    }

    // MARK: - Panes

    func testPaneAssignmentKeepsDocumentOrder() {
        let sections = [
            SectionModel(id: "a"),
            SectionModel(id: "b", pane: .secondary),
            SectionModel(id: "c", pane: .primary),
            SectionModel(id: "d", pane: .secondary),
            SectionModel(id: "e")
        ]
        XCTAssertEqual(FlowLayoutResolver.sections(sections, in: .primary).map(\.id), ["a", "c", "e"])
        XCTAssertEqual(FlowLayoutResolver.sections(sections, in: .secondary).map(\.id), ["b", "d"])
        XCTAssertTrue(FlowLayoutResolver.sections([], in: .primary).isEmpty)
    }

    func testPaneContexts() {
        let split = FlowPageSplit(from: .expanded, primaryFraction: 0.6)
        let page = FlowLayoutResolver.context(for: CGSize(width: 867, height: 669))
        let primary = FlowLayoutResolver.paneContext(page, pane: .primary, split: split, fold: nil)
        let secondary = FlowLayoutResolver.paneContext(page, pane: .secondary, split: split, fold: nil)
        XCTAssertEqual(primary.containerSize.width, 519.6, accuracy: 0.001)
        XCTAssertEqual(primary.containerSize.height, 669)
        XCTAssertEqual(primary.widthClass, .compact)
        XCTAssertEqual(primary.pane, .primary)
        XCTAssertEqual(secondary.containerSize.width, 346.4, accuracy: 0.001)
        XCTAssertEqual(secondary.pane, .secondary)

        let fold = FoldRegion(minX: 474, maxX: 476)
        let primaryAtFold = FlowLayoutResolver.paneContext(page, pane: .primary, split: split, fold: fold)
        let secondaryAtFold = FlowLayoutResolver.paneContext(page, pane: .secondary, split: split, fold: fold)
        XCTAssertEqual(primaryAtFold.containerSize.width, 474)
        XCTAssertEqual(secondaryAtFold.containerSize.width, 391)
    }

    // MARK: - Discrete traits

    func testTraitsAtRealSizes() {
        let input = SplitInput(
            split: FlowPageSplit(from: .expanded, primaryFraction: 0.6),
            hasPrimary: true,
            hasSecondary: true,
            paginates: false,
            isAccessibilityTextSize: false
        )
        func measured(_ widthClass: FlowWidthClass, compactHeight: Bool, _ split: SplitDecision) -> LayoutTraits {
            LayoutTraits(isMeasured: true, widthClass: widthClass, heightIsCompact: compactHeight, split: split)
        }
        let expected: [LayoutTraits] = [
            measured(.compact, compactHeight: false, .single(.belowWidthClass)),
            measured(.compact, compactHeight: false, .single(.belowWidthClass)),
            measured(.medium, compactHeight: false, .single(.belowWidthClass)),
            measured(.expanded, compactHeight: false, .split),
            measured(.expanded, compactHeight: true, .single(.heightCompact))
        ]
        for (index, size) in Self.containers.enumerated() {
            XCTAssertEqual(FlowLayoutResolver.traits(size: size, splitInput: input), expected[index], "\(size)")

            var plain = expected[index]
            plain.split = .single(.notDeclared)
            XCTAssertEqual(FlowLayoutResolver.traits(size: size, splitInput: .none), plain, "\(size)")
        }
        XCTAssertFalse(FlowLayoutResolver.traits(size: .zero, splitInput: input).isMeasured)
        XCTAssertFalse(FlowLayoutResolver.traits(size: CGSize(width: 100, height: 0), splitInput: .none).isMeasured)
    }

    func testSplitInputFromAPage() {
        let split = FlowPageSplit(from: .expanded, primaryFraction: 0.6)
        let page = PageModel(
            id: "trip",
            sections: [SectionModel(id: "a"), SectionModel(id: "b", pane: .secondary)],
            layout: FlowPageLayout(split: split)
        )
        XCTAssertEqual(
            SplitInput(page: page, isAccessibilityTextSize: true),
            SplitInput(
                split: split,
                hasPrimary: true,
                hasSecondary: true,
                paginates: false,
                isAccessibilityTextSize: true
            )
        )
        let plain = PageModel(id: "plain", sections: [SectionModel(id: "a")])
        XCTAssertEqual(SplitInput(page: plain, isAccessibilityTextSize: true), .none)
        XCTAssertEqual(SplitInput(page: nil, isAccessibilityTextSize: false), .none)
    }

    func testGridTextScale() {
        XCTAssertEqual(FlowLayoutResolver.gridTextScale(.xSmall), 1)
        XCTAssertEqual(FlowLayoutResolver.gridTextScale(.large), 1)
        XCTAssertEqual(FlowLayoutResolver.gridTextScale(.xxxLarge), 1)
        XCTAssertEqual(FlowLayoutResolver.gridTextScale(.accessibility1), 28.0 / 17.0, accuracy: 0.0001)
        XCTAssertEqual(FlowLayoutResolver.gridTextScale(.accessibility5), 53.0 / 17.0, accuracy: 0.0001)
        let sizes: [DynamicTypeSize] = [
            .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5
        ]
        let scales = sizes.map(FlowLayoutResolver.gridTextScale)
        XCTAssertEqual(scales, scales.sorted())
    }

    func testGridAvailableWidth() {
        XCTAssertEqual(FlowLayoutResolver.gridAvailableWidth(containerWidth: 867, insets: nil), 867)
        XCTAssertEqual(
            FlowLayoutResolver.gridAvailableWidth(containerWidth: 382, insets: EdgeInsetsData(left: 16, right: 16)),
            350
        )
        XCTAssertEqual(
            FlowLayoutResolver.gridAvailableWidth(containerWidth: 20, insets: EdgeInsetsData(left: 16, right: 16)),
            0
        )
        XCTAssertEqual(FlowLayoutResolver.gridAvailableWidth(containerWidth: .nan, insets: nil), 0)
    }

    // MARK: - Observer

    @MainActor
    func testObserverIgnoresEmptySizesAndWritesOnlyOnChange() {
        let observer = FlowLayoutObserver(role: .sheet)
        let traitCount = WriteCounter()
        let metricCount = WriteCounter()
        var traitWrites: Int { traitCount.value }
        var metricWrites: Int { metricCount.value }
        // A tracker fires once, so each is renewed only after it has fired.
        func watchTraits() {
            withObservationTracking { _ = observer.traits } onChange: { traitCount.increment() }
        }
        func watchMetrics() {
            withObservationTracking { _ = observer.metrics } onChange: { metricCount.increment() }
        }
        func watch() {
            watchTraits()
            watchMetrics()
        }

        watch()
        observer.record(ContainerMetrics(size: CGSize(width: 100, height: 0), fold: nil))
        XCTAssertEqual(metricWrites, 0, "a sheet's first pass is not a container")
        XCTAssertFalse(observer.traits.isMeasured)

        observer.record(ContainerMetrics(size: CGSize(width: 382, height: 644), fold: nil))
        XCTAssertEqual(metricWrites, 1)
        XCTAssertEqual(traitWrites, 1)
        XCTAssertEqual(observer.traits.widthClass, .compact)

        watch()
        observer.record(ContainerMetrics(size: CGSize(width: 382, height: 644), fold: nil))
        XCTAssertEqual(metricWrites, 1, "the same size writes nothing")

        observer.record(ContainerMetrics(size: CGSize(width: 390, height: 644), fold: nil))
        XCTAssertEqual(metricWrites, 2)
        XCTAssertEqual(traitWrites, 1, "a resize inside one class leaves the traits alone")

        watchMetrics()
        observer.record(ContainerMetrics(size: CGSize(width: 867, height: 669), fold: nil))
        XCTAssertEqual(traitWrites, 2)
        XCTAssertEqual(observer.traits.widthClass, .expanded)
        XCTAssertEqual(observer.traits.split, .single(.notDeclared))

        watchTraits()
        observer.configure(SplitInput(
            split: FlowPageSplit(from: .expanded, primaryFraction: 0.6),
            hasPrimary: true,
            hasSecondary: true,
            paginates: false,
            isAccessibilityTextSize: false
        ))
        XCTAssertEqual(traitWrites, 3)
        XCTAssertTrue(observer.traits.showsPanes)
    }

    // MARK: - Helpers

    /// One row of the fold table: a raw region, the container it was read in, and the fold expected from it.
    private struct FoldCase {
        let name: String
        let raw: FoldRegionFrame?
        let size: CGSize
        let origin: CGPoint
        let expected: FoldRegion?

        init(
            _ name: String,
            _ raw: FoldRegionFrame?,
            _ size: CGSize,
            _ origin: CGPoint = .zero,
            expected: FoldRegion? = nil
        ) {
            self.name = name
            self.raw = raw
            self.size = size
            self.origin = origin
            self.expected = expected
        }
    }

    /// Counts observation callbacks, which arrive synchronously on the writing thread.
    private final class WriteCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return count
        }

        func increment() {
            lock.lock()
            count += 1
            lock.unlock()
        }
    }

    private func frame(
        _ minX: CGFloat,
        _ maxX: CGFloat,
        _ minY: CGFloat,
        _ maxY: CGFloat,
        active: Bool = true
    ) -> FoldRegionFrame {
        FoldRegionFrame(minX: minX, maxX: maxX, minY: minY, maxY: maxY, isActive: active)
    }
}
