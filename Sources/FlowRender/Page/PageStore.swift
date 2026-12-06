import SwiftUI
import Observation
import FlowCore

/// Loads, holds and mutates one server driven page.
///
/// The store owns the fetch lifecycle (initial load, pull to refresh, pagination,
/// switching to another page in place) and the decode pipeline (registry plus
/// diagnostics). Views observe `state` and render whatever it says; nothing else
/// in the framework talks to the network.
///
/// Two ids describe a store. `pageID` is the page it was created for and never
/// changes. `currentPageID` is the page whose content it holds, which a
/// `switch_page` action changes; every request the store makes uses it.
@Observable
@MainActor
public final class PageStore {
    public enum State {
        case loading
        case loaded(PageModel)
        case failed(message: String)
        case empty
    }

    public private(set) var state: State = .loading
    public private(set) var isLoadingMore = false
    /// True while a `switchPage(to:)` fetch is in flight. The current content stays
    /// on screen meanwhile; `FlowPageView` shows a small indicator over it.
    public private(set) var isSwitchingPage = false

    /// The page this store was created for. It never changes, so it is a stable
    /// key for the screen that shows the store. Requests use `currentPageID`.
    public let pageID: String
    /// The page whose content this store holds and requests.
    ///
    /// It starts as `pageID` and changes when `switchPage(to:)` lands a new page.
    /// Pull to refresh, retry, pagination and `api` actions all request it, and a
    /// host routes live reloads and analytics by it. A switch that fails or is
    /// superseded leaves it unchanged.
    public private(set) var currentPageID: String
    public let registry: WidgetRegistry
    public let stateStore = WidgetStateStore()
    /// Problems from the most recent decode, surfaced by the debug overlay.
    public private(set) var diagnostics = DecodeDiagnostics()
    /// The measurement of the page showing this store, read by the debug overlay.
    @ObservationIgnored weak var layoutObserver: FlowLayoutObserver?
    /// Counts the pages this store has shown. It moves on every time a load, a
    /// refresh, a retry or a switch puts newly fetched content on screen, and
    /// never for a mutation, which changes the content already there.
    ///
    /// Work that belongs to the content on screen, such as an `api` round trip or
    /// a next page fetch, reads it when it starts and drops its result when the
    /// value has moved on by the time it lands: the content it was meant for is gone.
    @ObservationIgnored public private(set) var contentGeneration = 0

    private let loader: any PageLoader
    /// The in flight page fetch: an initial load, a refresh or a switch. Retained so
    /// a newer request can cancel an older one instead of racing it, which
    /// otherwise lets the slower response win.
    private var fetchTask: Task<Void, any Error>?
    private var pageTask: Task<Void, Never>?

    public init(pageID: String, loader: any PageLoader, registry: WidgetRegistry) {
        self.pageID = pageID
        self.currentPageID = pageID
        self.loader = loader
        self.registry = registry
    }

    public var page: PageModel? {
        if case .loaded(let page) = state { return page }
        return nil
    }

    // MARK: - Lifecycle

    public func loadInitial() async {
        state = .loading
        await fetch(kind: .initial)
    }

    public func refresh() async {
        // Keep current content on screen while the refresh is in flight.
        stateStore.reset()
        await fetch(kind: .refresh)
    }

    public func retry() async {
        await loadInitial()
    }

