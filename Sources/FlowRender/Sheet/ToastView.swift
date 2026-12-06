import SwiftUI

/// The default toast: a floating capsule near the bottom of the screen.
///
/// It slides up from the bottom edge as it fades in. With Reduce Motion on it
/// only fades.
struct ToastView: View {
    let toast: ToastData
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(toast.message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
            .background(.black.opacity(0.85), in: Capsule())
            .padding(.bottom, 24)
            .transition(Self.transition(reduceMotion: reduceMotion))
    }

    /// Whether the toast moves as it comes and goes: only while Reduce Motion is off.
    static func slides(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    /// How the toast comes and goes: a slide from the bottom edge with a fade, or
    /// a fade alone with Reduce Motion on.
    static func transition(reduceMotion: Bool) -> AnyTransition {
        slides(reduceMotion: reduceMotion) ? .move(edge: .bottom).combined(with: .opacity) : .opacity
    }

    /// The animation of a toast coming and going. The spring is what the slide
    /// has always used; the fade alone takes a short ease instead.
    static func animation(reduceMotion: Bool) -> Animation {
        slides(reduceMotion: reduceMotion) ? .spring(duration: 0.3) : .easeInOut(duration: 0.2)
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
