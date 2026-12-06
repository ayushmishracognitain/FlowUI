import SwiftUI
import os
import FlowCore

/// `{"type": "toast", "message": "Saved"}`
public struct ToastActionHandler: ActionHandler {
    private struct Payload: Decodable {
        let message: String
        let duration: TimeInterval?
    }

    public init() {}

    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == "toast" else { return false }
        // Claim the action even when the payload is unusable. Returning false here
        // let a malformed toast fall through the whole chain and be logged as
        // "unhandled", which points at routing rather than at the bad payload.
        guard let payload = try? action.payload(Payload.self) else {
            assertionFailure("A 'toast' action needs a 'message' string, got: \(action.raw)")
            return true
        }
        context.presenter?.show(ToastData(message: payload.message, duration: payload.duration ?? 2.5))
        return true
    }
}

/// `{"type": "dismiss"}` closes the active sheet, or asks the host to dismiss the page.
public struct DismissActionHandler: ActionHandler {
    public init() {}

    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == "dismiss" else { return false }
        context.presenter?.dismiss()
        return true
    }
}

/// `{"type": "refresh_page"}` reloads the current page from the loader.
public struct RefreshPageActionHandler: ActionHandler {
    public init() {}

    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == "refresh_page" else { return false }
        await context.pageStore?.refresh()
        return true
    }
}

/// A handler for the built in `switch_page` action:
/// `{"type": "switch_page", "page_id": "reading_unread"}` shows another page in
/// place of the current one, in the page store that owns the tapped widget.
///
/// Use it for filters, segments and tabs inside a page; a new screen is a
/// deeplink. The host's navigation is left alone: no push and no dismissal of the
/// page. The current content stays on screen until the new page arrives. If the
/// fetch fails the current content stays and a toast says so; a switch superseded
/// by a newer one ends silently.
///
/// When the action comes from a widget in the page's own presented sheet, such as
/// a filter sheet, that sheet closes once the new page has landed. A failed or
/// superseded switch leaves the sheet open.
///
/// An action without a usable `page_id` does nothing. Debug builds may log it under
/// the `com.flowui` subsystem, `actions` category.
public struct SwitchPageActionHandler: ActionHandler {
    /// The toast shown when the new page could not be loaded: "Could not load
    /// this view. Try again." in English, or its translation from the framework's
    /// strings table where one exists for the user's language.
    public static var failureMessage: String {
        String(
            localized: "Could not load this view. Try again.",
            bundle: .module,
            comment: "Toast shown when a switch_page action could not load the new page."
        )
    }

    private let report: @MainActor (String) -> Void

    /// Creates the handler with the default debug log.
    public init() {
        self.init(report: { message in
            #if DEBUG
            Logger(subsystem: "com.flowui", category: "actions").error("\(message, privacy: .public)")
            #endif
        })
    }

    /// Creates the handler with a custom sink for the diagnostic of an unusable action.
    init(report: @escaping @MainActor (String) -> Void) {
        self.report = report
    }

    /// Switches the context's page store to the action's `page_id`.
    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == FlowSwitchPageAction.type else { return false }
        // Claimed even when unusable, like a malformed toast, so the problem is
        // reported as a bad payload rather than as an unhandled type.
        guard let pageID = (try? action.payload(FlowSwitchPageAction.self))?.pageID else {
            report("A 'switch_page' action needs a non empty 'page_id' string, got: \(action.raw)")
            return true
        }
        guard let store = context.pageStore else {
            report("A 'switch_page' action to '\(pageID)' has no page store to switch")
            return true
        }
        do {
            try await store.switchPage(to: pageID)
            closeSourceSheet(context)
        } catch is CancellationError {
            // A newer switch or refresh owns the page.
        } catch {
            context.presenter?.show(ToastData(message: Self.failureMessage))
        }
        return true
    }

    /// Closes the sheet the action came from, if that same presentation is still
    /// on screen. A sheet closed and opened again since is a new presentation, so
    /// it stays open, even with the same id. The presenter's `onDismiss` hook is
    /// not called: closing a sheet is not a request to dismiss the page.
    @MainActor
    private func closeSourceSheet(_ context: ActionContext) {
        guard let sheetID = context.sourceSheetID,
              let presentation = context.sourceSheetPresentation,
              let presenter = context.presenter,
              presenter.activeSheet?.id == sheetID,
              presenter.sheetPresentation == presentation else { return }
        presenter.activeSheet = nil
    }
}

/// `{"type": "open_bottom_sheet", "sheet": { ... }}` presents an inline server
/// driven sheet. Sheets that need a network round trip are a host concern: register
/// a handler for your own type, fetch, then redispatch with the inline payload.
public struct OpenBottomSheetActionHandler: ActionHandler {
    public init() {}

    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == "open_bottom_sheet" else { return false }
        guard let fragment = action.raw["sheet"], let registry = context.pageStore?.registry else { return false }
        do {
            let sheet = try fragment.decoded(
                as: SheetModel.self,
                decoder: FlowDecoder.make(widgetDecoding: registry, diagnostics: context.pageStore?.diagnostics)
            )
            context.presenter?.present(sheet: sheet)
            return true
        } catch {
            return false
        }
    }
}

/// `{"type": "api", ...}` sends the whole action object to the loader and applies
/// the mutations the backend returns. This is how a tap can update a widget in
/// place without reloading the page.
///
/// The mutations describe the content the action was fired from. When a load,
/// refresh or `switch_page` has put other content on screen before the response
/// lands, they are skipped, since they would land on a page they were not written
/// for. The response's toast still shows: the action itself did happen. Debug
/// builds may log the skip under the `com.flowui` subsystem, `actions` category.
public struct APIActionHandler: ActionHandler {
    private let report: @MainActor (String) -> Void

    /// Creates the handler with the default debug log.
    public init() {
        self.init(report: { message in
            #if DEBUG
            Logger(subsystem: "com.flowui", category: "actions").notice("\(message, privacy: .public)")
            #endif
        })
    }

    /// Creates the handler with a custom sink for the note about skipped mutations.
    init(report: @escaping @MainActor (String) -> Void) {
        self.report = report
    }

    /// Sends the action to the loader and applies the mutations it returns.
    public func handle(_ action: ActionData, context: ActionContext) async -> Bool {
        guard action.type == "api", let store = context.pageStore else { return false }
        let generation = store.contentGeneration
        do {
            let data = try await store.performAction(payload: action.raw)
            try Task.checkCancellation()
            let response = try await store.decodeActionResponse(from: data)
            try Task.checkCancellation()

            if store.contentGeneration == generation {
                for instruction in response.mutations {
                    store.apply(instruction.pageMutation)
                }
            } else if !response.mutations.isEmpty {
                report(
                    "Skipped \(response.mutations.count) mutation(s) of an 'api' action: "
                        + "the page '\(store.currentPageID)' replaced the content it was fired from"
                )
            }
            if let toast = response.toast {
                context.presenter?.show(ToastData(message: toast.message))
            }
            return true
        } catch is CancellationError {
            // The page moved on. Reporting this as a failure would put a spurious
            // error toast in front of the user.
            return true
        } catch {
            context.presenter?.show(ToastData(message: "Something went wrong"))
            return true
        }
    }
}
