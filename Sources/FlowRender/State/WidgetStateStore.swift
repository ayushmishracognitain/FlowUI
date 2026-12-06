import SwiftUI
import Observation

/// Page scoped storage for ephemeral widget state.
///
/// Server data is immutable; what the user is doing right now (a stepper count,
/// an expanded accordion, an input draft) lives here, keyed by widget id and a
/// name the widget chooses. Keeping it outside the views means state survives
/// lazy container recycling and scrolling.
///
/// A page refresh and a `switch_page` clear the store; pagination appends leave
/// it untouched.
///
/// A container whose children may repeat ids that appear elsewhere on the page,
/// such as a `thread`, hands each child a `scoped(_:)` view of the store, so the
/// same widget id in two places keeps two separate states. The ids a widget sees,
/// and sends with its actions, stay the ids of the payload.
///
/// Main actor isolated: the store is read and written from view bodies and from
/// SwiftUI control callbacks, and the isolation is what makes it `Sendable` so it
/// can be carried in `WidgetContext` and in the environment.
@Observable
@MainActor
public final class WidgetStateStore {
    /// The values of every scope of one page, shared by all views of the store.
    @Observable
    @MainActor
    fileprivate final class Storage {
        var values: [String: [String: Any]] = [:]

        nonisolated init() {}
    }

    private let storage: Storage
    /// The prefix this view of the store puts before every widget id, or `nil`
    /// for the page's own store.
    private let scope: String?

    /// Separates a scope from the widget id after it. A control character, so no
    /// id a backend sends is likely to contain it.
    private static let separator = "\u{1F}"

    public nonisolated init() {
        storage = Storage()
        scope = nil
    }

    private nonisolated init(storage: Storage, scope: String) {
        self.storage = storage
        self.scope = scope
    }

    /// A view of this store whose widget ids live in their own scope.
    ///
    /// It shares the values and the `reset()` of this store, but `widgetID` "a" in
    /// it and "a" in this store, or in a view with another scope, are separate
    /// entries. Scoping a scoped view nests the scopes.
    public func scoped(_ scope: String) -> WidgetStateStore {
        WidgetStateStore(storage: storage, scope: storageKey(scope))
    }

    public func value<T>(widgetID: String, key: String) -> T? {
        storage.values[storageKey(widgetID)]?[key] as? T
    }

    public func set<T>(_ value: T, widgetID: String, key: String) {
        storage.values[storageKey(widgetID), default: [:]][key] = value
    }

    /// A binding into the store with a default, ready to hand to SwiftUI controls.
    public func binding<T>(widgetID: String, key: String, default defaultValue: T) -> Binding<T> {
        Binding(
            get: { [weak self] in
                self?.value(widgetID: widgetID, key: key) ?? defaultValue
            },
            set: { [weak self] newValue in
                self?.set(newValue, widgetID: widgetID, key: key)
            }
        )
    }

    /// Clears every value, in every scope of the page.
    public func reset() {
        storage.values.removeAll()
    }

    private func storageKey(_ widgetID: String) -> String {
        guard let scope else { return widgetID }
        return scope + Self.separator + widgetID
    }
}
