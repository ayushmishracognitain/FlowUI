import SwiftUI
import FlowCore

/// What an action handler can reach while handling.
public struct ActionContext {
    /// The id of the widget that fired the action, when a widget did.
    public let sourceWidgetID: String?
    /// The page store the action belongs to; for a sheet, the page that presented it.
    public weak var pageStore: PageStore?
    /// The presentation state of that page: its sheet, toast and dismissal.
    public let presenter: FlowPresenter?
    /// The id of the presented sheet the action came from, or `nil` when it came
    /// from the page itself. `switch_page` closes this sheet once the new page lands.
    public let sourceSheetID: String?
    /// The presentation of the source sheet that was on screen when the context
    /// was made, which `switch_page` compares instead of the id alone.
    let sourceSheetPresentation: Int?
    /// Re-enters the dispatcher, for handlers that unwrap composite actions.
    public let redispatch: @MainActor (ActionData) -> Void

    /// Creates a context for an action that came from the page itself.
    public init(
        sourceWidgetID: String?,
        pageStore: PageStore?,
        presenter: FlowPresenter?,
        redispatch: @escaping @MainActor (ActionData) -> Void = { _ in }
    ) {
        self.sourceWidgetID = sourceWidgetID
        self.pageStore = pageStore
        self.presenter = presenter
        self.sourceSheetID = nil
        self.sourceSheetPresentation = nil
        self.redispatch = redispatch
    }

    /// Creates a context that names the presented sheet the action came from.
    ///
    /// Make it when the action fires: it records which presentation of that sheet
    /// is on screen at that moment. When no sheet with `sourceSheetID` is
    /// presented then, `switch_page` closes no sheet.
    @MainActor
    public init(
        sourceWidgetID: String?,
        pageStore: PageStore?,
        presenter: FlowPresenter?,
        sourceSheetID: String?,
        redispatch: @escaping @MainActor (ActionData) -> Void = { _ in }
    ) {
        let isPresented = sourceSheetID != nil && presenter?.activeSheet?.id == sourceSheetID
        self.init(
            sourceWidgetID: sourceWidgetID,
            pageStore: pageStore,
            presenter: presenter,
            sourceSheetID: sourceSheetID,
            sourceSheetPresentation: isPresented ? presenter?.sheetPresentation : nil,
            redispatch: redispatch
        )
    }

    /// Creates a context with every value given, for rebuilding one.
    init(
        sourceWidgetID: String?,
        pageStore: PageStore?,
        presenter: FlowPresenter?,
        sourceSheetID: String?,
        sourceSheetPresentation: Int?,
        redispatch: @escaping @MainActor (ActionData) -> Void
    ) {
        self.sourceWidgetID = sourceWidgetID
        self.pageStore = pageStore
        self.presenter = presenter
        self.sourceSheetID = sourceSheetID
        self.sourceSheetPresentation = sourceSheetPresentation
        self.redispatch = redispatch
    }
}

/// One link in the action handling chain.
///
/// Return `true` when the action was consumed. Handlers are consulted newest
/// first, so a host handler can override a built in one for the same type.
public protocol ActionHandler {
    @MainActor func handle(_ action: ActionData, context: ActionContext) async -> Bool
}

/// A record of one dispatched action, kept in debug builds for the overlay.
public struct ActionLogEntry: Identifiable, Sendable {
    public let id = UUID()
    public let date = Date()
    public let type: String
    public let sourceWidgetID: String?
    public let handledBy: String?
}

/// Routes backend declared actions to whoever understands them.
///
/// Ships with handlers for `toast`, `dismiss`, `refresh_page`, `switch_page`,
/// `open_bottom_sheet` and `api`. Deeplinks are deliberately absent: navigation
/// belongs to the host, which registers its own handler:
///
/// ```swift
/// dispatcher.register(MyDeeplinkHandler())
/// ```
@Observable
@MainActor
public final class ActionDispatcher {
    private var handlers: [any ActionHandler] = []
    /// Handles for actions still running, so they can be cancelled together.
    private var inFlight: [Task<Void, Never>] = []
    /// Recent dispatches, newest last. Populated in debug builds only.
    public private(set) var log: [ActionLogEntry] = []

    /// Creates a dispatcher preloaded with the built in handlers.
    public init(builtIns: Bool = true) {
        if builtIns {
            register(ToastActionHandler())
            register(DismissActionHandler())
            register(RefreshPageActionHandler())
            register(SwitchPageActionHandler())
            register(OpenBottomSheetActionHandler())
            register(APIActionHandler())
        }
    }

    /// Adds a handler. Later registrations win over earlier ones.
    public func register(_ handler: any ActionHandler) {
        handlers.append(handler)
    }

    public func dispatch(_ action: ActionData, context: ActionContext) {
        let task = Task { [weak self] in
            guard let self else { return }
            await self.route(action, context: context)
        }
        inFlight.append(task)
        // Drop handles for work that has already finished, so a long lived page
        // does not accumulate them.
        inFlight.removeAll { $0.isCancelled }
    }

    /// Cancels every action still in flight. Hosts call this when tearing a page
    /// down so an `api` round trip cannot land against a screen that is gone.
    public func cancelInFlight() {
        for task in inFlight {
            task.cancel()
        }
        inFlight.removeAll()
    }

    private func route(_ action: ActionData, context: ActionContext) async {
        // The context handed to handlers is rebuilt from plain locals, so the
        // redispatch closure captures values and never the context that stores it.
        // Capturing the context would be a reference cycle, one per action.
        let widgetID = context.sourceWidgetID
        let store = context.pageStore
        let presenter = context.presenter
        let sheetID = context.sourceSheetID
        let sheetPresentation = context.sourceSheetPresentation

        let resolved = ActionContext(
            sourceWidgetID: widgetID,
            pageStore: store,
            presenter: presenter,
            sourceSheetID: sheetID,
            sourceSheetPresentation: sheetPresentation,
            redispatch: { [weak self] inner in
                let fresh = ActionContext(
                    sourceWidgetID: widgetID,
                    pageStore: store,
                    presenter: presenter,
                    sourceSheetID: sheetID,
                    sourceSheetPresentation: sheetPresentation,
                    redispatch: { _ in }
                )
                self?.dispatch(inner, context: fresh)
            }
        )

        for handler in handlers.reversed() {
            guard await handler.handle(action, context: resolved) else { continue }
            guard !Task.isCancelled else { return }
            record(action, context: resolved, handledBy: String(describing: type(of: handler)))
            return
        }
        guard !Task.isCancelled else { return }
        record(action, context: resolved, handledBy: nil)
    }

    private func record(_ action: ActionData, context: ActionContext, handledBy: String?) {
        #if DEBUG
        log.append(ActionLogEntry(
            type: action.type,
            sourceWidgetID: context.sourceWidgetID,
            handledBy: handledBy
        ))
        if log.count > 200 {
            log.removeFirst(log.count - 200)
        }
        #endif
    }
}

private struct FlowDispatcherKey: EnvironmentKey {
    static let defaultValue: ActionDispatcher? = nil
}

public extension EnvironmentValues {
    /// The dispatcher installed by the nearest `FlowPageView` or `FlowSheetView`.
    var flowDispatcher: ActionDispatcher? {
        get { self[FlowDispatcherKey.self] }
        set { self[FlowDispatcherKey.self] = newValue }
    }
}
