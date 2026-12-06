# Flow-UI JSON Contract

This is the reference for backend developers. Everything the client renders comes
from these shapes. All keys are snake_case. Every field not marked required is
optional; the client has sensible defaults.

## The envelope

A screen is a **page**. A page holds **sections**. A section holds **widgets**.

```jsonc
{
  "page": {
    "id": "home",                          // required, stable identifier
    "nav": { /* NavModel */ },
    "header": { "sticky": true, "widgets": [ /* widgets */ ] },
    "sections": [ /* sections */ ],
    "footer": { "sticky": true, "widgets": [ /* widgets */ ] },
    "pagination": { "has_more": true, "postback": { /* anything */ } },
    "refresh": { "pull_to_refresh": true }
  }
}
```

- `header` and `footer` are widget strips. `sticky: true` pins them outside the
  scroll area; `false` scrolls them with the content.
- `pagination.postback` is opaque: whatever you send comes back untouched on the
  next page request. Use any cursor shape you like.
- `nav`: `{ "title": TextData, "subtitle": TextData, "bg_color": ColorData,
  "left_button": ButtonData, "right_buttons": [ButtonData] }`.

### Where you see problems

The client never shows an error for a payload it can repair. It drops, renames
or ignores the part it cannot use and records what it did. In a debug build the
debug console lists these records with the key path. A *diagnostic* is a dropped
or renamed element. A *notice* is a value the client ignored or settled on its
own. This file says "reported" for both.

### Width classes (since 1.1)

Layout on wider containers keys off three width classes, measured on the
container the content really gets (the page column, one pane, or a sheet), never
the screen:

| Class | Container width |
| --- | --- |
| `compact` | below 600 points |
| `medium` | 600 up to 840 points |
| `expanded` | 840 points and above |

A height below 480 points is compact. Phones in portrait, a narrow cover display,
one pane of a split page and a half width window are all compact. A fold never
sends a request: one response is laid out on the client for whatever container it
gets, live.

### Page `layout` (since 1.1)

```jsonc
{
  "page": {
    "id": "trip",
    "layout": {
      "max_content_width": 720,            // caps and centers a single column page
      "split": { "from": "expanded", "primary_fraction": 0.6 }
    },
    "sections": [
      { "id": "sec_itinerary", "pane": "primary", "widgets": [] },
      { "id": "sec_trip_notes", "pane": "secondary", "widgets": [] }
    ]
  }
}
```

- `max_content_width` caps a single column page at this many points and centers
  it. Backgrounds stay edge to edge; only the content narrows.
- `split` shows the page as two panes from the width class in `from` on.
  `from` is `"medium"` or `"expanded"` (the default). `primary_fraction` is the
  share of the width the primary pane takes, 0.5 by default, clamped to 0.25 to
  0.75. Where a fold divides the container, the panes are the two sides of the
  fold and the fraction is ignored. A `split` that is not fully understood is
  ignored whole, never applied in part.

A page splits only when all of these hold; otherwise it is one column with every
section in document order:

1. The page declares `layout.split`.
2. The page does not paginate (it has no `pagination`).
3. Both panes hold at least one section.
4. The text size is not one of the five larger Accessibility text sizes in iOS
   Settings.
5. The container reaches the class in `from`.
6. The container height is not compact.
7. Each pane would be at least 320 points wide.

A split page with `pagination` stays one column and the client records a
`split_refused` notice (see "Where you see problems"). The split stays in
the decoded page.

Each section names its pane with `pane`: `"primary"` (the default) or
`"secondary"`. An unknown value is `primary`. Each pane scrolls on its own and is
a compact container, so the sections inside it lay out as they do on a phone.
The pattern is main content with a supporting pane, not list and detail: on a
phone both panes are stacked, so a tap in one must not depend on the other being
visible.

## Sections

```jsonc
{
  "id": "sec_up_next",                     // recommended for stable identity
  "layout": {
    "arrangement": "vertical",             // "vertical" | "carousel" | "grid"
    "columns": 2,                          // grid only
    "item_spacing": 8,                     // points between widgets
    "insets": { "top": 12, "left": 16, "right": 16, "bottom": 0 }
  },
  "header": { /* one widget, pins while the section scrolls under it */ },
  "widgets": [ /* widgets */ ]
}
```

Unknown `arrangement` strings fall back to `vertical`, so you can introduce new
arrangements without breaking old clients.

### Grid columns that follow the width (since 1.1)

