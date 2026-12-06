import SwiftUI

/// Where a `FlowPageView` places the backend driven navigation bar (`nav`).
///
/// `.page` is the default: the page draws `FlowNavBar` itself, at its top, and
/// works inside any container. `.systemToolbar` hands the title and buttons to the
/// host's navigation container instead, through `.navigationTitle` and
/// `.toolbar`, so the system lays them out like any native toolbar.
///
/// Items placed through the system toolbar follow wherever the system puts its
/// bars: on wider containers, in windows, on a fold, or in a vertical system bar on
/// some displays, the system decides where each item goes. A hand drawn bar stays
/// inside the page at every size.
///
/// `.systemToolbar` needs the page to be shown inside a `NavigationStack` or a
/// `NavigationSplitView`. Without one the toolbar has nowhere to appear and the
/// page shows no navigation bar at all, which is why it is never the default.
public struct FlowNavigationPlacement: Sendable, Hashable {
    private enum Kind: Sendable, Hashable {
        case page
        case systemToolbar
    }

    private let kind: Kind

    private init(_ kind: Kind) {
        self.kind = kind
    }

    /// The page draws `FlowNavBar` at its top. Works in any container.
    public static let page = FlowNavigationPlacement(.page)

    /// The page maps `nav` onto the host's navigation container: the title becomes
    /// the navigation title, `left_button` a leading toolbar item and
    /// `right_buttons` trailing toolbar items. Requires a `NavigationStack` or
    /// `NavigationSplitView` around the page.
    public static let systemToolbar = FlowNavigationPlacement(.systemToolbar)

    /// Whether the page hands `nav` to the system toolbar.
    var usesSystemToolbar: Bool {
        kind == .systemToolbar
    }
}

private struct FlowNavigationPlacementKey: EnvironmentKey {
    static let defaultValue = FlowNavigationPlacement.page
}

extension EnvironmentValues {
    /// Where pages below this point place their `nav`; `.page` unless the host opts in.
    var flowNavigationPlacement: FlowNavigationPlacement {
        get { self[FlowNavigationPlacementKey.self] }
        set { self[FlowNavigationPlacementKey.self] = newValue }
    }
}

public extension View {
    /// Chooses where every `FlowPageView` below this point places its `nav`.
    ///
    /// Off unless set: without this modifier pages draw `FlowNavBar` themselves at
    /// their top. With `.systemToolbar` the title and buttons go to the
    /// host's navigation container, so the system can move them where it moves its
    /// own bars, a vertical system bar on some displays included. Apply it only
    /// where the page sits inside a `NavigationStack` or `NavigationSplitView`.
    ///
    /// ```swift
    /// NavigationStack {
    ///     FlowPageView(store: store)
    ///         .flowNavigationPlacement(.systemToolbar)
    /// }
    /// ```
    func flowNavigationPlacement(_ placement: FlowNavigationPlacement) -> some View {
        environment(\.flowNavigationPlacement, placement)
    }
}