    /// Loads `newPageID` and shows it in place of the current content.
    ///
    /// This is what the `switch_page` action calls. The current content stays on
    /// screen until the new page has arrived and decoded; then the page, the
    /// widget state and `currentPageID` change together. Widget state is cleared
    /// with the same reset `refresh()` performs, at the moment the new page lands,
    /// so a switch that fails keeps the state of the page still on screen.
    ///
    /// A newer fetch of any kind (another switch, a refresh, a retry) cancels this
    /// one, and this one cancels any fetch or pagination already in flight.
    ///
    /// - Throws: `CancellationError` when a newer fetch superseded this one, or the
    ///   loader or decoding error when the new page could not be shown. On a
    ///   failure the current content is kept. Only a store that had nothing on
    ///   screen yet moves to `.failed`.
    public func switchPage(to newPageID: String) async throws {
        let request = makeRequest(kind: .initial, pageID: newPageID)
        do {
            try await runFetch(request, isSwitch: true) { [weak self] decoded in
                guard let self else { return }
                self.stateStore.reset()
                self.currentPageID = newPageID
                self.show(decoded)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if case .loading = state {
                state = .failed(message: friendlyMessage(for: error))
            }
            throw error
        }
    }

    /// Fetches the page after the content on screen and appends it.
    ///
    /// The response is merged only into the content it was requested for: when a
    /// load, refresh or switch shows new content first, that cancels this fetch,
    /// and a response that still arrives is dropped.
    public func loadNextPage() async {
        guard case .loaded(let current) = state,
              current.pagination?.hasMore == true,
              !isLoadingMore else { return }

        let request = makeRequest(kind: .nextPage(postback: current.pagination?.postback))
        let postback = current.pagination?.postback
        let generation = contentGeneration

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let next = try await self.decodePage(from: try await self.loader.loadPage(request))
                guard !Task.isCancelled else { return }
                self.appendNextPage(
                    next.page,
                    diagnostics: next.diagnostics,
                    requestedWith: postback,
                    generation: generation
                )
            } catch {
                // A failed pagination fetch should not blank a healthy page.
                // The sentinel stays visible and the next appearance retries.
            }
        }
        pageTask?.cancel()
        pageTask = task
        isLoadingMore = true
        defer {
            // New content cleared the flag already and may have started its own
            // fetch, which owns it.
            if pageTask == task {
                isLoadingMore = false
            }
        }
        await task.value
    }

    /// Merges a paginated response into whatever is on screen when the response arrives.
    ///
    /// Read the page after the await: a mutation applied during the fetch belongs
    /// to it. An `api` action's `replace_widget` or a completed refresh that landed
    /// while the fetch was in flight stays, and a response whose cursor does not
    /// match the page on screen, or that was requested for content a load,
    /// refresh or switch has since replaced, is dropped. Sections and widgets already on
    /// screen keep their ids; only incoming ones are renamed on a collision, so the
    /// state attached to what is on screen stays attached.
    ///
    /// The response's diagnostics become the store's only when it is merged, and
    /// the renames of the merge are recorded into them.
    private func appendNextPage(
        _ next: PageModel,
        diagnostics nextDiagnostics: DecodeDiagnostics,
        requestedWith postback: JSONValue?,
        generation: Int
    ) {
        // New content landed while this fetch was in flight. Its cursor can look
        // the same as the old one, so the generation decides, not the cursor.
        guard generation == contentGeneration else { return }
        guard case .loaded(var current) = state else { return }
        // The page was replaced wholesale while this fetch was in flight, so the
        // cursor this response answers does not describe what is on screen.
        guard current.pagination?.postback == postback else { return }
        diagnostics = nextDiagnostics

        current.sections.append(contentsOf: next.sections)
        current.pagination = next.pagination
        // Two responses that were each internally consistent can still collide
        // with one another once merged. Earlier claimants keep their ids, and the
        // sections on screen come first.
        current.makeSectionIdentifiersUnique(recordingTo: diagnostics)
        current.makeWidgetIdentifiersUnique(recordingTo: diagnostics)
        state = .loaded(current)
    }

    /// Performs a loader round trip for an `api` action and returns the raw response
    /// for the action handler to interpret.
    public func performAction(payload: JSONValue) async throws -> Data {
        try await loader.loadPage(makeRequest(kind: .action(payload)))
    }

    /// Decodes an `api` action response off the main actor, the same way page
    /// responses are decoded. Doing it inline would block the UI for as long as a
    /// large mutation payload takes to parse.
    public func decodeActionResponse(from data: Data) async throws -> ActionResponse {
        let registry = registry
        let diagnostics = diagnostics
        return try await Task.detached(priority: .userInitiated) {
            try FlowDecoder.make(widgetDecoding: registry, diagnostics: diagnostics)
                .decode(ActionResponse.self, from: data)
        }.value
    }

    // MARK: - Mutations

    /// Applies a mutation to the page on screen.
    ///
    /// Every mutation goes through here, so this is where ids are made unique
    /// again: sections and widgets already on screen keep their ids, and an
    /// incoming one that collides with them, or with another incoming one, is
    /// renamed and recorded in `diagnostics`. Two `append_sections` or
    /// `prepend_sections` mutations whose sections carry no id therefore show two
    /// sections, not one id twice.
    public func apply(_ mutation: PageMutation) {
        guard case .loaded(var page) = state else {
            if case .replacePage(let newPage) = mutation {
                state = .loaded(newPage)
            }
            return
        }
        page.apply(mutation, recordingTo: diagnostics)
        state = .loaded(page)
    }

    // MARK: - Fetch and decode

    /// Runs one page fetch for `currentPageID`, canceling any fetch already in
    /// flight. A failure replaces the content with the error state.
    private func fetch(kind: PageRequest.Kind) async {
        do {
            try await runFetch(makeRequest(kind: kind), isSwitch: false) { [weak self] decoded in
                self?.show(decoded)
            }
        } catch is CancellationError {
            // Superseded by a newer request; the newer one owns the state.
        } catch {
            state = .failed(message: friendlyMessage(for: error))
        }
    }

    /// Loads and decodes one page, then hands it to `onLoaded` with its
    /// diagnostics, canceling any fetch or pagination already in flight.
    ///
    /// Without the cancellation two rapid requests race and whichever response
    /// lands last wins, regardless of which was asked for last. A fetch that was
    /// canceled throws `CancellationError`, whatever error its loader raised.
    private func runFetch(
        _ request: PageRequest,
        isSwitch: Bool,
        onLoaded: @escaping @MainActor (DecodedPage) -> Void
    ) async throws {
        let task = Task { [weak self] in
            guard let self else { throw CancellationError() }
            let data = try await self.loader.loadPage(request)
            let decoded = try await self.decodePage(from: data)
            try Task.checkCancellation()
            onLoaded(decoded)
        }
        fetchTask?.cancel()
        pageTask?.cancel()
        fetchTask = task
        isSwitchingPage = isSwitch
        defer {
            if fetchTask == task {
                isSwitchingPage = false
            }
        }
        do {
            try await task.value
        } catch {
            if task.isCancelled {
                throw CancellationError()
            }
            throw error
        }
    }

    /// Shows a decoded page together with its diagnostics. Both change here and
    /// nowhere earlier, so a fetch that is superseded, canceled or fails leaves
    /// the diagnostics of the page still on screen.
    ///
    /// The content generation moves on here, and pagination of the content being
    /// replaced is canceled, so the new content can start its own at once.
    private func show(_ decoded: DecodedPage) {
        contentGeneration += 1
        pageTask?.cancel()
        pageTask = nil
        isLoadingMore = false
        diagnostics = decoded.diagnostics
        state = decoded.page.allWidgets.isEmpty ? .empty : .loaded(decoded.page)
    }

    /// Builds a request that tells the loader what this client can render.
    ///
    /// The widget types are read when the request is built, so a type registered
    /// after the store was created is still announced. Nothing here waits for a
    /// measurement: the first load goes out at once.
    private func makeRequest(kind: PageRequest.Kind, pageID: String? = nil) -> PageRequest {
        PageRequest(
            pageID: pageID ?? currentPageID,
            kind: kind,
            client: FlowClientInfo(widgetTypes: registry.registeredTypes)
        )
    }

    /// A page fresh from the decoder with the problems found while decoding it.
    private struct DecodedPage {
        var page: PageModel
        var diagnostics: DecodeDiagnostics
    }

    /// Decodes a page response off the main actor into fresh diagnostics. The
    /// store's own `diagnostics` stay as they are: the caller assigns the new ones
    /// when, and only if, the page is shown.
    private func decodePage(from data: Data) async throws -> DecodedPage {
        let freshDiagnostics = DecodeDiagnostics()
        let registry = registry
        let page = try await Task.detached(priority: .userInitiated) {
            try FlowDecoder.make(widgetDecoding: registry, diagnostics: freshDiagnostics)
                .decode(PageResponse.self, from: data)
                .page
        }.value
        return DecodedPage(page: page, diagnostics: freshDiagnostics)
    }

    private func friendlyMessage(for error: Error) -> String {
        if error is DecodingError {
            return describeDecodingError(error)
        }
        return (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Please try again."
    }
}
