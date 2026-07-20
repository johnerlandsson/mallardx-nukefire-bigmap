# NukeFire Bigmap — Design

Status: approved
Date: 2026-07-18

## Summary

A Mallard plugin for the MUD NukeFire (`tdome.nukefire.org`). Captures the
plain-text "Bigmap" block that NukeFire prints in response to `map`/`bigmap`
(and automatically after every room look while Bigmap is toggled on) and
renders it as a styled grid in a dedicated panel, alongside a parsed status
bar and an always-visible legend key.

## Why not GMCP

Checked every GMCP package NukeFire advertises in a real session
(`/home/john/.local/share/net.mallard.app/logs/nukefire-2/2026-07-16.mallardlog`):
`Core.Hello`, `Char.GPS`, `Char.MaxStats`, `Char.Status`, `Char.Vitals`,
`Comm.Channel`, `Comm.Channel.List`, `Room.Info`. There is no `Client.Map` or
equivalent — Bigmap is plain ANSI text sent as ordinary output, not a
structured GMCP payload (unlike Discworld's `room.map`, which the sibling
Cowtography plugin consumes directly). This plugin must instead parse the
block out of the incoming text stream with `mud.trigger`.

The raw log capture also shows no ANSI color escapes on the grid lines, so
there is no server-side coloring to mirror. The panel applies its own
coloring by glyph role, keyed off the documented legend.

## Block shape (confirmed from session logs)

```
[ BIGMAP ]  Zone: 30  Room: 3010  Vert: --  Memory: OFF  Legend: ON
Route: destination  Target: The Radwarren.  Distance: 6 steps
@ you  ■ room  * gps  X dest  - gps-line  ^v no-link-back  :/= closed  ! locked

                         ■
                         |
                     * - * - ■ - ■
                         ...
                         ■

```

- Header: `[ BIGMAP ]  Zone: N  Room: N  Vert: <UD|U|D|-->  Memory: ON|OFF  Legend: ON|OFF`.
  `Vert` is `--` when there's no up/down exit, else some combination of `U`/`D`.
- `Route:` line, always present, one of two observed shapes:
  - `Route: No GPS destination, anchor, or rally route is active.`
  - `Route: destination  Target: <name>  Distance: N step(s)` (also expected,
    per the GPS help text: `anchor`/`rally` in place of `destination` —
    parsed generically as `Route: (\S+)  Target: (.+)  Distance: (\d+) steps?`
    with a raw-text fallback if it doesn't match either known shape).
- Legend line (`@ you  ■ room  ...`), present only when the header said
  `Legend: ON`.
- A blank (zero-length) line, then the grid.
- Grid rows: variable count/width depending on zone size. Confirmed from the
  raw log that grid rows are space-padded to a common width (never
  zero-length), while the separators before/after the grid are genuinely
  empty lines — this distinction is what makes an unambiguous terminator
  possible.
- A blank (zero-length) line ends the block.

Only `Legend: ON`, `Memory: OFF` have been observed in the captured session;
`Legend: OFF` and `Memory: ON` are documented client toggles (`map legend
off`, `map memory on`) so the parser must not hard-require the legend line
or a particular memory value.

## Capture: why not a chain trigger

Mallard's chain triggers (`mud.trigger({pat1, pat2, ...}, fn, {within_lines=N})`)
match a *fixed*-length sequence of patterns. The grid's row count varies by
zone, so a chain trigger can't express "N rows, N unknown in advance,
terminated by a blank line." There is also no raw per-line hook (`mud.trigger`
is the only way to observe incoming lines) and no built-in "capture until
delimiter" primitive.

Instead, `src/main.lua` runs a small state machine driven by ordinary
single-line triggers, each guarded by current state so it only acts in its
expected slot:

1. Header trigger (`^\[ BIGMAP \]  Zone: (\d+)  Room: (\d+)  Vert: (\S*)  Memory: (ON|OFF)  Legend: (ON|OFF)$`)
   — always resets the buffer and captured fields, moves state to `route`.
   Reappearing mid-capture (e.g. a second bigmap render arrives before the
   first finished, or the two got interleaved) always resets rather than
   erroring, so the parser self-heals instead of getting stuck.
