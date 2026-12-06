import SwiftUI
import FlowCore

/// The generic server driven screen.
///
/// Give it a `PageStore` and it does the rest: loading skeleton, error and empty
/// states, backend driven nav bar, sticky or scrolling header and footer bars,
/// sections in every arrangement, pull to refresh and cursor pagination.
///
/// When a `switch_page` action swaps the page in place, the scroll view and every
/// section or widget whose id the new page repeats keep their identity, so a pill
/// row in a sticky header or in a section above the list stays where it is. The
/// scroll view returns to its top, and a small indicator shows over the content
/// while the new page is on its way, without moving anything.
///
/// The nav bar is drawn inside the page by default. A host that shows the page in
/// a `NavigationStack` can hand it to the system toolbar instead with
/// `.flowNavigationPlacement(.systemToolbar)`.
///
/// The page measures its own container and hands it down as
/// `\.flowLayoutContext`. What it does with the measurement is chosen by the
/// payload: a page that declares `layout.split` shows two panes once its container
/// is wide enough, and a page with `max_content_width` (or a host opt in through
/// `.flowMaxContentWidth(_:)`) caps and centers its content. A page with neither
/// renders one full width column at every size.
///
/// ```swift
/// let registry = WidgetRegistry()
/// registry.register(MyCardWidget.self)
/// let store = PageStore(pageID: "home", loader: MyLoader(), registry: registry)
/// FlowPageView(store: store)
/// ```
public struct FlowPageView<LoadingView: View>: View {
    private let store: PageStore
    private let loadingView: LoadingView

