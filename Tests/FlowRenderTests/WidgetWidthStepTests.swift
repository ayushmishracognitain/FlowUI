import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// The widget chrome is one chain whose width step alone depends on `max_width`
/// and on a capped bar. A layout with neither takes the plain step, the 1.0 chain.
final class WidgetWidthStepTests: XCTestCase {

    func testStepFollowsMaxWidthThenTheBarCap() {
        XCTAssertEqual(WidgetWidthStep(maxWidth: nil, barContentCap: nil), .plain)
        XCTAssertEqual(WidgetWidthStep(maxWidth: 320, barContentCap: nil), .capped(320))
        XCTAssertEqual(WidgetWidthStep(maxWidth: 320, barContentCap: 640), .capped(320))
        XCTAssertEqual(WidgetWidthStep(maxWidth: 800, barContentCap: 640), .capped(640))
        XCTAssertEqual(WidgetWidthStep(maxWidth: nil, barContentCap: 640), .barCapped(640))
    }

    func testEveryOneZeroLayoutTakesThePlainStep() throws {
        let layouts = [
            WidgetLayout(),
            WidgetLayout(padding: EdgeInsetsData(top: 8, left: 8, right: 8, bottom: 8), width: .fill),
            WidgetLayout(margin: EdgeInsetsData(top: 12), width: .hug),
            WidgetLayout(cornerRadius: CornerRadiusData(uniform: 12), width: .fraction(0.5))
        ]
        for layout in layouts {
            XCTAssertNil(layout.maxWidth)
            XCTAssertEqual(WidgetWidthStep(maxWidth: layout.maxWidth, barContentCap: nil), .plain)
        }
    }

    #if canImport(AppKit)
    /// The plain step sizes a widget exactly as the 1.0 chain written out by hand:
    /// padding, then `frame(maxWidth: .infinity)` for `fill` and nothing for `hug`,
    /// then margin.
    @MainActor
    func testPlainStepSizesLikeTheOneZeroChain() {
        let padding = EdgeInsetsData(top: 8, left: 10, right: 12, bottom: 14)
        let margin = EdgeInsetsData(top: 4, left: 6, right: 6, bottom: 4)
        for width in [WidgetWidth.fill, .hug] {
            let layout = WidgetLayout(
                margin: margin,
                padding: padding,
                cornerRadius: CornerRadiusData(uniform: 12),
                background: ColorData(hex: "#FFFFFF"),
                width: width
            )
            let measured = Self.fittingSize(Text("Card").modifier(WidgetLayoutModifier(layout: layout)))
            let reference = Self.fittingSize(
                Text("Card")
                    .padding(padding.edgeInsets)
                    .frame(maxWidth: width == .fill ? .infinity : nil)
                    .padding(margin.edgeInsets)
            )
            XCTAssertEqual(measured, reference, "\(width)")
        }
    }

    @MainActor
    private static func fittingSize(_ view: some View) -> CGSize {
        NSHostingView(rootView: view).fittingSize
    }
    #endif
}