2. Route trigger (`^Route: `) — only acts when state is `route`; parses the
   line, moves state to `legend` if the header said `Legend: ON`, else to
   `blank`.
3. Legend trigger (literal `^@ you  `) — only acts when state is `legend`;
   consumes the line (its content isn't used — the panel draws its own
   legend key), moves state to `blank`.
4. Blank trigger (`^$`) — when state is `blank`, starts grid capture (state
   → `capturing_grid`, rows reset). When state is `capturing_grid`, ends it:
   finalizes the payload and posts it to the panel, state → `idle`.
5. Row trigger (`^.+$`, i.e. at least one character) — only appends to `rows`
   when state is `capturing_grid`. Requiring one-or-more characters means it
   never matches the zero-length blank separators, so there's no ordering
   dependency between this trigger and the blank trigger on the same line.

`src/bigmap_parser.lua` holds this state machine as pure Lua (no `mud.*`/
`storage.*` calls), taking one line at a time and returning either `nil`
(still accumulating) or a completed block table
`{zone, room, vert, memory, legend, route, rows}`. `src/main.lua` wires the
five triggers above to it and owns the actual `mud.trigger`/`panel:post`
calls, keeping the parsing logic unit-testable without a running host.

## Gagging the raw block

Panel API constraint checked directly in `src-tauri/src/plugins/lua_api/panel.rs`
and `panel_framework.lua`: there is no "panel is visible" signal exposed to
Lua, only a one-time `ready` message when the iframe mounts (docked panels
stay mounted even when the dock is collapsed, so `ready` doesn't track
show/hide toggling). Since the panel is this plugin's only reason to exist,
gagging can't be conditioned on live visibility — it's conditioned on a
setting instead:

- `gag_raw_output` (bool, default `true`) — when on, every trigger above
  calls `m:gag()` on its line while it's part of an in-progress or completed
  bigmap block, hiding the whole raw block from main output since it's now
  rendered in the panel. Turning it off leaves main output untouched (the
  panel becomes a pure mirror) — useful since Bigmap can also just be
  toggled off entirely in-game with the `bigmap` command.

## Panel (`ui/bigmap.html`, `.css`, `.js`)

- **Status bar**: Zone / Room / Vert / Memory / Legend (from the header) plus
  Route target/distance (from the parsed route), not the raw text.
- **Grid**: each row's characters (`@ ■ * X - | ^ v : / = !`, plus space)
  wrapped per-glyph and colored by role via a fixed legend map (player,
  room, gps-path, destination, doors/locked, connectors). This is the
  plugin's own styling — there's no server-side color to preserve.
- **Legend key strip**: always rendered by the panel itself, independent of
  the game's `Legend: ON/OFF`, so the key isn't lost when the in-game legend
  is toggled off.
- **Zoom**: mouse wheel over the grid area steps a font-size CSS variable up
  or down (clamped to a sane min/max), `preventDefault()`-ing the wheel event
  so it doesn't also zoom the page. On change, posts `save_zoom` to Lua;
  `main.lua` persists via `storage.set('zoom', size)`. On the panel's `ready`
  message, `main.lua` reads `storage.get('zoom')` and posts `zoom_data` back
  so the size survives panel reopen/reload — same pattern Cowtography uses
  for its own panel zoom.
- Last completed block is cached in `main.lua` and replayed to the panel on
  `ready`, so reopening/reloading the panel mid-session doesn't lose the
  current map until the next bigmap render.

## Non-goals

- No pathfinding, click-to-route, or room database — Bigmap's text exposes
  only a numeric `Room:`/`Zone:` and the visible grid, no navigable room
  graph the way Cowtography's Discworld room database provides.
- No coordinate-based redraw (SVG/canvas map widget) — the grid reuses
  NukeFire's own ASCII/box-drawing glyphs, just styled, rather than
  reconstructing geometry.
- No `map memory`/`map legend` control from the plugin itself in v1 (no
  `sends` permission) — those stay in-game commands. A settings-panel button
  that sends them is a plausible future addition, not in scope now.

## Manifest (`plugin.toml`)