    @State private var dispatcher: ActionDispatcher
    @State private var presenter = FlowPresenter()
    @State private var layout = FlowLayoutObserver(role: .page)
    @Environment(\.flowTheme) private var theme
    @Environment(\.flowHostMaxContentWidth) private var hostMaxContentWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.flowNavigationPlacement) private var navigationPlacement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Creates a page with a custom loading view. Pass a preconfigured dispatcher
    /// to add host handlers (deeplinks, custom action types); omitting it uses the
    /// built in handlers alone. Pass a presenter to observe dismissal and drive
    /// presentation from the host side.
    public init(
        store: PageStore,
        dispatcher: ActionDispatcher? = nil,
        presenter: FlowPresenter? = nil,
        @ViewBuilder loadingView: () -> LoadingView
    ) {
        self.store = store
        self.loadingView = loadingView()
        _dispatcher = State(initialValue: dispatcher ?? ActionDispatcher())
        _presenter = State(initialValue: presenter ?? FlowPresenter())
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let nav = store.page?.nav, !navigationPlacement.usesSystemToolbar {
                FlowNavBar(nav)
            }
            content
        }
        .modifier(SystemToolbarModifier(
            isEnabled: navigationPlacement.usesSystemToolbar,
            nav: store.page?.nav,
            relay: relay
        ))
        .background(theme.defaults.pageBackground)
        .background { LayoutProbe(observer: layout) }
        .modifier(LayoutContextInjector(observer: layout))
        .onChange(of: splitInput, initial: true) { _, input in
            layout.configure(input)
            store.layoutObserver = layout
        }
        .environment(\.flowRegistry, store.registry)
        .environment(\.flowStateStore, store.stateStore)
        .environment(\.flowDispatcher, dispatcher)
        .environment(\.flowActionRelay, relay)
        .sheet(item: sheetBinding) { sheet in
            FlowSheetView(sheet)
                .environment(\.flowRegistry, store.registry)
                .environment(\.flowStateStore, store.stateStore)
                .environment(\.flowDispatcher, dispatcher)
                .environment(\.flowActionRelay, relay(sheetID: sheet.id))
                .overlay(alignment: .bottom) {
                    // The sheet covers the page, so its toast shows here meanwhile.
                    if let toast = presenter.toast, toastPlacement == .sheet {
                        ToastView(toast: toast)
                    }
                }
                .animation(ToastView.animation(reduceMotion: reduceMotion), value: presenter.toast?.id)
        }
        .overlay(alignment: .bottom) {
            // A page showing two panes centers the toast over its primary pane instead.
            if let toast = presenter.toast, toastPlacement == .page {
                ToastView(toast: toast)
            }
        }
        .animation(ToastView.animation(reduceMotion: reduceMotion), value: presenter.toast?.id)
        .task {
            if case .loading = store.state, store.page == nil {
                await store.loadInitial()
            }
        }
    }

    /// The presenter driving sheets, toasts and dismissal for this page. Hosts can
    /// observe `dismissRequested` through this to pop their own navigation.
    public var pagePresenter: FlowPresenter { presenter }

    private var relay: FlowActionRelay {
        relay(sheetID: nil)
    }

    /// The relay for widgets of the page (`sheetID` nil) or of the presented sheet
    /// with that id, so a handler can tell where an action came from.
    private func relay(sheetID: String?) -> FlowActionRelay {
        FlowActionRelay { [store, dispatcher, presenter] action, widgetID in
            dispatcher.dispatch(
                action,
                context: ActionContext(
                    sourceWidgetID: widgetID,
                    pageStore: store,
                    presenter: presenter,
                    sourceSheetID: sheetID
                )
            )
        }
    }

    /// What the split rule needs from the page on screen. A page without
    /// `layout.split` always gives `.none`.
    private var splitInput: SplitInput {
        SplitInput(page: store.page, isAccessibilityTextSize: dynamicTypeSize.isAccessibilitySize)
    }

    /// Whether the page shows two panes. Reads the measured traits only for a page
    /// that declares a split, so no other page re-renders when a threshold is crossed.
    private var showsPanes: Bool {
        guard store.page?.layout?.split != nil else { return false }
        return layout.traits(for: splitInput).showsPanes
    }

    /// Where the presenter's toast is drawn: over the presented sheet while there
    /// is one, else over the page or its primary pane.
    private var toastPlacement: ToastPlacement {
        ToastPlacement.current(isSheetPresented: presenter.activeSheet != nil, showsPanes: showsPanes)
    }

    private var sheetBinding: Binding<SheetModel?> {
        Binding(
            get: { presenter.activeSheet },
            set: { presenter.activeSheet = $0 }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch store.state {
        case .loading:
            loadingView
        case .failed(let message):
            DefaultErrorView(message: message) {
                Task { await store.retry() }
            }
        case .empty:
            DefaultEmptyView()
        case .loaded(let page):
            loadedContent(page)
        }
    }

    /// Every branch that differs from the plain column is chosen by a constant of
    /// the payload, never by a measurement: `layout.split` first, then the content
    /// cap. A page with neither always takes `plainColumn`.
    @ViewBuilder
    private func loadedContent(_ page: PageModel) -> some View {
        if let split = page.layout?.split {
            if layout.traits(for: splitInput).showsPanes {
                PagePanes(
                    page: page,
                    split: split,
                    toast: toastPlacement == .primaryPane ? presenter.toast : nil,
                    refreshes: page.refresh?.pullToRefresh ?? false,
                    resetKey: store.currentPageID,
                    isSwitching: store.isSwitchingPage
                ) { [store] in
                    await store.refresh()
                }
            } else {
                // Refused or below its width class: exactly the page without `split`.
                singleColumn(page)
            }
        } else {
            singleColumn(page)
        }
    }

    @ViewBuilder
    private func singleColumn(_ page: PageModel) -> some View {
        if let cap = FlowLayoutResolver.maxContentWidth(page: page.layout, host: hostMaxContentWidth) {
            cappedColumn(page, cap: cap)
        } else {
            plainColumn(page)
        }
    }

    /// One full width column with its bars: the page every payload without a 1.1
    /// page key gets.
    @ViewBuilder
    private func plainColumn(_ page: PageModel) -> some View {
        if let header = page.header, header.sticky {
            bar(header)
        }
        scrollContent(page)
        if let footer = page.footer, footer.sticky {
            bar(footer)
        }
    }

    private func scrollContent(_ page: PageModel) -> some View {
        PageScrollView(resetKey: store.currentPageID, isSwitching: store.isSwitchingPage) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ScrollTopAnchor()
                scrollRows(page)
            }
        }
        .flowIfRefreshable(page.refresh?.pullToRefresh ?? false) { [store] in
            await store.refresh()
        }
    }

    /// `max_content_width`: the scroll view stays full width, so backgrounds,
    /// indicators and gestures run edge to edge, while a column inside it is capped
    /// and centered. Sticky bar content follows the column.
    @ViewBuilder
    private func cappedColumn(_ page: PageModel, cap: CGFloat) -> some View {
        if let header = page.header, header.sticky {
            bar(header, contentCap: cap)
        }
        PageScrollView(resetKey: store.currentPageID, isSwitching: store.isSwitchingPage) {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ScrollTopAnchor()
                scrollRows(page)
            }
            .frame(maxWidth: cap)
            .frame(maxWidth: .infinity)
            .transformEnvironment(\.flowLayoutContext) { context in
                context = FlowLayoutResolver.contentColumnContext(context, maxContentWidth: cap)
            }
        }
        .flowIfRefreshable(page.refresh?.pullToRefresh ?? false) { [store] in
            await store.refresh()
        }
        if let footer = page.footer, footer.sticky {
            bar(footer, contentCap: cap)
        }
    }

    @ViewBuilder
    private func scrollRows(_ page: PageModel) -> some View {
        if let header = page.header, !header.sticky {
            bar(header)
        }
        ForEach(page.sections) { section in
            SectionRenderer(section)
        }
        if let footer = page.footer, !footer.sticky {
            bar(footer)
        }
        if page.pagination?.hasMore == true {
            paginationSentinel
        }
    }

    private func bar(_ bar: PageBar, contentCap: CGFloat? = nil) -> some View {
        PageBarStack(bar: bar, contentCap: contentCap)
    }

    /// Fetches the next page when it appears, and again whenever a load, refresh
    /// or switch shows new content while it stays on screen, which is what a new
    /// page too short to scroll needs to load its own next page.
    private var paginationSentinel: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .task(id: store.contentGeneration) {
                await store.loadNextPage()
            }
    }
}