```jsonc
"layout": { "arrangement": "grid", "columns": 2, "min_item_width": 160, "item_spacing": 12 }
```

`min_item_width` makes a grid show as many columns as fit at that minimum width,
and never fewer than `columns`. The count is `max(columns, floor((width + spacing) /
(min_item_width + spacing)))`. The minimum grows only at the accessibility text
sizes, the five larger sizes under Accessibility in iOS Settings. The example
(`columns` 2, spacing 12, no insets) is 2 columns at 382 points, 3 at 669 points
and 5 at 867 points. A list that
becomes two columns on wider containers needs nothing else: a grid with
`"columns": 1, "min_item_width": 320` is one column on a phone and two from about
650 points. Without `min_item_width` a grid keeps exactly `columns` (2 when
absent) at every width.

## Widgets

```jsonc
{
  "type": "image_text_card",               // required, selects the widget view
  "id": "book_1",                             // recommended, used for state and mutations
  "layout": { /* WidgetLayout, see below */ },
  "data": { /* payload owned by the widget type */ },
  "actions": { "tap": { /* ActionData */ }, "long_press": { }, "change": { } },
  "tracking": { /* opaque, forwarded to the host's analytics */ }
}
```

A widget whose `type` the client does not know is skipped (debug builds show a
labeled placeholder instead). A widget whose `data` fails to decode is likewise
contained. The page always renders.

### About `id`

`id` is optional but you should send one for anything interactive, stateful or
replaceable. When you omit it the client derives one from the widget's position in
the response. That is stable across refreshes of the same payload, which is what
keeps scroll position and in flight images alive, but it moves if you reorder the
page and it cannot be targeted by a mutation.

**Ids must be unique within a page.** A repeat is renamed (`note_row`, then
`note_row#2`) and reported in the debug console as a duplicate id, because duplicate ids
break list rendering and make `replace_widget` ambiguous.

### WidgetLayout, the backend controlled chrome

Applied inside out: padding, background and gradient, corner clipping, border, margin.

```jsonc
{
  "margin":  { "top": 0, "left": 16, "right": 16, "bottom": 12 },   // outside the background
  "padding": { "top": 12, "left": 12, "right": 12, "bottom": 12 },  // inside the background
  "corner_radius": 12,                     // or { "top_left": 12, "top_right": 12, ... }
  "background": { "hex": "#FFFFFF", "dark_hex": "#1C1C1E" },
  "gradient": { "colors": [ { "hex": "#FF512F" }, { "hex": "#DD2476" } ], "angle": 90 },
  "border": { "width": 1, "color": { "hex": "#EAEAEA" }, "dash_width": 5, "dash_gap": 3 },
  "width": "fill"                          // "fill" | "hug" | fraction such as 0.75
}
```

`width` applies in every arrangement. `fill` stretches to the available width,
`hug` takes only what the content needs, and a fraction takes that share of the
container. Fractions inside carousels are what produce peeking cards.

#### `max_width` (since 1.1)

```jsonc
"layout": { "width": "fill", "max_width": 480 }
```

`max_width` caps the widget's width in points after `width` resolves, so a card
that fills a phone does not stretch across a wide container. The cap applies to
the content and its padding; the background and border follow the capped box,
which the arrangement centers in the width it offers.

#### `shadow` (since 1.1)

```jsonc
"layout": {
  "corner_radius": 18,
  "shadow": { "color": { "hex": "#0F000000", "dark_hex": "#80000000" }, "radius": 1, "x": 0, "y": 1 }
}
```

`shadow` draws one drop shadow behind the widget's finished chrome, after the
corner clipping, so it follows the rounded shape and is never cut off. Every key
is optional: `color` defaults to black at 12 percent (8 digit hex is alpha first),
`radius` (the blur, in points) to 2, and `x` and `y` (the offset) to 0. A `shadow`
of the wrong type is ignored with a notice and the widget renders without it; a
layout without the key renders exactly as before.

## Atoms

These small shapes appear inside widget payloads everywhere.

