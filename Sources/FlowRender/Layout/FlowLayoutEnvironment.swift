import SwiftUI

/// How widgets inside a page or sheet bar draw their chrome.
///
/// Bars sit at the edges of a page, so a background that stops at a side safe
/// area inset leaves an empty column beside it. Widgets in a bar extend their
/// background, never their content, under the horizontal insets; widgets in
/// sections keep the defaults.
struct BarChrome: Equatable, Sendable {
    /// The edges a widget background extends under, beyond the safe area.
    var backgroundBleed: Edge.Set
    /// The width bar content is capped at on a page with a content column, or `nil` for none.
    var contentCap: CGFloat?

    /// Chrome outside any bar: no bleed, no cap.
    static let none = BarChrome(backgroundBleed: [], contentCap: nil)

    /// Chrome inside a bar, with an optional content cap.
    static func bar(contentCap: CGFloat? = nil) -> BarChrome {
        BarChrome(backgroundBleed: .horizontal, contentCap: contentCap)
    }
}

private struct FlowFoldRegionKey: EnvironmentKey {
    static let defaultValue: FoldRegion? = nil
}

private struct FlowHostMaxContentWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

private struct FlowBarChromeKey: EnvironmentKey {
    static let defaultValue = BarChrome.none
}

extension EnvironmentValues {
    /// The fold dividing the page container, in its coordinates, or `nil` for none.
    var flowFoldRegion: FoldRegion? {
        get { self[FlowFoldRegionKey.self] }
        set { self[FlowFoldRegionKey.self] = newValue }
    }

    /// The content width the host asks for on pages that declare none.
    var flowHostMaxContentWidth: CGFloat? {
        get { self[FlowHostMaxContentWidthKey.self] }
        set { self[FlowHostMaxContentWidthKey.self] = newValue }
    }

    /// How widgets below this point draw their chrome; `.none` outside bars.
    var flowBarChrome: BarChrome {
        get { self[FlowBarChromeKey.self] }
        set { self[FlowBarChromeKey.self] = newValue }
    }
}

public extension View {
    /// Caps and centers the content of every `FlowPageView` below this point whose
    /// page declares no `max_content_width`.
    ///
    /// Off unless set: without this modifier, or with `nil`, such a page fills its
    /// container exactly as the payload describes. It lets a host give pages from a
    /// backend that does not send the key yet a readable column on wide containers.
    /// A page that declares its own `max_content_width` keeps it, and a page showing
    /// two panes is never capped. Backgrounds stay edge to edge; only content narrows.
    ///
    /// ```swift
    /// FlowPageView(store: store)
    ///     .flowMaxContentWidth(720)
    /// ```
    func flowMaxContentWidth(_ width: CGFloat?) -> some View {
        environment(\.flowHostMaxContentWidth, width)
    }
}
