import SwiftUI
import FlowCore

private struct FlowThemeKey: EnvironmentKey {
    static let defaultValue: any ThemeProvider = DefaultTheme()
}

private struct FlowImageLoaderKey: EnvironmentKey {
    static let defaultValue: any FlowImageLoader = DefaultImageLoader()
}

private struct FlowLayoutContextKey: EnvironmentKey {
    static let defaultValue = FlowLayoutContext.unspecified
}

public extension EnvironmentValues {
    /// The active theme. Install a custom one with `.flowTheme(_:)` at the root.
    var flowTheme: any ThemeProvider {
        get { self[FlowThemeKey.self] }
        set { self[FlowThemeKey.self] = newValue }
    }

    /// The active image loader. Install a custom one with `.flowImageLoader(_:)`.
    var flowImageLoader: any FlowImageLoader {
        get { self[FlowImageLoaderKey.self] }
        set { self[FlowImageLoaderKey.self] = newValue }
    }

    /// The container the content below this point is laid out in. The page sets it
    /// from its own measurement; `.unspecified` until then.
    var flowLayoutContext: FlowLayoutContext {
        get { self[FlowLayoutContextKey.self] }
        set { self[FlowLayoutContextKey.self] = newValue }
    }
}

public extension View {
    /// Installs a theme for every Flow-UI view below this point.
    func flowTheme(_ theme: any ThemeProvider) -> some View {
        environment(\.flowTheme, theme)
    }

    /// Installs an image loader for every Flow-UI view below this point.
    func flowImageLoader(_ loader: any FlowImageLoader) -> some View {
        environment(\.flowImageLoader, loader)
    }
}