| Atom | Shape | Notes |
| --- | --- | --- |
| TextData | `"Hello"` or `{ "text": "Hello", "font": FontData, "color": ColorData, "alignment": "leading\|center\|trailing", "max_lines": 2, "is_markdown": true }` | Bare string shorthand accepted |
| ColorData | `"#4F8CFF"` or `{ "hex": "#4F8CFF", "dark_hex": "#FF6B6B", "token": "surface.primary", "alpha": 0.8 }` | `token` wins when the host has a design system; 8 digit hex is alpha first |
| FontData | `{ "size": 16, "weight": "semibold", "token": "title.large" }` | Weights: regular, medium, semibold, bold, heavy, light |
| ImageData | `"https://..."` or `{ "url": "https://...", "aspect_ratio": 2.2, "scale_mode": "fill\|fit", "corner_radius": 12, "placeholder_color": ColorData, "shimmer": true, "alt": "A paperback on a desk" }` | `aspect_ratio` reserves the shape before loading. `alt` is read by VoiceOver; an image without one is treated as decorative and hidden |
| IconData | `"star.fill"` or `{ "symbol": "star.fill", "size": 14, "color": ColorData, "action": ActionData }` | SF Symbol names |
| ButtonData | `{ "title": TextData, "style": "solid\|outline\|plain", "bg_color": ColorData, "corner_radius": 12, "icon": IconData, "full_width": true, "disabled": false, "action": ActionData }` | |
| TagData | `{ "text": TextData, "bg_color": ColorData, "border_color": ColorData, "corner_radius": 6, "icon": IconData, "action": ActionData }` | |
| SeparatorData | `{ "style": "line\|dashed\|space", "color": ColorData, "thickness": 1, "insets": Insets }` | |
| Insets | `{ "top": 0, "left": 0, "right": 0, "bottom": 0 }` | Send only the sides you need |

## Actions

An action is `{ "type": "...", ...anything }`. The whole object reaches the
handler for that type, so each type defines its own extra keys.

Built in types:

```jsonc
{ "type": "toast", "message": "Saved", "duration": 2.5 }  // VoiceOver announces the message
{ "type": "dismiss" }
{ "type": "refresh_page" }
{ "type": "switch_page", "page_id": "reading_unread" }  // since 1.1
{ "type": "open_bottom_sheet", "sheet": { /* SheetModel, see below */ } }
{ "type": "api", /* any keys you need, echoed to your endpoint */ }
```

Anything else (`deeplink` included) is handled by the host app, which registers
its own handlers. Send whatever contract you agree on.

### Switching a page in place (since 1.1)

**Use `switch_page` for filters, segments and tabs inside a page. Use a deeplink
for a new screen.**

`switch_page` loads `page_id` into the page that holds the tapped widget and
shows it in place of the current content. The screen stays the same: no new
screen is pushed, no back button appears, and nothing else in the app's
navigation changes. Each variant is a complete page of its own, so a filter
needs no special endpoint: the client requests `page_id` exactly as it requests
any page.

A reading list with three filter pills, one page per filter:

```jsonc
// reading_all, reading_unread and reading_finished each send this shape;
// only the pill colors and the rows differ.
{
  "page": {
    "id": "reading_unread",
    "header": {
      "sticky": true,
      "widgets": [
        {
          "type": "tag_rail",
          "id": "reading_filters",
          "data": {
            "tags": [
              { "text": "All", "action": { "type": "switch_page", "page_id": "reading_all" } },
              { "text": { "text": "Unread", "color": "#FFFFFF" }, "bg_color": "#4F8CFF",
                "action": { "type": "switch_page", "page_id": "reading_unread" } },
              { "text": "Finished", "action": { "type": "switch_page", "page_id": "reading_finished" } }
            ]
          }
        }
      ]
    },
    "sections": [
      { "id": "sec_books", "widgets": [ /* the unread books */ ] }
    ],
    "refresh": { "pull_to_refresh": true }
  }
}
```

What the client does:

- The current content stays on screen until the new page arrives. A small
  indicator floats over the content while it loads; nothing moves.
- If the request fails, the current page stays and a short toast says the view
  could not be loaded. A healthy page is never replaced by the error view.
- A newer switch, refresh or retry cancels an older switch still in flight, so
  the last pill tapped wins.
- After a switch, pull to refresh, retry, pagination and `api` actions request
  the new `page_id`.
- Widget state (stepper counts, expanded rows, drafts) is cleared when the new
  page lands, the same reset a refresh performs.
- The selected pill comes from the new page. Mark it in each variant (for
  example with its colors), so the server stays the source of truth.
- Sections and widgets the new page repeats by `id` keep their identity. Send
  the same `id` for the pill row in every variant and keep the same sections
  above the list, and the row stays exactly where it is, horizontal scroll
  included. The vertical scroll returns to the top.

