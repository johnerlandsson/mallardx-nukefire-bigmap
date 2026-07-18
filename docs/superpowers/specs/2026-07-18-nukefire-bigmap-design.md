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
