import SwiftUI
import Accessibility
import Observation
import FlowCore

/// A toast queued for display.
public struct ToastData: Identifiable, Sendable {
    public let id = UUID()
    public let message: String
    public let duration: TimeInterval

    public init(message: String, duration: TimeInterval = 2.5) {
        self.message = message
        self.duration = duration
    }
}

/// Presentation state owned by a `FlowPageView`: the active server driven sheet,
/// the visible toast, and a dismiss signal the host can observe.
@Observable
@MainActor
public final class FlowPresenter {
    /// The server driven sheet on screen, or `nil` for none.
    ///
    /// Every presentation gets its own token: setting a sheet when none is shown,
    /// or a sheet with another id, starts a new one, and clearing it ends it. A
    /// sheet that is closed and opened again is therefore a new presentation,
    /// even with the same id.
    public var activeSheet: SheetModel? {
        didSet {
            if activeSheet == nil {
                sheetPresentation = nil
            } else if sheetPresentation == nil || oldValue?.id != activeSheet?.id {
                presentationCount += 1
                sheetPresentation = presentationCount
            }
        }
    }
    public var toast: ToastData?
    /// Set to true by the `dismiss` action. Hosts embedding a page in their own
    /// navigation observe this to pop or dismiss the containing screen.
    public var dismissRequested = false

    /// Called when a `dismiss` action fires; the default clears the active sheet
    /// or raises `dismissRequested`.
    public var onDismiss: (() -> Void)?

    /// The token of the sheet presentation on screen, or `nil` when no sheet is.
    /// An action from a sheet carries it, so `switch_page` closes the sheet it
    /// came from and never a later presentation of a sheet with the same id.
    @ObservationIgnored private(set) var sheetPresentation: Int?
    @ObservationIgnored private var presentationCount = 0

    /// Speaks a toast's message to assistive technologies. Tests replace it to
    /// record what would be announced.
    @ObservationIgnored var announce: @MainActor (String) -> Void = FlowPresenter.postAnnouncement

    public init() {}

    /// Shows a toast for its duration and announces its message to VoiceOver,
    /// since a toast never takes focus and would otherwise go unheard.
    public func show(_ toast: ToastData) {
        self.toast = toast
        announce(toast.message)
        Task { [weak self, id = toast.id] in
            try? await Task.sleep(for: .seconds(toast.duration))
            if self?.toast?.id == id {
                self?.toast = nil
            }
        }
    }

    /// Posts a message as an accessibility announcement.
    static func postAnnouncement(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    public func present(sheet: SheetModel) {
        activeSheet = sheet
    }

    public func dismiss() {
        if let onDismiss {
            onDismiss()
        } else if activeSheet != nil {
            activeSheet = nil
        } else {
            dismissRequested = true
        }
    }
}
