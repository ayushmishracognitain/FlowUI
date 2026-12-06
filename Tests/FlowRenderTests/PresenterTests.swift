import XCTest
import SwiftUI
import FlowCore
@testable import FlowRender

/// `FlowPresenter`: sheet presentations and where and how a toast shows.
@MainActor
final class PresenterTests: XCTestCase {

    func testEachSheetPresentationHasItsOwnToken() {
        let presenter = FlowPresenter()
        presenter.present(sheet: SheetModel(id: "filters"))
        let first = presenter.sheetPresentation
        XCTAssertNotNil(first)
        presenter.present(sheet: SheetModel(id: "filters"))
        XCTAssertEqual(presenter.sheetPresentation, first, "the same sheet set again is the same presentation")
        presenter.present(sheet: SheetModel(id: "sort_options"))
        let second = presenter.sheetPresentation
        XCTAssertNotEqual(second, first)
        presenter.activeSheet = nil
        XCTAssertNil(presenter.sheetPresentation)
        presenter.present(sheet: SheetModel(id: "sort_options"))
        XCTAssertNotEqual(presenter.sheetPresentation, second, "closed and opened again is a new presentation")
    }

    func testToastIsDrawnOverAPresentedSheetAndOnlyThere() {
        XCTAssertEqual(ToastPlacement.current(isSheetPresented: true, showsPanes: false), .sheet)
        XCTAssertEqual(ToastPlacement.current(isSheetPresented: true, showsPanes: true), .sheet)
        XCTAssertEqual(ToastPlacement.current(isSheetPresented: false, showsPanes: false), .page)
        XCTAssertEqual(ToastPlacement.current(isSheetPresented: false, showsPanes: true), .primaryPane)
    }

    func testShowingAToastAnnouncesItsMessage() {
        let presenter = FlowPresenter()
        var spoken: [String] = []
        presenter.announce = { spoken.append($0) }
        presenter.show(ToastData(message: "Saved"))
        XCTAssertEqual(spoken, ["Saved"])
    }

    func testToastSlidesOnlyWhileReduceMotionIsOff() {
        XCTAssertTrue(ToastView.slides(reduceMotion: false))
        XCTAssertFalse(ToastView.slides(reduceMotion: true))
        XCTAssertEqual(ToastView.animation(reduceMotion: false), .spring(duration: 0.3), "the 1.0 animation")
        XCTAssertNotEqual(ToastView.animation(reduceMotion: true), .spring(duration: 0.3))
    }

    func testSwitchIndicatorAppearsAtOnceWithReduceMotion() {
        XCTAssertNil(SwitchIndicator.appearance(reduceMotion: true))
        XCTAssertEqual(SwitchIndicator.appearance(reduceMotion: false), .easeIn(duration: 0.15))
    }
}
