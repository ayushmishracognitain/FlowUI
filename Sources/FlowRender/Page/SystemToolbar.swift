import SwiftUI
import FlowCore

/// One nav button as the system toolbar shows it, in plain values, so the mapping
/// from `NavModel` is checked without a view.
///
/// A toolbar item needs a symbol and a title to be placed in a vertical system bar
/// on some displays, and the title is also what assistive technologies read, so an
/// icon only button gets a title made from its symbol name.
struct NavToolbarItem: Equatable, Sendable {
    /// Which side of the navigation container the item belongs to.
    enum Role: Equatable, Sendable {
        case leading
        case trailing
    }

    var role: Role
    /// The SF Symbol name, or `nil` for a text only button.
    var symbol: String?
    /// The backend title, or `nil` when it is absent or blank.
    var title: String?
    /// The label read by assistive technologies and shown where the system shows
    /// item titles: the title when present, else the humanised symbol name.
    var accessibilityLabel: String
    /// The action the tap dispatches, or `nil` for a button that does nothing.
    var action: ActionData?
    var isDisabled: Bool
    /// The colour the label is drawn in: the title colour, else the icon colour,
    /// else `nil` for the system tint.
    var tint: ColorData?

    /// Every toolbar item a nav declares: the left button first as the leading
    /// item, then the right buttons in payload order as trailing items. A button
    /// with neither a title nor an icon has nothing to show and is left out.
    static func items(for nav: NavModel) -> [NavToolbarItem] {
        var items: [NavToolbarItem] = []
        if let left = nav.leftButton,
           let item = item(for: left, role: .leading, defaultAction: ActionData(type: "dismiss")) {
            items.append(item)
        }
        for button in nav.rightButtons ?? [] {
            if let item = item(for: button, role: .trailing, defaultAction: nil) {
                items.append(item)
            }
        }
        return items
    }

    /// The item for one button. The left button dispatches `dismiss` when it
    /// declares no action, the same as `FlowNavBar`; a right button without one
    /// does nothing.
    static func item(for button: ButtonData, role: Role, defaultAction: ActionData?) -> NavToolbarItem? {
        let title = nonBlank(button.title.text)
        let symbol = button.icon.flatMap { nonBlank($0.symbol) }
        guard let label = title ?? symbol.map(humanised(symbol:)) else { return nil }
        return NavToolbarItem(
            role: role,
            symbol: symbol,
            title: title,
            accessibilityLabel: label,
            action: button.action ?? defaultAction,
            isDisabled: button.isDisabled ?? false,
            tint: button.title.color ?? button.icon?.color
        )
    }

    /// The text of a nav title or subtitle, or `nil` when it is absent or blank.
    static func text(_ data: TextData?) -> String? {
        data.flatMap { nonBlank($0.text) }
    }

    /// A readable name for an SF Symbol: dots and underscores become spaces, the
    /// `fill` variant is dropped, and the first letter is capitalised, so
    /// `bell.badge.fill` reads "Bell badge".
    static func humanised(symbol: String) -> String {
        let words = symbol
            .split(whereSeparator: { $0 == "." || $0 == "_" })
            .map(String.init)
            .filter { $0 != "fill" }
        guard let first = words.first else { return symbol }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst()).joined(separator: " ")
    }

    private static func nonBlank(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}

/// Maps a page's `nav` onto the host's navigation container: navigation title and
/// subtitle, inline title display on iOS, leading and trailing toolbar items, and
/// the toolbar background.
///
/// Under `.page` placement it leaves the content untouched. Under
/// `.systemToolbar` the content gets one `background` whose structure never
/// depends on the nav: every navigation modifier sits on a zero size carrier view
/// inside it, and navigation titles, toolbar items and toolbar backgrounds reach
/// the navigation container from there as they do from the content itself. A
/// page that gains or loses its nav, through a load, a `switch_page` or a
/// `replace_page`, therefore keeps its scroll position, its widget state and the
/// identity of every row. A nav without a title, and a page without a nav, set
/// no title at all, so a title the host gives the page stays.
struct SystemToolbarModifier: ViewModifier {
    /// Whether the page hands its nav to the system toolbar. A constant of the
    /// host's placement, never of the page.
    let isEnabled: Bool
    let nav: NavModel?
    let relay: FlowActionRelay

