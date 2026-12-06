<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/hero-dark.svg">
  <img alt="Flow-UI: your backend sends JSON, your app renders the screen" src=".github/assets/hero-light.svg" width="100%">
</picture>

<!-- One source line on purpose: a line break between badges makes GitHub stack them. -->
[![CI](https://github.com/ayushmishracognitain/FlowUI/actions/workflows/ci.yml/badge.svg)](https://github.com/ayushmishracognitain/FlowUI/actions/workflows/ci.yml) [![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138.svg?style=flat)](https://swift.org) [![Platforms](https://img.shields.io/badge/iOS%2017%20%7C%20macOS%2014-4F8CFF.svg?style=flat)](https://developer.apple.com) [![SPM](https://img.shields.io/badge/SPM-compatible-4F8CFF.svg?style=flat)](https://swift.org/package-manager) [![License](https://img.shields.io/badge/license-MIT-4F8CFF.svg?style=flat)](LICENSE)

</div>

# Flow-UI

**Server driven UI for SwiftUI**, by [Cognitain](https://www.cognitain.in). Ship a new screen without shipping a new build.
The backend describes pages, sections and widgets as JSON; Flow-UI decodes it, lays
it out, renders it as native SwiftUI, and routes every interaction back to your code.

A server driven UI (SDUI) framework for iOS 17 and later, free and MIT licensed. No
networking stack, no image library, no design system. Those are seams your app plugs
into.

**Docs:** [flowui.tech](https://flowui.tech/)
· **Playground:** [paste JSON, see the screen](https://flowui.tech/playground/)

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/device-dark.png">
    <img alt="A Flow-UI page running in the demo app" src=".github/assets/device-light.png" width="300">
  </picture>
</div>

## See it work

<table>
<tr>
<td width="50%" valign="top" align="center">
  <img src=".github/assets/resilience.gif" width="290" alt="Broken widgets contained, the page still renders">
  <br><br><b>One bad widget never blanks a screen</b>
  <br><sub>Unknown types and malformed payloads become labeled cards. The debug console names the exact key path.</sub>
</td>
<td width="50%" valign="top" align="center">
  <img src=".github/assets/mutation.gif" width="290" alt="An api action replacing one card in place">
  <br><br><b>Update one widget, not the page</b>
  <br><sub>A tap sends an <code>api</code> action, the backend answers with a mutation, the card swaps in place.</sub>
</td>
</tr>
<tr>
<td width="50%" valign="top" align="center">
  <img src=".github/assets/playground.gif" width="290" alt="Choosing a widget template and seeing it render live">
  <br><br><b>Paste JSON, see the screen</b>
  <br><sub>The demo ships a playground that renders anything you give it, including your own widgets.</sub>
</td>
<td width="50%" valign="top" align="center">
  <img src=".github/assets/shimmer.gif" width="290" alt="A skeleton resolving into loaded content">
  <br><br><b>Loading states are not an afterthought</b>
  <br><sub>Shimmer, skeletons and placeholder colors are built in and toggled from the payload.</sub>
</td>
</tr>
</table>

## Every screen, the iPhone Duo included

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/duo-states-dark.png">
    <img alt="A dashboard built from Flow-UI JSON on iPhone Duo: folded with search, alerts and tabs in the vertical system bar; half open and open on its side as two panes; upright as one column with the toolbar on top and a tab bar below" src=".github/assets/duo-states-light.png" width="100%">
  </picture>
</div>

<table>
<tr>
<td width="42%" valign="top" align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/duo-fold-dark.gif">
    <img src=".github/assets/duo-fold-light.gif" width="300" alt="iPhone Duo unfolding onto its side into two panes, turning upright into one column and folding shut, the page following live">
  </picture>
</td>
<td width="58%" valign="top">

A newsroom dashboard whose every screen is Flow-UI JSON, and one response laid out
live for the container the page really gets:

- **Folded**, the page is one column, and its search and alerts buttons sit in the
  cover display's vertical system bar with the tabs.
- **Half open**, it is two panes, one on each side of the fold.
- **Open on its side**, the same two panes, each scrolling on its own.
- **Upright**, the open display is too narrow for two panes at this page's
  threshold, so it is one column again, with the buttons in a toolbar on top and
  a tab bar below.

Nothing is fetched again on a fold.

It takes four optional keys:

- `layout.split` on the page and `pane` on a section: two panes from the width
  class you choose.
- `layout.max_content_width` on the page: a capped, centered column on wide
  screens.
- `min_item_width` on a grid section: as many columns as fit.
- `max_width` on a widget: a cap after `width` resolves.

A payload without them renders exactly as it did in 1.0, so iPhones in portrait
look the same as before. The host can opt in to two more:
`.flowMaxContentWidth(_:)` for backends that send no cap yet, and
`.flowNavigationPlacement(.systemToolbar)`, which hands the page's `nav` to the
system so its buttons can sit in the Duo's vertical system bar.

Width classes and the rules for when a page splits are in
[SCHEMA.md](SCHEMA.md#width-classes-since-11).

</td>
</tr>
</table>

## Installation

Swift Package Manager. In Xcode: **File > Add Package Dependencies**, and paste the
repository URL. Or in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ayushmishracognitain/FlowUI.git", from: "1.0.0")
]
```

| Product | Take this when |
| --- | --- |
| `FlowUI` | You are building an app. Schema, renderer and the starter widgets. |
| `FlowRender` | You want the renderer without the starter widget library. |
| `FlowCore` | Schema only. Foundation, no SwiftUI, so it runs in backend tooling and tests. |

Requires Xcode 16 or newer: the package builds in the Swift 6 language mode. The
fold aware parts of the layout need Xcode 27.1 or newer and iOS 27.1 at run time;
with an older Xcode or OS the same pages lay out by width alone.

The adaptive layout, `switch_page` and the `thread` widget are on `main` and ship
in 1.1.0. Until that is tagged, try them with `branch: "main"`.

## Quick start

```swift
import FlowUI

// 1. Register widgets once at startup.
let registry = WidgetRegistry()
FlowWidgets.register(on: registry)          // the starter library
registry.register(ItineraryCardWidget.self)     // your own widgets

// 2. Implement PageLoader with whatever networking you already have.
struct APILoader: PageLoader {
    func loadPage(_ request: PageRequest) async throws -> Data {
        try await myClient.fetch("/pages/\(request.pageID)")
    }
}

// 3. Render.
let store = PageStore(pageID: "home", loader: APILoader(), registry: registry)
FlowPageView(store: store)
```

UIKit hosts use `FlowHostingController(store:)` instead of `FlowPageView`.

A page draws its backend `nav` bar itself by default, so it works in any container.
A host that shows the page inside a `NavigationStack` or `NavigationSplitView` can
hand the title and buttons to the system toolbar instead, with
`.flowNavigationPlacement(.systemToolbar)`. The system then places them wherever it
places its own bars, a vertical system bar on some displays included; on wider
containers and on a fold it decides where each item goes. Without a navigation
container the toolbar has nowhere to appear, which is why it is off unless set.

## The JSON contract

A page is sections of widgets. Every widget carries a `type`, an optional `id`,
backend controlled `layout` chrome, its `data` payload, declarative `actions`
and opaque `tracking`.

```jsonc
{
  "page": {
    "id": "home",
    "sections": [
      {
        "layout": { "arrangement": "vertical", "item_spacing": 8 },
        "widgets": [
          {
            "type": "image_text_card",
            "layout": { "margin": { "left": 16, "right": 16 }, "corner_radius": 12,
                        "background": { "hex": "#F8F8F8", "dark_hex": "#1C1C1E" } },
            "data": { "title": "Walden" },
            "actions": { "tap": { "type": "open_bottom_sheet", "sheet": { "...": "..." } } }
          }
        ]
      }
    ]
  }
}
```

See [SCHEMA.md](SCHEMA.md) for the full contract with copy ready examples, and
[ADDING_A_WIDGET.md](ADDING_A_WIDGET.md) for the three step recipe to add your own
widget.

## What you get

- **Open widget registry.** One call connects the backend `type` string, its payload
  model and its SwiftUI view. Adding a widget never touches framework code.
- **Backend controlled chrome.** Margins, padding, corner radii, backgrounds,
  gradients, borders, shadows and widths come from the JSON and are applied by one
  layout modifier, so widgets never style their own containers.
- **Layout that follows the container.** Two panes, capped columns and grids that
  add columns as they widen, decided on the width the page really gets: a phone,
  an iPad window, or either side of a fold. Old payloads are untouched.
- **Pages survive bad payloads.** Unknown types and malformed payloads are contained,
  bad array elements are dropped rather than fatal, and every problem is recorded
  with an exact key path, which the debug console shows.
- **Actions as data.** Taps, long presses and change events carry declarative actions
  (`toast`, `dismiss`, `refresh_page`, `switch_page`, `open_bottom_sheet`, `api`, or
  anything you define) routed through an extensible handler chain. Deeplinks stay
  yours. Filters, segments and tabs inside a page use `switch_page`, which swaps the
  page's content in place; a deeplink is for a new screen.
- **Accessible by default.** A backend declared tap is announced as a button with a
  real activation action, images carry `alt`, and backend font sizes scale with
  Dynamic Type.
- **Impressions as a seam.** Widgets carry an opaque `tracking` object. Implement
  `FlowTrackingSink` and it arrives, dwell debounced, with your schema untouched.

## Modules

| Module | What it holds |
| --- | --- |
| `FlowCore` | The schema: atoms, envelopes, actions, forgiving decode pipeline. Foundation only. |
| `FlowRender` | SwiftUI: registry, page and sheet renderers, layout modifier, atoms, action dispatch, theming, debug console. |
| `FlowWidgets` | Nine starter widgets, each one a worked example. |

## The demo app

`Examples/FlowDemo` is the living catalog, and every clip above was recorded from
it: fixture driven pages for each layout, pagination, sheets and api mutations, the
JSON playground, remote mode for serving JSON from a local http server with no
rebuild, and network simulation for exercising shimmer, error and empty states. The
floating debug console shows decode diagnostics with exact key paths, the action log
and a layout inspector, whose Layout tab shows the container, the split decision
and the fold.

The reading list declares a split and the layouts page a grid with
`min_item_width`, so running the demo on the iPhone Duo simulator, an iPad or an
iPhone in landscape shows the adaptive layout; on an iPhone in portrait both look
as they always did.

## Testing

```
swift test
swiftlint --strict
```

`FlowCore` is UI free and covered by fixture based decode tests; `FlowWidgets` has
its own suite for the starter payloads.

## Contributing

Issues and pull requests are welcome, and you do not need permission to start.
`main` only moves through a reviewed pull request, never a direct push. Bug
reports are easiest with the JSON payload that reproduces the problem: the playground
in the demo app renders anything you paste.

Conventions, the four gates a pull request has to pass, and how to add a widget are
in [CONTRIBUTING.md](CONTRIBUTING.md). Participation is covered by the
[Code of Conduct](CODE_OF_CONDUCT.md). Vulnerabilities go through
[SECURITY.md](SECURITY.md), not a public issue. Changes are listed in
[CHANGELOG.md](CHANGELOG.md).

## Author

Built by [Ayush Mishra](https://www.cognitain.in/ayushmetaverse) at [Cognitain](https://www.cognitain.in).

## License

Flow-UI is free and open source under the MIT license. Use it in commercial apps, fork
it, or build on top of it. There is no paid tier and no license key. See
[LICENSE](LICENSE).