A `switch_page` sent from a widget inside the page's own presented sheet, such
as a filter sheet that lists the same variants as the pills, closes that sheet
once the new page has landed. If the request fails, the sheet stays open and the
toast shows over it, so the person can pick again. A sheet closed and opened again
while the request was in flight is a new presentation and stays open.

An action without a usable `page_id` (missing, empty or not a string) does
nothing; debug builds may log it.

A client older than 1.1 does nothing at all when a `switch_page` widget is
tapped, because a client ignores action types it does not know. Send
`switch_page` only to clients that list it in `action_types` of their client
description (the `Flow-Action-Types` header when the host forwards
`headerFields`), and send a deeplink to the others.

### The api action and mutations

An `api` action sends its full object to the backend, which answers with page
mutations. This is how a tap updates one widget in place with no reload:

```jsonc
// response to an api action
{
  "mutations": [
    { "kind": "replace_widget", "id": "book_1", "widget": { /* full widget */ } },
    { "kind": "remove_widget", "id": "book_2" },
    { "kind": "append_sections", "sections": [ /* sections */ ] },
    { "kind": "prepend_sections", "sections": [ /* sections */ ] },
    { "kind": "replace_page", "page": { /* full page */ } }
  ],
  "toast": { "message": "Added to favorites" }
}
```

The mutations describe the content the action was fired from. If a load, a pull
to refresh or a `switch_page` has put other content on screen by the time the
response arrives, the client skips them (debug builds may log it) and still
shows the response's `toast`, since the action itself did happen.

## Bottom sheets

Same widgets, different chrome. The header and footer stay fixed while sections scroll.

```jsonc
{
  "sheet": {
    "id": "confirm",
    "config": {
      "detents": ["medium", "large", 0.4],   // named detents or height fractions
      "grabber": true,
      "dismissible": true,
      "corner_radius": 24
    },
    "header": { "widgets": [ /* widgets */ ] },
    "sections": [ /* sections */ ],
    "footer": { "widgets": [ /* widgets */ ] }
  }
}
```

Inline sheets ride inside an `open_bottom_sheet` action under the `sheet` key.

## Starter widget payloads

The `data` object for each widget in the FlowWidgets library:

```jsonc
// title_block
{ "title": TextData, "subtitle": TextData }

// image_text_card
{ "image": ImageData, "title": TextData, "subtitle": TextData,
  "tags": [TagData], "trailing_icon": IconData }

// separator: the data object IS a SeparatorData
{ "style": "dashed", "insets": { "left": 16, "right": 16 } }

// button_row
{ "buttons": [ButtonData] }

// tag_rail
{ "tags": [TagData] }

// banner
{ "image": ImageData, "title": TextData, "subtitle": TextData }

// stepper_row (count changes fire the widget's "change" action)
{ "title": TextData, "subtitle": TextData, "min": 0, "max": 10, "initial": 1 }

// accordion (items are full widgets, any registered type nests)
{ "header": TextData, "initially_expanded": false, "items": [ /* widgets */ ] }

// thread (since 1.1; the root and every reply are full widgets)
{ "root": { /* widget */ }, "replies": [ ThreadReply ], "connector": ThreadConnector,
  "divider": SeparatorData, "collapsible": false, "initially_collapsed": false,
  "replies_padding": EdgeInsetsData,
  "chevron_color": ColorData, "collapse_after": 3, "more_title": "Show {count} more",
  "level_hint": "Reply, level {level}" }
```

### `thread`

A root widget with replies under it, each level indented and joined to its parent
by a vertical line with an elbow to every reply: an account group under its sign
in address, or a comment with replies to replies.

