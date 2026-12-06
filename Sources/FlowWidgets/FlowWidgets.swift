import FlowRender

/// The starter widget library.
public enum FlowWidgets {
    /// Every widget type this module ships.
    ///
    /// Computed rather than stored: a stored array of existential metatypes is
    /// shared mutable global state under the Swift 6 language mode.
    public static var all: [any WidgetView.Type] {
        [
            TitleBlockWidget.self,
            ImageTextCardWidget.self,
            SeparatorWidget.self,
            ButtonRowWidget.self,
            TagRailWidget.self,
            BannerWidget.self,
            StepperRowWidget.self,
            AccordionWidget.self,
            ThreadWidget.self
        ]
    }

    /// Registers the whole library on a registry. Call once at startup, before
    /// or after registering your own widgets; last registration per type wins.
    ///
    /// `thread` is the one exception: it joined the library after 1.0, so a host
    /// that already registered its own `thread` keeps it. A starter never replaces
    /// a host widget whose type name it did not ship with.
    public static func register(on registry: WidgetRegistry) {
        let hostTypes = Set(registry.registeredTypes)
        for type in all where !shipsAfterFirstRelease(type) || !hostTypes.contains(type.typeName) {
            registry.register([type])
        }
    }

    /// Starter widgets added after 1.0.0 yield to a host widget of the same name.
    private static func shipsAfterFirstRelease(_ type: any WidgetView.Type) -> Bool {
        ObjectIdentifier(type) == ObjectIdentifier(ThreadWidget.self)
    }
}

private extension WidgetView {
    /// The JSON `type` this view renders.
    nonisolated static var typeName: String { Content.widgetType }
}
