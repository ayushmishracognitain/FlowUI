import SwiftUI

/// The default toast: a floating capsule near the bottom of the screen.
struct ToastView: View {
    let toast: ToastData

    var body: some View {
        Text(toast.message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
            .background(.black.opacity(0.85), in: Capsule())
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Where a page's toast is drawn, so it is visible exactly once.
enum ToastPlacement: Equatable {
    /// Over the bottom of the page.
    case page
    /// Over the bottom of the primary pane of a page showing two panes.
    case primaryPane
    /// Over the bottom of the page's presented sheet, which covers the page.
    case sheet

    /// The placement for a page in this state. A presented sheet covers the page,
    /// so while one is on screen the toast is drawn over the sheet.
    static func current(isSheetPresented: Bool, showsPanes: Bool) -> ToastPlacement {
        if isSheetPresented { return .sheet }
        return showsPanes ? .primaryPane : .page
    }
}