```jsonc
{
  "type": "thread",
  "id": "reading_group",
  "layout": {                                   // the card: the envelope, as on any widget
    "padding": { "bottom": 8 },
    "background": { "hex": "#FFFFFF", "dark_hex": "#1C1C1E" },
    "corner_radius": 18,
    "border": { "width": 1, "color": { "hex": "#E5E5EA", "dark_hex": "#2E2E32" } }
  },
  "data": {
    "root": { "type": "title_block", "id": "q", "data": { "title": "Is Walden a memoir?" } },
    "replies": [
      { "widget": { "type": "title_block", "id": "r1", "data": { "title": "More of an argument" } },
        "connector": { "line_offset": 16 },     // optional: geometry of the lines under this reply
        "replies": [ { "widget": { "type": "title_block", "id": "r1a", "data": { "title": "Both" } } } ] }
    ],
    "connector": {
      "color": { "hex": "#D1D1D6", "dark_hex": "#48484D" },
      "width": 2,            // stroke, default 1
      "indent": 36,          // a parent's replies start this much further in, default 28
      "line_offset": 20,     // x of a parent's line from the parent's leading edge, default 20
      "line_start": 20,      // the line starts this far below the parent's anchor, default 0
      "elbow_end": 0,        // an elbow stops this far inside the child, default 0
      "elbow_radius": 11,    // corner radius on the stroke's center line, 0 is square, default 8
      "row_anchor": "center",// "center" or "top", where an elbow meets a row, default "center"
      "anchor_offset": 0     // moves each anchor down, default 0
    },
    "divider": { "thickness": 0.5, "insets": { "left": 56 } },
    "collapsible": true,
    "initially_collapsed": false,
    "replies_padding": { "bottom": 8 }, // space around the replies that closes with them
    "chevron_color": { "hex": "#6E6E73", "dark_hex": "#98989D" },
    "collapse_after": 3,
    "more_title": "Show {count} more replies",
    "level_hint": "Reply, level {level}"
  }
}
```

- `root` is required and must be a widget the client renders. A thread without a
  root, or whose root is unknown or malformed, is malformed itself and contained
  like any other malformed widget. Every other key is optional and decoded
  leniently: a missing key or a value of the wrong shape takes its default.
- A reply is `{ "widget": { /* widget */ }, "replies": [ ], "connector": { } }`.
  Reply lists are lossy: a reply that fails to decode is dropped and its siblings
  stay. Replies go four levels deep below the root, counting the replies of a
  thread nested as a reply from the level it sits at; deeper ones are dropped and
  reported in the debug console as a dropped element.
- `connector` keys fall back to their defaults one by one. A reply's own
  `connector` may set `indent`, `line_offset`, `line_start`, `elbow_end` and
  `elbow_radius` for the lines that hang from it (its replies inherit them), for a
  level whose avatar differs in size. Color, width and the anchor stay the thread's.
