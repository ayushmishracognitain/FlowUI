import FlowRender

/// The starter widget library.
public enum FlowWidgets {
    /// Every widget type this module ships, the starters added after 1.0.0
    /// included.
    ///
    /// Registering this list directly with `registry.register(FlowWidgets.all)`
    /// replaces any host widget of the same name, a later starter's included, so a
    /// host that registered its own `thread` before would lose it. Use
    /// `register(on:)` instead: it registers the same list, but a starter that is
    /// not in `firstRelease` yields to a host widget of the same name.
    ///
    /// Computed rather than stored: a stored array of existential metatypes is
    /// shared mutable global state under the Swift 6 language mode.
    public static var all: [any WidgetView.Type] {
        firstRelease + [
            FlowThreadWidget.self
        ]
    }

    /// The eight starter widget types FlowUI 1.0.0 shipped, in the order it
    /// registered them.
    ///
    /// These replace a host widget of the same name in `register(on:)`, as they
    /// did in 1.0.0. Every starter added later is in `all` but not here, and
    /// yields to a host widget of the same name instead.
    public static var firstRelease: [any WidgetView.Type] {
        [
            TitleBlockWidget.self,
            ImageTextCardWidget.self,
            SeparatorWidget.self,
            ButtonRowWidget.self,
            TagRailWidget.self,
            BannerWidget.self,
            StepperRowWidget.self,
            AccordionWidget.self
        ]
    }

    /// Registers the whole library on a registry. Call once at startup, before
    /// or after registering your own widgets; last registration per type wins.
    ///
    /// The exception is every starter added after 1.0.0, such as `thread`: a host
    /// that already registered its own widget under that name keeps it. A starter
    /// never replaces a host widget whose type name it did not ship with.
    public static func register(on registry: WidgetRegistry) {
        let hostTypes = Set(registry.registeredTypes)
        for type in all where !shipsAfterFirstRelease(type) || !hostTypes.contains(type.typeName) {
            registry.register([type])
        }
    }

    /// Whether a starter is missing from `firstRelease`, which makes it yield to a
    /// host widget of the same name.
    static func shipsAfterFirstRelease(_ type: any WidgetView.Type) -> Bool {
        !firstRelease.contains { ObjectIdentifier($0) == ObjectIdentifier(type) }
    }
}

private extension WidgetView {
    /// The JSON `type` this view renders.
    nonisolated static var typeName: String { Content.widgetType }
}
