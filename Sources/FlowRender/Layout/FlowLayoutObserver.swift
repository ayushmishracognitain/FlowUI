import SwiftUI
import Observation
import os
import FlowCore

/// Holds the measurement of one page or sheet container.
///
/// The continuous `metrics` and the discrete `traits` are separate properties, so
/// a view that reads only `traits` re-runs its body when a threshold is crossed and
/// not on every frame of a live resize. Both are written only when the new value
/// differs, because an `@Observable` write notifies readers even when nothing changed.
@Observable
@MainActor
final class FlowLayoutObserver {
    /// What the container holds, used only to label log lines.
    enum Role: String {
        case page
        case sheet
    }

    /// The size and fold of the container, updated on every geometry change.
    private(set) var metrics = ContainerMetrics.unmeasured
    /// The width class, compact height and split decision, updated on threshold crossings.
    private(set) var traits = LayoutTraits.unmeasured

    @ObservationIgnored private(set) var splitInput = SplitInput.none
    @ObservationIgnored let role: Role

    private static let logger = Logger(subsystem: "com.flowui", category: "layout")

    init(role: Role) {
        self.role = role
    }

    /// Records a measurement. A size with a zero dimension, such as the first pass a
    /// sheet reports before its real size, is ignored.
    func record(_ reading: ContainerMetrics) {
        guard reading.isUsable, reading != metrics else { return }
        metrics = reading
        refreshTraits()
    }

    /// Sets what the split rule needs to know about the page on screen.
    func configure(_ input: SplitInput) {
        guard input != splitInput else { return }
        splitInput = input
        refreshTraits()
    }

    /// The traits for a page with this split input.
    ///
    /// They are `traits` once `configure(_:)` has seen the input. Until then, in
    /// the update where a new page lands, they are worked out from the measured
    /// size, so the page's first frame already has its final layout instead of
    /// one frame of the previous page's. Only that update reads the continuous
    /// metrics.
    func traits(for input: SplitInput) -> LayoutTraits {
        guard input != splitInput else { return traits }
        return FlowLayoutResolver.traits(size: metrics.size, splitInput: input)
    }

    private func refreshTraits() {
        let next = FlowLayoutResolver.traits(size: metrics.size, splitInput: splitInput)
        guard next != traits else { return }
        log(from: traits, to: next)
        traits = next
    }

    /// One line per change of class or split state, never per frame. Only sizes,
    /// classes and reasons are logged: no ids, text or addresses.
    private func log(from old: LayoutTraits, to new: LayoutTraits) {
        guard new.isMeasured else { return }
        let width = Int(metrics.size.width.rounded())
        let height = Int(metrics.size.height.rounded())
        let role = role.rawValue
        if old.widthClass != new.widthClass || !old.isMeasured {
            let from = old.isMeasured ? old.widthClass.rawValue : "unmeasured"
            let to = new.widthClass.rawValue
            Self.logger.info(
                """
                \(role, privacy: .public) width class \(from, privacy: .public) to \(to, privacy: .public) \
                at \(width, privacy: .public) x \(height, privacy: .public)
                """
            )
        }
        guard old.split != new.split else { return }
        switch new.split {
        case .split:
            Self.logger.info(
                "\(role, privacy: .public) shows two panes at \(width, privacy: .public) x \(height, privacy: .public)"
            )
        case .single(.notDeclared):
            break
        case .single(let reason):
            Self.logger.info(
                "\(role, privacy: .public) split refused: \(String(describing: reason), privacy: .public)"
            )
        }
    }
}

/// Measures the container it is the background of and reports to an observer.
///
/// A background never changes the size of its host, and this one sits outside
/// every scroll view, so scrolling reports nothing. It ignores the keyboard, so a
/// focused text field cannot shrink the measured height and collapse a split.
struct LayoutProbe: View {
    let observer: FlowLayoutObserver
    /// Whether to read the fold. Sheets do not, because they never show panes.
    var readsFold = true
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        let readsFold = readsFold
        let layoutDirection = layoutDirection
        Color.clear
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .onGeometryChange(for: ContainerMetrics.self) { proxy in
                ContainerMetrics.read(from: proxy, readsFold: readsFold, layoutDirection: layoutDirection)
            } action: { reading in
                observer.record(reading)
            }
    }
}

/// Hands the measured container to everything below it as `\.flowLayoutContext`.
///
/// This modifier reads the continuous metrics, so its body runs on every frame of
/// a live resize; the content it wraps does not, unless it reads the context itself.
struct LayoutContextInjector: ViewModifier {
    let observer: FlowLayoutObserver

    func body(content: Content) -> some View {
        let metrics = observer.metrics
        content
            .environment(\.flowLayoutContext, FlowLayoutResolver.context(for: metrics.size))
            .environment(\.flowFoldRegion, metrics.fold)
    }
}

/// Narrows `\.flowLayoutContext` to one pane of a split page.
struct PaneContextInjector: ViewModifier {
    let pane: FlowPane
    let split: FlowPageSplit
    @Environment(\.flowLayoutContext) private var container
    @Environment(\.flowFoldRegion) private var fold

    func body(content: Content) -> some View {
        content.environment(
            \.flowLayoutContext,
            FlowLayoutResolver.paneContext(container, pane: pane, split: split, fold: fold)
        )
    }
}
