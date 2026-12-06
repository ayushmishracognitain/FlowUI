# Contributing to Flow-UI

Flow-UI is free and open source under the MIT license, and contributions are welcome.
You do not need permission to start. You do need a pull request: `main` is protected
and nobody pushes commits onto it directly.

Thanks for taking the time. This file covers what the project expects so a pull request
lands without a round of avoidable review comments. The conventions below are firm, but
they are about the code, never about you. Participation is covered by the
[Code of Conduct](CODE_OF_CONDUCT.md).

## How a change reaches main

1. Open an issue for anything that changes the JSON contract or public API. Small
   fixes can go straight to a pull request.
2. Fork the repository (or push a feature branch if you already have write access).
   Do not commit on `main`.
3. Open a pull request against `main`. CI has to be green: build, tests and an iOS
   build on the oldest supported Xcode (16.4) and the newest (27.2), no breaking
   API change since 1.0.0, the 1.0.0 client decoding every fixture, SwiftLint, and
   the style gate.
4. A maintainer reviews and merges. That is the only way code lands on `main`.

Force pushes and branch deletion on `main` are disabled. Release tags are maintainer
only.

## Getting set up

```
git clone https://github.com/ayushmishracognitain/FlowUI.git
cd FlowUI
swift build
swift test
```

Xcode 16 or newer is required: the package builds in the Swift 6 language mode.

The demo app in `Examples/FlowDemo` references the package locally, so it always builds
against your working copy. It is the fastest way to see a change on screen.

## Before you open a pull request

All four of these must pass. CI runs the same set on both toolchains.

```
swift build
swift test
swiftlint --strict
xcodebuild -scheme FlowUI -destination 'generic/platform=iOS Simulator' build
```

A change to the schema or public API also has to pass the two compatibility checks
CI runs on top:

```
swift package diagnose-api-breaking-changes 1.0.0
Tests/Compat/run.sh 1.0.0
```

The first needs Xcode 27 or newer; older API digesters misread the current
package. The second builds the 1.0.0 release and decodes every fixture with it, so
an app that has not updated still gets every section and widget. Layout changes
are worth a look on the iPhone Duo simulator too: folded, half open, open on its
side and upright.

## Conventions

These are not negotiable, because the whole codebase already follows them.

- **Vocabulary is page, section, widget**, in code, comments, keys and docs.
- **No em-dashes anywhere.** Not in Markdown, code comments, doc comments, commit
  messages or the docs site. Use commas, colons, periods or parentheses. The docs site
  build fails on one.
- **Every public API gets a doc comment.** Every widget gets a preview and a JSON example
  in its doc comment.
- **JSON keys are snake_case.** Decoding is hand written `Decodable`, always
  `decodeIfPresent` with a default, arrays through `LossyArray`. No macro dependency.
- **Commit messages** say what the change does in plain English, one logical change each.

## Adding a widget

You almost certainly do not need to change the framework. See
[ADDING_A_WIDGET.md](ADDING_A_WIDGET.md): model the payload, write the view, register it.
Widgets that belong in the starter library go in `Sources/FlowWidgets` with a test in
`Tests/FlowWidgetsTests`.

## Changing the JSON contract

The contract is public API. Additive fields are safe and ship in a minor version.
Anything that changes the meaning of an existing key, or makes a previously valid payload
invalid, is a major version and needs discussion in an issue first.

Update [SCHEMA.md](SCHEMA.md) in the same pull request.

## Accessibility

New views carry their weight:

- Meaningful images take an `alt`.
- Controls you build yourself get a label.
- Backend font sizes go through the theme so they scale with Dynamic Type.

## Reporting a bug

Include the JSON payload that reproduces it. That is usually the whole bug report, and
the Playground in the demo app renders anything you paste, so it is easy to confirm.

## Author

Flow-UI is maintained by [Ayush Mishra](https://www.cognitain.in/ayushmetaverse).