- The line of a parent runs from `line_start` below its anchor (never below its
  first reply's elbow) to the elbow of its last visible reply, never past it.
  Lines are measured from the rows after layout, so they follow any row height and
  text size, and they mirror in right to left layouts.
- `collapsible` makes every row with replies open and close them like an
  `accordion`, with a chevron at its trailing edge (in a 44 point strip the thread
  adds to the row's trailing padding; the strip and the chevron grow with the
  user's text size) that points forward when closed and down when open. With
  Reduce Motion on, rows open and close without the spring. The root is the
  toggle as a whole and its own `tap` action is ignored, so a root that draws its own chevron should turn it off. A reply keeps
  its own actions: without a `tap` it toggles as a whole, with one only its chevron
  toggles. A closed row has no line under it. `initially_collapsed` closes the root
  at first; replies with replies start open. `replies_padding` (`top` and
  `bottom`) is space above and below the root's replies that closes with them, so
  a closed card ends at its root.
- `collapse_after` shows that many replies under each row and a row that reveals
  the rest; VoiceOver moves to the first revealed reply. That row reads
  `more_title` with `{count}` replaced, or without one a localized "Show 3 more"
  whose plural form follows the user's language.
- What is open, closed or revealed is kept in the page's widget state under the
  thread's `id` and each row's path of widget ids, so send a stable `id`; a pull
  to refresh clears it like all widget state.
- Reply ids are not visited by the page's id pass, so they are not renamed or
  reported when they repeat. Rows are told apart by their path, and each row's
  widget keeps its widget state (a stepper's count, an accordion's open state)
  under the thread's `id` and that path, so a reply id that repeats in another
  thread or elsewhere in the page does not share state. Actions still carry the
  id the backend sent. `replace_widget` and
  `remove_widget` cannot reach a reply: target the thread itself and send it
  whole.
- Spacing lives at four levels. The section's `insets` and `item_spacing` place the
  thread among its siblings. The thread's envelope `layout` is its card (margin,
  padding, background, corners, border, shadow, `max_width`). `data.connector` is
  the geometry only a thread has. Each row's own envelope `layout` is that row's
  padding and background.
- VoiceOver reads each reply inside a container named by `level_hint` (`{level}` is
  1 for a direct reply). The lines are decorative and hidden from VoiceOver.
- A client older than `thread` renders nothing for it. Send it only to clients
  that list `thread` in their `widget_types`.

## Tracking

Every widget can carry an opaque `tracking` object. The client never reads it. It
is handed to the host's `FlowTrackingSink` once the widget has held the screen long
enough to count as seen, so your event schema stays yours:

```jsonc
{
  "type": "image_text_card",
  "id": "book_1",
  "tracking": { "impression_id": "imp_1", "surface": "reading_list", "slot": 3 },
  "data": { "title": "Walden" }
}
```

Hosts that install no sink discard impressions.

## Accessibility

Two things the backend controls:

- **`alt` on images.** Anything carrying meaning needs one. Images without `alt`
  are hidden from VoiceOver as decorative, which is right for backdrops and wrong
  for photos that carry meaning.
- **`actions.tap`.** A widget with a tap action is automatically announced as a
  button with an activation action. You get this for free by declaring the action
  rather than by any extra field.

Backend `font.size` values scale with the user's text size setting.

## Compatibility rules

1. New widget types can ship any time; old clients skip them cleanly.
2. New optional fields on existing payloads are always safe.
3. Never repurpose an existing key's meaning; add a new key instead.
4. Keep `id` stable across responses for widgets that mutate or hold state, and
   unique within a page.
5. A malformed element inside a payload array is dropped, not fatal. One bad
   button does not empty a `button_row`.

## Rendering notes (since 1.1)

- Pages and sheets measure the container they get and lay out against it. A host
  widget can read that container through `@Environment(\.flowLayoutContext)`: its
  size, width class and pane.
- Where the system reserves a strip at the side of the screen, the page, the nav
  bar and the widgets of a bar (page header and footer, sheet header and footer)
  run their backgrounds under it, so no empty column shows beside them. Content
  stays inside the safe area, and a widget with a margin or rounded corners keeps
  its own shape. A phone in portrait has no side strip, so nothing changes there.
- A host whose backend does not send `max_content_width` yet can give every page
  that lacks it a capped, centered column with `.flowMaxContentWidth(720)` on the
  page view. It is off unless set, and a page's own value wins.

## Compatibility (since 1.1)

Every 1.1 key is optional and additive. A client older than 1.1 ignores all of
them and shows the base page: one column, sections in document order, grids at
`columns`. A 1.1 client decodes the new keys leniently: a value of the wrong type
is ignored and recorded as a notice, so a new key can never make a page render
less than it would without it. The keys that shipped in 1.0 keep their exact
strictness.

What a 1.0 client does with newer JSON:

| Safe | Result on a 1.0 client |
| --- | --- |
| An unknown key in a page, section, section layout, widget, widget layout, sheet or sheet config | Ignored |
| An unknown `arrangement` string | Rendered as `vertical`; widget `width` fractions still apply |
| An unknown widget `type` | Skipped; safe when the page still reads well without it |
| An action `type` the client does not know, such as `switch_page` | The tap does nothing; check `action_types` first |

| Never send | Result on a 1.0 client |
| --- | --- |
| A new value or a new shape for a widget's `layout.width` | The widget is dropped; as a section header, the whole section is dropped |
| A value that is not an action object inside `actions` | The widget is dropped |
| A wider type for `columns`, `arrangement`, `item_spacing` or `insets` | The section is dropped |
| A wrong type in `nav`, `pagination` or `refresh` | The whole page fails |
| An unknown mutation `kind` | That mutation is dropped and its siblings applied: a partial update |

Authoring rules for pages that use the 1.1 keys:

- The base must read well alone, in document order. That is what every older
  client shows.
- Send an explicit `id` for every section and every stateful widget on a page
  that splits, paginates or receives mutations. Positional ids change when a page
  is replaced by a mutation, which orphans stored widget state.
- A page that splits does not paginate. If it declares both, it stays one column
  and a `split_refused` notice is recorded.
- Prefer `min_item_width` to changing `arrangement` between responses. A column
  count change keeps every row alive; an arrangement change rebuilds the rows,
  which drops keyboard focus, reloads images and fires impressions again. Never
  change the arrangement of a section that holds a text field.
- Never put a new value in `width`, `columns` or `actions`.

Section ids follow the same rule as widget ids: a repeat within a page is renamed
(`sec_notes`, then `sec_notes#2`) and reported as a notice in the debug console. A rename never takes
an id the backend sent for another section of the page, so `[s, s, s#2]` becomes
`[s, s#3, s#2]`. When a paginated response is merged, the sections already on
screen keep their ids and only the incoming ones are renamed. A widget
rename takes the next suffix even when a later widget was sent with that id, and
that widget is renamed in turn, so send unique widget ids.
