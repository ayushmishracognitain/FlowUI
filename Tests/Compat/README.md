# Old client, new payload

This folder proves that an app still on Flow-UI 1.0.0 handles the JSON this version
of the contract describes.

`run.sh` extracts the `1.0.0` tag into a temporary folder with `git archive`, adds
`OldClientDecodeTests.swift` to that copy's `FlowWidgetsTests` target and runs it.
The test decodes every JSON fixture of the current checkout with the 1.0.0 decoder
and the 1.0.0 starter widgets:

- `Examples/FlowDemo/FlowDemo/Fixtures/*.json`
- `Tests/FlowCoreTests/Fixtures/*.json`
- `Tests/Compat/Fixtures/*.json`, small pages that use every key added after 1.0
  (`min_item_width`, `max_width`, `shadow`, page `layout` with `max_content_width`
  and `split`, section `pane`, the `thread` widget and the `switch_page` action)

It fails when a fixture throws, when a section or widget slot is lost, or when the
decoder reports anything (an unknown or malformed widget, a dropped element, a
repeated id) that the `expectations` table in the test does not declare. Sheets
inlined in `open_bottom_sheet` actions are decoded too. A fixture missing from the
table must decode with no diagnostics at all.

The test file sits outside every SwiftPM target, so it never builds with the
current package. Run it from the repository root:

```sh
Tests/Compat/run.sh 1.0.0
```

CI runs the same script in the `old-client` job.