public extension FlowPageView where LoadingView == DefaultPageSkeleton {
    /// Creates a page with the default shimmering skeleton as its loading view.
    init(store: PageStore, dispatcher: ActionDispatcher? = nil, presenter: FlowPresenter? = nil) {
        self.init(store: store, dispatcher: dispatcher, presenter: presenter) { DefaultPageSkeleton() }
    }
}

/// A page's vertical scroll view. It returns to its top when `resetKey` changes,
/// which is when a `switch_page` lands, and shows `SwitchIndicator` while one is
/// in flight. The content must start with a `ScrollTopAnchor`.
struct PageScrollView<Content: View>: View {
    let resetKey: String
    let isSwitching: Bool
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content
            }
            .onChange(of: resetKey) {
                // Scroll once the new rows are laid out. Scrolling in the same
                // update as the content swap measures against the old rows.
                Task { @MainActor in
                    proxy.scrollTo(ScrollTopAnchor.id, anchor: .top)
                }
            }
        }
        .overlay(alignment: .top) {
            if isSwitching {
                SwitchIndicator()
            }
        }
    }
}

/// A zero height row marking the top of a page's scroll content, for
/// `PageScrollView` to scroll back to.
struct ScrollTopAnchor: View {
    static let id = "flow.scroll_top"

    var body: some View {
        Color.clear
            .frame(height: 0)
            .id(Self.id)
            .accessibilityHidden(true)
    }
}

/// The signal that a `switch_page` is loading: a small spinner floating over the
/// top of the content. It is an overlay, so nothing moves, and it waits a moment
/// before appearing so a fast switch shows nothing at all.
struct SwitchIndicator: View {
    /// What assistive technologies read for the indicator, from the framework's strings table.
    static var label: String {
        String(
            localized: "Loading",
            bundle: .module,
            comment: "Accessibility label of the small spinner shown while a switch_page action loads the new page."
        )
    }

    /// How the indicator appears once its delay is over: a short fade, or at once
    /// with Reduce Motion on.
    static func appearance(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeIn(duration: 0.15)
    }

    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .padding(8)
            .background(.regularMaterial, in: Circle())
            .padding(.top, 8)
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityLabel(Self.label)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation(Self.appearance(reduceMotion: reduceMotion)) { isVisible = true }
            }
    }
}

extension View {
    /// Adds pull to refresh only when the page enables it.
    @ViewBuilder
    func flowIfRefreshable(_ enabled: Bool, action: @escaping @Sendable () async -> Void) -> some View {
        if enabled {
            refreshable(action: action)
        } else {
            self
        }
    }
}
