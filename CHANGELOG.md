# Changelog

Flow-UI follows [semantic versioning](https://semver.org). The JSON contract is part
of the public API: additive schema changes ship in minor versions, and anything that
would break an existing payload waits for a major.

## 1.2.0 - 2026-12-07

Layout that follows the container a page gets, for wider screens, windows and
folds such as iPhone Duo, driven by new optional keys. A payload without them
renders as it did in 1.0, apart from the background fix below. There is no 1.1.0
release; the schema version this release reports is `1.2`.

### Added

- `min_item_width` on a grid section: the column count follows the width, never
  below `columns`, and the minimum grows with accessibility text sizes.
- `max_width` on a widget layout: caps the widget after `width` resolves.
- `max_content_width` on the page `layout`: a capped, centered content column while
  the scroll view, backgrounds and sticky bars stay full width.
- `split` on the page `layout` and `pane` on a section: two panes, each scrolling on
  its own, from the declared width class on. Where a fold divides the container the
  panes are its two sides. Any refusal shows the page as one column in document order.
- `FlowLayoutContext` in the environment (`\.flowLayoutContext`), set by pages,
  panes, content columns and sheets.
- `.flowMaxContentWidth(_:)`, a host opt in that caps pages declaring no
  `max_content_width`. Off unless set.
- `.flowNavigationPlacement(.systemToolbar)`, a host opt in that maps `nav` onto the
  system toolbar of an enclosing `NavigationStack` instead of drawing `FlowNavBar`.
  Off unless set.
- `switch_page`, a built in action that loads another page into the same screen in
  place, for filters, segments and tabs, with `PageStore.switchPage(to:)`,
  `PageStore.currentPageID` and `FlowClientInfo.actionTypes` (`Flow-Action-Types`).
  Sent from the page's own sheet, it closes that sheet once the new page lands;
  `ActionContext.sourceSheetID` names the sheet.
- `shadow` on a widget layout: one drop shadow behind the finished chrome, never
  clipped by the corners. Drawn only when present.
- `FlowWidgets.firstRelease`, the eight starter widget types 1.0.0 shipped.
- `thread`, a starter widget: a root widget with replies under it, joined by
  connector lines measured from the rows, with lossy replies four levels deep,
  rows that open and close like an accordion, `collapse_after` and right to left
  support. See SCHEMA.md.
- Layout log lines under the `com.flowui` subsystem, `layout` category, on a width
  class change and on a split decision, and a Layout tab in the debug console with
  the container, the split, the fold, grid columns and decode notices.

### Changed

- Section ids that repeat inside one page, across pages merged by pagination, or
  between a page and the sections an `api` mutation adds, are made unique: the later
  section becomes `id#2`, or the next suffix no section of the page was sent with.
  A widget id that a mutation repeats takes the next suffix, even one a later widget
  was sent with. Sections and widgets already on screen keep their ids, also when
  `prepend_sections` puts the new ones first. Two sections with one identity cannot
  be rendered reliably by SwiftUI; a host that keys analytics by section id sees
  the new suffix.
- `FlowWidgets.register(on:)` leaves a host's own `thread` widget in place when the
  host registered it first, and does the same for every starter added later. The
  eight 1.0 starters follow the old rule: last registration wins. `FlowWidgets.all`
  holds every starter, the later ones included, so registering it directly
  replaces a host's `thread`; `register(on:)` is the way that keeps it.
- The texts FlowUI shows on its own in this release are localizable: the
  `switch_page` failure toast (`SwitchPageActionHandler.failureMessage`), the
  accessibility label of the switch indicator, the `thread` defaults for
  `more_title` and `level_hint`, and the thread's VoiceOver values, hints and
  labels. They come from the `Localizable.strings` tables in the FlowRender and
  FlowWidgets bundles, and the default `more_title` from a plural rule in
  `Localizable.stringsdict`, English by default (`defaultLocalization` is `en`). A
  `more_title` or `level_hint` in the payload still wins. No 1.0 text changed.
- The package depends on `swift-docc-plugin` so `swift package generate-documentation`
  works. It is a build tool plugin and adds no code to an app.
- Every page mutation, including each one an `api` action applies, makes section
  and widget ids unique again and records the renames in the page's diagnostics,
  where the debug console shows them.
- `api` mutations that land after a load, a refresh or a `switch_page` replaced
  the content they were fired from are skipped, and debug builds may log it. The
  response's toast still shows.
- A `switch_page` action that a host handler for the same type declines by
  returning `false` reaches the built in handler, which claims it and switches the
  page, also when its payload is unusable. A host that handles `switch_page`
  itself returns `true`.
- `WidgetStateStore.scoped(_:)` gives a container's children state of their own.
  The `thread` widget uses it, so a reply id that repeats elsewhere keeps its own
  state.

### Fixed

- A toast is now announced to VoiceOver when it appears. It never takes focus, so
  before this it went unheard. This applies to 1.0 toasts too.
- With Reduce Motion on, a toast fades in and out instead of sliding, and the
  `switch_page` indicator appears without a fade. With Reduce Motion off the toast
  slides in and out as before.
- A toast shown while a sheet is presented, such as the failure toast of a
  `switch_page` sent from a filter sheet or a `toast` action inside a sheet, is
  drawn over the sheet. Before, it was drawn under the sheet and could not be seen.
- The background of a widget in a page or sheet bar (header or footer) stopped at a
  side safe area inset and left an empty column beside a full width bar. It runs
  under the inset; content stays inside the safe area. This shows on iPhones in
  landscape and on displays with a vertical system bar; portrait iPhones have no
  side inset and look exactly as before.

## 1.0.0 - 2026-08-16

The first Flow-UI release. The complete schema layer with lossy
decoding and diagnostics, the SwiftUI renderer with pages, carousels, grids, sticky bars,
bottom sheets, shimmer and skeletons, the open widget registry, the action dispatcher with
api mutations, the theming protocol, the widget state store, and eight starter widgets.
Ships with a fixture driven demo app, a JSON playground and a debug console.

### Added

- `FlowTrackingSink`, the seam that delivers a widget's opaque `tracking` object to the
  host once the widget has held the screen past a dwell threshold. Install with
  `.flowTrackingSink(_:)`, tune with `.flowImpressionThreshold(_:)`.
- `alt` on `ImageData`, read by VoiceOver. An image without one is treated as
  decorative and hidden from assistive technology.
- Dynamic Type. Backend `font.size` values scale through `UIFontMetrics`. Opt out per
  theme with `ThemeDefaults.scalesFontsWithDynamicType`.
- Accessibility on the widget envelope: a widget carrying `actions.tap` is exposed as a
  button with a matching accessibility action, and its subviews combine into one element.
- `DecodeDiagnostics.Kind.duplicateID`, reported when two widgets in one page claim the
  same `id`.
- A `FlowWidgets` test target covering the starter payloads.

### Changed

- **The package now builds in the Swift 6 language mode.** `swift-tools-version` is 6.0
  and every target sets `.swiftLanguageMode(.v6)`, so Xcode 16 or newer is required.
- **`WidgetView` is `@MainActor` isolated**, matching `View`. This is the one signature
  a host feels. Existing conformances compile unchanged.
- **Widget, section and page ids no longer fall back to a random UUID.** The fallback is
  derived from the element's coding path, so the same bytes decode to the same ids and a
  refresh diffs the page instead of rebuilding it. Duplicates are renamed and reported.
- `replace_widget` and `remove_widget` now reach a widget in the page header, a section
  header, a section body or the page footer. Previously `replace_widget` only searched
  section bodies.
- `PageStore` cancels superseded fetches and re-reads its state after an await, so a
  mutation applied during a pagination fetch is no longer discarded.
- `WidgetStateStore` is `@MainActor` isolated, which makes it `Sendable`.
- `width` is honored in every arrangement. `hug` and fractional widths previously worked
  only inside carousels.
- Widget payload arrays decode losslessly. One malformed button no longer empties a
  `button_row`.
- Images decode off the main actor and go through an in memory decoded-image cache.
- A widget is only clipped when it actually declares a `corner_radius`.

### Fixed

- A retain cycle in `ActionDispatcher`, one per dispatched action.
- `FlowImage` showing the previous image when its URL changed while the view kept identity.
- `APIActionHandler` decoding on the main actor and reporting cancellation as failure.
- Shimmer rendering its content twice and animating offscreen rows forever.
- A dashed `FlowSeparator` being clipped to half its stroke.
- A nav bar button with no action dispatching a junk `none` action.
- A malformed `toast` payload falling through the whole handler chain unreported.