    func body(content: Content) -> some View {
        if isEnabled {
            content.background {
                SystemNavCarrier(nav: nav, relay: relay)
            }
        } else {
            content
        }
    }
}

/// The zero size view that carries a nav's title, toolbar items and toolbar
/// background to the navigation container. Without a nav it carries nothing.
private struct SystemNavCarrier: View {
    let nav: NavModel?
    let relay: FlowActionRelay
    @Environment(\.flowTheme) private var theme

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .background {
                if let nav {
                    let items = NavToolbarItem.items(for: nav)
                    Color.clear
                        .modifier(NavTitleModifier(
                            title: NavToolbarItem.text(nav.title),
                            subtitle: NavToolbarItem.text(nav.subtitle)
                        ))
                        .toolbar {
                            ToolbarItemGroup(placement: Self.leadingPlacement) {
                                buttons(items.filter { $0.role == .leading })
                            }
                            ToolbarItemGroup(placement: Self.trailingPlacement) {
                                buttons(items.filter { $0.role == .trailing })
                            }
                        }
                        .modifier(ToolbarBackgroundModifier(color: theme.color(nav.backgroundColor)))
                }
            }
    }

    private func buttons(_ items: [NavToolbarItem]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            NavToolbarButton(item: item, relay: relay)
        }
    }

    #if os(iOS)
    private static let leadingPlacement = ToolbarItemPlacement.topBarLeading
    private static let trailingPlacement = ToolbarItemPlacement.topBarTrailing
    #else
    private static let leadingPlacement = ToolbarItemPlacement.navigation
    private static let trailingPlacement = ToolbarItemPlacement.primaryAction
    #endif
}

/// One toolbar button. The label always carries the symbol and a title when the
/// backend gives a symbol, so the system can show either and assistive
/// technologies read the title.
private struct NavToolbarButton: View {
    let item: NavToolbarItem
    let relay: FlowActionRelay
    @Environment(\.flowTheme) private var theme

    var body: some View {
        Button {
            guard let action = item.action else { return }
            relay(action, from: nil)
        } label: {
            if let symbol = item.symbol {
                Label(item.accessibilityLabel, systemImage: symbol)
            } else {
                Text(item.accessibilityLabel)
            }
        }
        .disabled(item.isDisabled)
        .tint(theme.color(item.tint))
    }
}

/// The navigation title and, where the platform has one, the subtitle. Each is
/// applied only when the backend gives it, so a host's own title stays otherwise.
private struct NavTitleModifier: ViewModifier {
    let title: String?
    let subtitle: String?

    func body(content: Content) -> some View {
        withSubtitle(withTitle(content))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private func withTitle(_ content: Content) -> some View {
        if let title {
            content.navigationTitle(title)
        } else {
            content
        }
    }

    @ViewBuilder
    private func withSubtitle(_ content: some View) -> some View {
        #if os(macOS)
        if let subtitle {
            content.navigationSubtitle(subtitle)
        } else {
            content
        }
        #elseif compiler(>=6.2)
        // The iOS navigation subtitle ships with the iOS 26 SDK and runtime.
        if #available(iOS 26.0, *) {
            if let subtitle {
                content.navigationSubtitle(subtitle)
            } else {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Paints the navigation bar (iOS) or window toolbar (macOS) in the nav's
/// `bg_color` and keeps it visible, so the bar matches the colour the page asks
/// for. Without a resolvable colour the system background stays.
private struct ToolbarBackgroundModifier: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            content
                .toolbarBackground(color, for: Self.bar)
                .toolbarBackground(.visible, for: Self.bar)
        } else {
            content
        }
    }

    #if os(iOS)
    private static let bar = ToolbarPlacement.navigationBar
    #else
    private static let bar = ToolbarPlacement.windowToolbar
    #endif
}