```toml
id = "se.broaty.nukefire-bigmap"
name = "NukeFire Bigmap"
version = "0.1.0"
description = "A panel that renders NukeFire's Bigmap ASCII output as a styled grid."
language = "lua"
entry = "src/main.lua"
mallard_api_version = "1.0"
minimum_app_version = "0.10.0"
authors = ["John"]
license = "MIT"

[worlds]
match = ["tdome.nukefire.org:*"]

[panels.bigmap]
title              = "Bigmap"
entry              = "ui/bigmap.html"
default_dock       = "right"
default_dock_after = "output"
default_size       = { width = 420, height = 420 }

[settings.gag_raw_output]
type    = "bool"
default = true
label   = "Hide raw Bigmap text in main output"
description = "When on, the ASCII Bigmap block is suppressed from main output since it's shown in the Bigmap panel instead. Turn off to see both."
```

`id`/`authors`/world-match/`minimum_app_version` pattern match the sibling
`se.broaty.nukefire-chat` and `se.broaty.nukefire-misc` plugins already
installed for this MUD. No `gmcp_access`, `sends`, or `network` permission
needed.

## Testing

- `tests/bigmap_parser_test.lua` — the state machine against real block
  captures pulled from the session logs (legend-on with and without an
  active route, a block interrupted by a second header, near-miss lines that
  shouldn't be mistaken for the terminator).
- No host-dependent tests planned for `main.lua`/the panel JS in v1 (matches
  the sibling plugins' scope — `main.lua` is a thin wiring layer over the
  tested parser).

## Known limitations (v1)

- `Legend: OFF` and `Memory: ON` header combinations are handled per the
  documented state machine (legend line skipped when off) but have not been
  observed firsthand in a captured session — only `Legend: ON`/`Memory: OFF`
  appear in the logs used for this design. Revisit if a real capture surfaces
  a shape the parser doesn't expect.
- `Route: anchor`/`Route: rally` are parsed by the same generic pattern as
  `Route: destination` but, like the above, are unconfirmed in captured
  data — only `destination` has been observed.
- Inside the DCC dungeon, NukeFire's help text says Bigmap "collapses into
  static for mortal players" — unverified what that output looks like; if
  it doesn't match the normal block shape, it will simply pass through
  unparsed (and ungagged) rather than break the state machine, since the
  header trigger is the only entry point into capture.

## Addendum: NukeFire format change (v2 block shape, same day)

During live verification (Task 6) the same day this spec was approved,
NukeFire changed Bigmap's output format server-side — confirmed from the
session log (`/home/john/.local/share/net.mallard.app/logs/nukefire-2/2026-07-18.log`):
the v1 shape above is the last format seen at `08:14:50`; the new shape
below is first seen at `09:46:41`, and is what NukeFire has sent ever since,
in every zone (not a dungeon-specific variant — confirmed identical in both
the overworld and a cavern zone). This addendum supersedes the "Block shape"
and "Capture" sections above; the v1 shape is no longer produced by the game
and this plugin drops support for it (per instruction: redesign for the new
format, don't maintain both).

### v2 block shape

```
[ BIGMAP ] Tek Angeles
Zone: 30  Room: 3010  Vertical: —  Memory: OFF
GPS: destination  Target: Igor's Weapons, Tek
Next: ↓ south  Distance: 4 steps
@ you  ■ room  ▣ route  ◆ target  → next  ═║ route-line  ↑↓←→ one-way  ┄┆ closed  × locked

                                         ■
                                         ...
                                         ■

```

Line-by-line, compared to v1:

- **Header**: `[ BIGMAP ] <area name>` — single space after `]` (v1 had two),
  no Zone/Room/Vert/Memory/Legend fields on this line at all (v1 had all
  five). `<area name>` is free text (e.g. `Tek Angeles`, `Cavern's of the
  Pale Man`).
- **Fields line** (new — v1 had none of this on a separate line): `Zone: N
  Room: N  Vertical: <sym>  Memory: ON|OFF`. `Vertical:` replaces `Vert:`;
  the no-exit symbol is now the em dash `—` (U+2014) instead of `--`, and
  observed up/down symbols are arrows (`↑↓`) instead of letters (`UD`) — the
  field is still free-form non-whitespace text, so this doesn't change the
  capture pattern shape, only the literal values. **No `Legend:` field
  anywhere** — v2 has no per-header signal for whether the legend line is
  present, unlike v1. Whether `map legend off` still suppresses this line in
  v2 is unconfirmed (not observed in captured data); the design below
  doesn't need to know, since it detects the legend line's presence
  positionally instead of via a flag (see State machine below).
- **GPS line**: replaces `Route:`. Two shapes observed: `GPS: inactive`, or
  `GPS: destination  Target: <name>` (no distance on this line anymore,
  unlike v1's `Route: destination  Target: ...  Distance: N steps`).
  `anchor`/`rally` in place of `destination` are plausible (same as v1) but
  unconfirmed.
- **Next line** (new — only present when GPS is active): `Next: <dir-glyph>
  <dir-word>  Distance: N steps`, e.g. `Next: ↓ south  Distance: 4 steps`.
  This is where the distance moved to. Absent when `GPS: inactive`.
- **Legend line**: same stable prefix (`@ you  `) as v1, so the existing
  prefix-match approach still works unchanged. Content changed: `▣ route`
  (was `* gps`), `◆ target` (was `X dest`), new `→ next` entry (no v1
  equivalent — pairs with the new Next line), `═║ route-line` (was `-`,
  now two glyphs for horizontal/vertical), `↑↓←→ one-way` (was `^v`, now
  four directional glyphs), `┄┆ closed` (was `:/=`), `× locked` (was `!`).
  Observed as a single line when the terminal is wide enough; also observed
  **word-wrapped onto two lines** in a narrower capture (the line is longer
  than v1's, so it's more wrap-prone). Wrapping is an accepted known
  limitation (below), not handled by this addendum.
- **Grid rows / blank terminators**: unchanged in kind from v1 — space-padded
  non-empty rows, bounded by genuinely empty lines. One captured block ended
  with two blank lines in a row (harmless under the existing state machine:
  the first blank closes the grid, the second is evaluated from `idle` and
  is correctly a no-op, same as any other blank line in ordinary output).

### State machine changes

Same overall shape (header arms capture; a sequence of field lines advance
through states; grid rows accumulate between a starting and ending blank),
with these changes to `src/bigmap_parser.lua`'s states and transitions:

1. **Header** (`on_header`) now takes just `zone_name` (the header's only
   payload) and unconditionally moves to a new `fields` state (previously
   went straight to `route`, since v1's header line carried the
   Zone/Room/Vert/Memory/Legend data itself).
2. **New `fields` state**: `on_fields(zone, room, vertical, memory)` consumes
   the `Zone:/Room:/Vertical:/Memory:` line, stores the four values, moves to
   `gps`.
3. **`gps` state** (renamed from `route`): `on_gps_inactive()` moves straight
   to `legend_or_blank` (skipping `next`, since there's no Next line when
   inactive). `on_gps_destination(kind, target)` (no distance param anymore)
   moves to a new `next` state (since a Next line is now expected).
   `on_gps_raw(text)` (unrecognized GPS line fallback, mirrors v1's
   `on_route_raw`) also moves to `next` — an unrecognized GPS line is
   conservatively assumed to be an active-route shape, so a Next line is
   still awaited; seeing one is a no-lost-data outcome, and if none actually
   follows, the generic row/blank triggers described next simply won't
   advance the state until the real next-blank arrives naturally, so nothing
   requires a fallback timeout.
4. **New `next` state**: `on_next(dir_glyph, dir_word, distance)` consumes
   the `Next: ...` line, folds it into the stored GPS/route data, moves to
   `legend_or_blank`.
5. **`legend_or_blank` state (replaces v1's flag-driven `legend`/`blank`
   split)**: since v2's header carries no `Legend:` flag, presence/absence
   of the legend line is detected positionally instead of pre-committed via
   a stored boolean:
   - `on_legend_line()`: consumes the line if state is `legend_or_blank`,
     but **state stays `legend_or_blank`** (not "blank" as a separate state)
     — the next required line is still the grid-starting blank either way,
     whether or not a legend line preceded it.
   - `on_blank()`: when state is `legend_or_blank`, arms grid capture
     (state → `capturing_grid`) — this now covers both "legend was present
     and just got consumed" and "legend was absent, this blank came right
     after gps/next" with no special-casing between them.
   This also means v1's `legend_on` boolean is gone from the parser's
   internal state and from the completed-block shape (see below) — nothing
   downstream needs it since the panel already draws its own
   always-visible legend key regardless.
6. **`on_row`/grid-closing `on_blank`**: unchanged in shape from v1.

### Completed block shape (v2)

```
{ zone, room, vertical, memory, area_name, gps, rows }
```

`gps` is `nil` (inactive), `{kind, target, next_glyph, next_word,
distance}` (destination shape with a resolved Next line), or `{raw}`
(unrecognized GPS line, `next` sub-fields absent if no Next line ever
arrived). `legend` is dropped (see above). `area_name` is new (v1 had no
free-text zone name available anywhere in the block). `vert`/`vertical`
naming: the field is renamed `vertical` throughout (parser, trigger, panel)
to match the game's own field name, rather than keeping v1's `vert`
shorthand — an intentional rename, not an oversight.

### Panel changes

- Status bar: swap `Vert` label/field for `Vertical`; drop the `Legend`
  field (no longer meaningful); `Route` field becomes `GPS`, formatted from
  the new `gps` shape (`"No active route"` / `"<kind> → <target>, next:
  <dir-word> (<distance> steps)"` / raw fallback) — distance now sourced
  from the `next` sub-fields instead of directly off the route object; add
  an `Area` field from the new `area_name`.
- Legend key strip: replace all eight entries with the v2 glyph set and
  colors (`▣ route`, `◆ target`, `→ next` (new), `═║ route-line`, `↑↓←→
  one-way`, `┄┆ closed`, `× locked`; `@ you`/`■ room` unchanged).
  `glyphRole()`'s map gains entries for the new glyphs (`▣`, `◆`, `→`, `═`,
  `║`, `↑`, `↓`, `←`, `→` already covered by one-way if reused, `┄`, `┆`,
  `×`) and drops the v1-only glyphs (`*`, `X`, `:`, `/`, `=`, `!`, plain
  `^`/`v` if not reused) that no longer appear in captured grids — `-`/`|`
  are replaced by `═`/`║` for the connector role.

### Known limitations (v2, additive to the v1 list above)

- Legend-line word-wrap (observed in one capture) is not handled — a
  wrapped legend line's second half will fail the `^@ you  ` prefix match
  (and the `^.+$` fallback would misfile it as a false grid row instead of
  being silently ignored, since state is `legend_or_blank`, not
  `capturing_grid`, when the wrap continuation arrives — actually it fails
  the row trigger's state guard too, so it just passes through unparsed,
  same as any unrecognized line — verify this in Task 6's live check).
  Revisit if this turns out to happen routinely rather than in edge-width
  cases.
- **GPS-line word-wrap: superseded, see the Char.GPS addendum below.**
  Originally handled with a dedicated `^GPS: $` recovery trigger (confirmed
  necessary from a real wrapped line in `.../2026-07-18.log` lines
  109318-109319). That trigger has since been removed — the *next* addendum
  ("Char.GPS via GMCP") moved GPS/route status off text parsing entirely,
  and the broad `^GPS: ` prefix trigger that replaced the old
  content-parsing one matches a wrapped `GPS: ` (and every other shape) by
  construction, with no special case needed.
- **Header word-wrap: confirmed and handled.** A real capture
  (`nukefire-2/2026-07-19.log` lines 132119-132120) showed NukeFire
  splitting `[ BIGMAP ] Tek Angeles` into a bare `[ BIGMAP ]` line plus the
  area name on its own continuation line, which used to make `on_header`'s
  regex fail to match and silently drop the whole render (the `Zone:` fields
  line would then no-op too, since state was stuck at `idle`). Fixed:
  `on_header`'s capture group is now optional; a nil/empty area name moves
  to a new `header_wrap` state, and `on_header_continuation` consumes
  whatever line comes next as the area name.
- **Out-of-order legend line: confirmed and handled.** A real capture
  (`nukefire-2/2026-07-18.log` lines 106676-106681) showed the legend line
  arriving *after* the grid-opening blank instead of before it. The old
  state machine would flip to `capturing_grid` on that blank and then let
  the generic row trigger absorb the legend text as a bogus row #1, closing
  the block right there and stranding the real grid rows (which then leaked
  ungagged into the main output pane instead of the panel). Fixed two ways:
  `on_row` now rejects any line containing a Latin letter while
  `capturing_grid` (real grid rows are built only from box-drawing glyphs
  and spaces, never letters), and `on_blank` no longer closes a block with
  zero rows captured — no real render is ever empty, so a blank before any
  row is presumed spurious and the grid stays armed.
- Whether `map legend off` still suppresses the legend line in v2 is
  unconfirmed; the positional-detection design should handle it either way,
  but this hasn't been exercised against a real "legend off" v2 capture.

## Addendum: Char.GPS via GMCP

While reviewing NukeFire's GMCP help text (a second reference document, not
part of the original GMCP survey — see "Why not GMCP" above, which only
checked *observed* packages in a live session, not documented ones), two
packets stood out: `Room.Info` and `Char.GPS`.

**`Room.Info` was investigated and rejected.** Its `num` field matches the
Bigmap fields line's `Room:` value exactly (cross-checked: room 3001 in
both). Its `zone` field does **not** match `Zone:` (`zone: 29` from GMCP
vs. `Zone: 30` in the same room's Bigmap text) — different internal
numbering schemes, not interchangeable. Since there's no reliable
correspondence for `Zone:`, and `Room:` is already reliably sourced from
the fields line's own text, `Room.Info` isn't used. `Zone:`/`Room:`/
`Vertical:`/`Memory:`/`area_name` all still come from parsing the header
and fields lines, unchanged.

**`Char.GPS` replaces GPS/route text parsing entirely.** Per the help
text, it's "produced by the GPS system... separate from Room.Info,"
sent on login/room-change/on-request, as structured JSON — confirmed live
(`nukefire-2/*.mallardlog`):

```
{ active: false, destination: "", next: "", route: "", steps: 0, type: "none" }
{ active: true, destination: "Casablanca", next: "east", steps: 17,
  type: "destination", room: 13265, route: "10enen3eu", route_raw: "eeeeeeeeeeneneeeu" }
```

This is the same data the `GPS:`/`Next:` display-text lines carry
(`active`≈GPS-on/off, `destination`≈Target, `next`≈Next's direction word,
`steps`≈Distance, `type`≈"destination"/"anchor"/"rally"/"none"), but as a
structured packet on a separate out-of-band channel — **immune to the
display-text word-wrap** that motivated the `on_gps_wrapped` recovery
trigger above. Rather than patch around wrapping indefinitely, GPS/route
status is now sourced from `Char.GPS` instead of parsed text.

Consequences:

- `bigmap_parser.lua` no longer tracks GPS/route data at all. The `gps`,
  `next`, and `legend` line triggers become **generic "consume and stay"**
  lines (`on_meta_line()`, one shared method for all three) — their content
  is never inspected, only gagged. This collapses the old
  `gps`/`next`/`legend_or_blank` states into one `meta` state, and removes
  `on_gps_destination`/`on_gps_raw`/`on_gps_wrapped`/`on_next` entirely.
  Completed block shape shrinks to `{ zone, room, vertical, memory,
  area_name, rows }` — no `gps` field.
- The `^GPS: ` and `^Next: ` triggers become broad prefix matches (instead
  of parsing the full line shape), which — as a side effect of no longer
  needing to extract anything — also makes the wrap case a non-issue: a
  truncated `GPS: ` still matches `^GPS: ` and gets consumed/gagged; only
  the orphaned continuation text (e.g. `destination  Target: ...`) leaks
  as a single ungagged line, same minor cosmetic gap as the legend-wrap
  case, no longer a whole-block loss.
- `main.lua` subscribes `gmcp.on('Char.GPS', function(_, data) ... end)`
  and posts it to the panel as its own `gps_data` message, independent of
  `map_block` — so the status bar's GPS field can refresh on **any** room
  change (GMCP fires then regardless of whether Bigmap re-renders), not
  only when a Bigmap block happens to complete. Requires
  `[permissions] gmcp_access = ["Char.GPS"]` in `plugin.toml` (the only
  permission this plugin needs).
- `ui/bigmap.js` tracks `lastBlock`/`lastGps` as two independently-updated
  values and re-renders the status bar from both on either message.
  `formatGps()` in `ui/bigmap_render.js` now formats the raw Char.GPS
  shape directly (`gps.active`/`gps.destination`/`gps.next`/`gps.steps`/
  `gps.type`) instead of the old parsed `{kind,target,next_glyph,
  next_word,distance}`/`{raw}` shape.
- `GPS: anchor`/`GPS: rally` (mirroring v1's `Route: anchor`/`Route: rally`)
  were a captured-data caveat for the old text-parsing approach; moot now
  — `Char.GPS`'s `type` field is used verbatim whatever it says, no
  pattern to match against.

## Addendum: reverted to v1 (2026-07-19)

**Current status: the plugin parses v1, not v2.** NukeFire ran the v2 block
shape/glyphs described above from 2026-07-18 through partway into
2026-07-19, then reverted server-side back to the v1 shape — confirmed
independently on two separate Mallard installs (a native build and a
Flatpak build, both genuinely on the same Mallard version, both with
GMCP/`Char.GPS` demonstrably still negotiating fine) that started showing
v1 output at the same time with no client-side change on either. This is a
NukeFire-side change, not a Mallard or plugin bug — nothing here needs a
bug report to the Mallard maintainer.

`src/bigmap_parser.lua`, `src/main.lua`, and `ui/bigmap_render.js` were
switched back to parse/render v1 as of this addendum. The v2-specific
word-wrap fixes made on 2026-07-19 (header-line wrap, fields-line wrap) were
scrapped along with the v2 parser itself, per-request, since they don't
apply to v1's shape and weren't confirmed to matter in practice before
NukeFire reverted. The out-of-order-meta-line safety nets (rejecting a
letter-containing line while `capturing_grid`, refusing to close a block on
a zero-row blank) were kept — cheap, general, and not v2-specific.

**v1 block shape** (current — see "Block shape (confirmed from session
logs)" above for the original v1 capture, and real reconfirmation at
`nukefire-2/2026-07-19.log` around 22:xx on both installs post-revert):
same shape as originally documented, with one confirmed drift from the
original capture — the legend line's one-way glyph group grew from `^v` to
`^v<>` (west/east one-way indicators added alongside north/south) at some
point. Current legend: `@ you  ■ room  * gps  X dest  - gps-line  ^v<>
no-link-back  :/= closed  ! locked`.

**Known limitation (v1), confirmed and fixed on 2026-07-20: grid-row
word-wrap.** A grid row can itself be wider than the terminal and wrap
mid-line — confirmed in a real capture (`nukefire-2/2026-07-20.log` lines
14443-14444, `Technology Square`, Zone 30 Room 3010): a row split into
`              ■ = ■ ` and `- ■ - @ - ■ - ■...` on the next line. Every
genuine row NukeFire sends is canvas-padded with either substantial leading
whitespace or none (never a lone connector glyph flush against column 0),
so `on_row` now treats a row with no leading whitespace as the wrapped tail
of the previous row and concatenates it back on, rather than appending it
as a new row — same reassembly principle as the header/fields wrap fixes.
Before this fix, the two fragments became two separate rows, and the
flush-left fragment (which happened to contain the `@` player marker in the
observed capture) threw off `dedentRows()`'s shared-margin calculation,
shoving the whole rendered map — including the player's own position — far
to the left. This is also mitigated by widening the Mallard output pane/
window (NAWS reports a wider terminal, so NukeFire has less reason to wrap
these rows in the first place), but the parser-level fix means it's no
longer load-bearing.

**If NukeFire switches back to v2**, the full v2 implementation (parser,
trigger wiring, glyph set, and the header/legend/fields word-wrap +
out-of-order-legend fixes) is preserved in git history — see commits
`ebf0dce`..`7aec1b4` (`git log --oneline ebf0dce^..7aec1b4`) — and in the
"Block shape (v2)"/"State machine changes"/"Known limitations (v2)"
sections above, which were deliberately left in place rather than deleted.
Re-implementing v2 support should start from that commit range rather than
from scratch. Ideally the plugin would auto-detect which shape is active
rather than needing another manual switch, but that's out of scope unless
NukeFire actually starts flip-flopping between the two.
