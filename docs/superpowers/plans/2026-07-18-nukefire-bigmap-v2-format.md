# NukeFire Bigmap v2 Format Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Update the NukeFire Bigmap plugin to parse and render NukeFire's new Bigmap block format (in effect since 2026-07-18, confirmed via live verification — see the design spec's "Addendum: NukeFire format change" section), replacing v1 support entirely.

**Architecture:** Same overall shape as the v1 implementation (a pure-Lua state machine driven by `mud.trigger` callbacks, feeding a panel that renders a status bar + colorized grid + legend key), with the state machine, trigger regexes, and panel glyph/status mappings all updated for the new line shapes and glyph set. No dual-format support — the game no longer produces the v1 shape in any zone.

**Tech Stack:** Same as the base plan (Lua/LuaJIT, vanilla JS/HTML/CSS, no build step).

## Global Constraints

- All constraints from `docs/superpowers/plans/2026-07-18-nukefire-bigmap.md`'s Global Constraints section still apply unchanged (manifest fields, no `sends`/`gmcp_access`/`network` permissions, the gag-safety guard, pure-logic/host-wiring separation).
- The v1 block shape is dropped entirely, not kept alongside v2 — per instruction, this is a redesign, not a dual-format compatibility layer.
- Exact v2 line shapes and the state machine design are specified in the design spec's addendum (`docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md`, section "Addendum: NukeFire format change (v2 block shape, same day)") — read it before starting any task; this plan's code blocks are the authoritative implementation of that addendum, but the addendum's prose explains *why*.
- Completed block shape (all three tasks must agree on this exactly): `{ zone, room, vertical, memory, area_name, gps, rows }`, where `gps` is `nil`, `{kind, target, next_glyph, next_word, distance}`, or `{raw}`.

---

## File Structure (files touched, no new files)

```
src/bigmap_parser.lua      # full rewrite: v2 state machine
tests/bigmap_parser_test.lua  # full rewrite: v2 test cases
src/main.lua                # full rewrite: v2 trigger regexes/wiring
ui/bigmap_render.js         # glyph map, legend array, formatRoute -> formatGps rename+reshape
ui/bigmap.js                 # renderStatus field changes (Area/GPS added, Vert->Vertical, Legend dropped)
ui/bigmap.css                # --glyph-gps/--glyph-dest renamed to --glyph-route/--glyph-target
tests/bigmap_render_test.js  # updated glyphRole/segmentRow/formatGps cases (zoom tests unchanged)
tests/manual_preview.html    # sample map_block payload updated to v2 shape
```

---

### Task 1: `bigmap_parser.lua` v2 state machine (TDD)

**Files:**
- Modify (full rewrite): `src/bigmap_parser.lua`
- Modify (full rewrite): `tests/bigmap_parser_test.lua`

**Interfaces:**
- Produces (consumed by Task 2's `main.lua`):
  - `bigmap_parser.new() -> parser` — fresh state machine, initial state `"idle"`.
  - `parser:on_header(area_name) -> consumed (boolean, always true)`
  - `parser:on_fields(zone, room, vertical, memory) -> consumed (boolean)`
  - `parser:on_gps_inactive() -> consumed (boolean)`
  - `parser:on_gps_destination(kind, target) -> consumed (boolean)`
  - `parser:on_gps_raw(text) -> consumed (boolean)`
  - `parser:on_next(dir_glyph, dir_word, distance) -> consumed (boolean)`
  - `parser:on_legend_line() -> consumed (boolean)`
  - `parser:on_blank() -> consumed (boolean), block (table or nil)`
  - `parser:on_row(text) -> consumed (boolean)`
  - Completed `block` shape: `{ zone: string, room: string, vertical: string, memory: "ON"|"OFF", area_name: string, gps: table|nil, rows: array<string> }`. `gps` is `nil` (inactive), `{kind, target, next_glyph, next_word, distance}` (destination shape, always populated by `on_next` before the block can complete — the state machine can't reach `legend_or_blank` from the `gps` state without passing through `on_next`), or `{raw, next_glyph, next_word, distance}` (unrecognized GPS line, same `on_next` guarantee applies).

- [ ] **Step 1: Write the failing tests**

Replace the full contents of `tests/bigmap_parser_test.lua` with:

```lua
-- Pure-Lua tests for bigmap_parser's v2 state machine (NukeFire's Bigmap
-- format as of 2026-07-18 — see docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md's
-- "Addendum: NukeFire format change" section).
--
-- Run with: luajit tests/bigmap_parser_test.lua
--
-- bigmap_parser.lua has no host-API dependencies, so a vanilla Lua
-- interpreter is enough.

package.path = "src/?.lua;" .. package.path
local bigmap_parser = require("bigmap_parser")

local failures = 0
local function check(label, got, want)
  local ok = (got == nil and want == nil) or (got == want)
  if ok then
    io.write("ok   " .. label .. "\n")
  else
    failures = failures + 1
    io.write("FAIL " .. label .. " — got " .. tostring(got) .. ", want " .. tostring(want) .. "\n")
  end
end

local function check_deep(label, got, want)
  local function eq(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do
      if not eq(v, b[k]) then return false end
    end
    for k in pairs(b) do
      if a[k] == nil then return false end
    end
    return true
  end
  if eq(got, want) then
    io.write("ok   " .. label .. "\n")
  else
    failures = failures + 1
    io.write("FAIL " .. label .. "\n")
  end
end

-- ── A full block: GPS destination active, Next line, legend present ────────

local p = bigmap_parser.new()
check("header always consumed", p:on_header("Tek Angeles"), true)
check("fields consumed while armed", p:on_fields(30, 3010, "—", "OFF"), true)
check("gps destination consumed", p:on_gps_destination("destination", "Igor's Weapons, Tek"), true)
check("next consumed after gps destination", p:on_next("↓", "south", 4), true)
check("legend line consumed", p:on_legend_line(), true)
check("blank starts grid capture (no block yet)", select(1, p:on_blank()), true)
p:on_row("   ■   ")
p:on_row("   |   ")
p:on_row("   @   ")
local consumed, block = p:on_blank()
check("closing blank consumed", consumed, true)
check_deep("completed block shape", block, {
  zone = "30", room = "3010", vertical = "—", memory = "OFF", area_name = "Tek Angeles",
  gps = { kind = "destination", target = "Igor's Weapons, Tek", next_glyph = "↓", next_word = "south", distance = 4 },
  rows = { "   ■   ", "   |   ", "   @   " },
})

-- ── GPS inactive, legend line present (no Next line) ────────────────────────

local p2 = bigmap_parser.new()
p2:on_header("Spider Swamp")
p2:on_fields(19, 1956, "—", "OFF")
check("gps inactive consumed", p2:on_gps_inactive(), true)
check("legend line consumed after gps inactive (no Next line)", p2:on_legend_line(), true)
check("blank starts grid (gps inactive)", select(1, p2:on_blank()), true)
p2:on_row("x")
local _, block2 = p2:on_blank()
check_deep("block with inactive gps", block2, {
  zone = "19", room = "1956", vertical = "—", memory = "OFF", area_name = "Spider Swamp",
  gps = nil, rows = { "x" },
})

-- ── Legend line absent (positional detection): blank arrives directly ──────

local p3 = bigmap_parser.new()
p3:on_header("Spider Swamp")
p3:on_fields(19, 1956, "—", "OFF")
p3:on_gps_inactive()
-- No on_legend_line() call here — legend was off; blank should still arm capture.
check("blank starts grid when legend line was absent", select(1, p3:on_blank()), true)
p3:on_row("y")
local _, block3 = p3:on_blank()
check_deep("block with no legend line", block3, {
  zone = "19", room = "1956", vertical = "—", memory = "OFF", area_name = "Spider Swamp",
  gps = nil, rows = { "y" },
})

-- ── Unrecognized GPS shape falls back to raw text, still awaits a Next line ─

local p4 = bigmap_parser.new()
p4:on_header("Tek Angeles")
p4:on_fields(1, 1, "—", "OFF")
check("gps raw fallback consumed", p4:on_gps_raw("some new future shape"), true)
check("next consumed after raw gps fallback", p4:on_next("↓", "south", 2), true)
check("blank starts grid after raw gps + next", select(1, p4:on_blank()), true)
p4:on_row("z")
local _, block4 = p4:on_blank()
check_deep("block with raw gps + next", block4, {
  zone = "1", room = "1", vertical = "—", memory = "OFF", area_name = "Tek Angeles",
  gps = { raw = "some new future shape", next_glyph = "↓", next_word = "south", distance = 2 },
  rows = { "z" },
})

-- ── Lines outside an active block must NOT be reported as consumed ─────────
-- This is the critical safety property: main.lua only gags a line when
-- `consumed` is true, and the row/blank patterns match constantly against
-- ordinary game output.

local idle = bigmap_parser.new()
check("fields while idle is not consumed", idle:on_fields(1, 1, "—", "OFF"), false)
check("gps-inactive while idle is not consumed", idle:on_gps_inactive(), false)
check("gps-destination while idle is not consumed", idle:on_gps_destination("destination", "X"), false)
check("gps-raw while idle is not consumed", idle:on_gps_raw("whatever"), false)
check("next while idle is not consumed", idle:on_next("↓", "south", 1), false)
check("legend line while idle is not consumed", idle:on_legend_line(), false)
check("row while idle is not consumed", idle:on_row("some ordinary game text"), false)
local idle_consumed, idle_block = idle:on_blank()
check("blank while idle is not consumed", idle_consumed, false)
check("blank while idle produces no block", idle_block, nil)

-- A row is never consumed between header and the grid's opening blank either.
local mid = bigmap_parser.new()
mid:on_header("Tek Angeles")
check("row before fields line is not consumed", mid:on_row("Obvious exits:"), false)
mid:on_fields(1, 1, "—", "OFF")
check("row before gps line is not consumed", mid:on_row("A hunk of jerky has been left here."), false)
mid:on_gps_inactive()
check("row before legend/blank is not consumed", mid:on_row("An official looking sign is posted here"), false)

-- ── A second header mid-capture resets rather than getting stuck ───────────

local reset = bigmap_parser.new()
reset:on_header("Tek Angeles")
reset:on_fields(1, 1, "—", "OFF")
reset:on_gps_inactive()
reset:on_blank()
reset:on_row("stale row from an interrupted block")
check("second header resets state", reset:on_header("Spider Swamp"), true)
reset:on_fields(2, 2, "↑↓", "OFF")
reset:on_gps_inactive()
reset:on_blank()
local _, reset_block = reset:on_blank()
check_deep("reset block has no stale rows", reset_block, {
  zone = "2", room = "2", vertical = "↑↓", memory = "OFF", area_name = "Spider Swamp",
  gps = nil, rows = {},
})

if failures > 0 then
  io.write(failures .. " failure(s)\n")
  os.exit(1)
else
  io.write("all ok\n")
end
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `luajit tests/bigmap_parser_test.lua`
Expected: error (the old `src/bigmap_parser.lua` doesn't define `on_fields`/`on_gps_inactive`/etc., so this will fail with an "attempt to call a nil value" error on the first new method call, not a clean "module not found" — that's expected here since we're replacing an existing module, not adding a new one).

- [ ] **Step 3: Replace `src/bigmap_parser.lua`**

Replace the full file contents with:

```lua
-- Pure-Lua state machine that classifies NukeFire Bigmap block lines (v2
-- format, in effect since 2026-07-18) and accumulates a variable-length
-- grid into a completed block. No mud.*/storage.*/settings.* calls —
-- src/main.lua owns the mud.trigger wiring and calls these methods from
-- seven trigger callbacks (header/fields/gps/next/legend/blank/row), each
-- already having done its own regex matching.
--
-- Every method returns `consumed` (boolean): whether this line is actually
-- part of an in-progress or completed Bigmap block. main.lua must only gag
-- a line when `consumed` is true — the row (`^.+$`) and blank (`^$`)
-- triggers match constantly against ordinary game output, so gagging
-- unconditionally on "the pattern matched" would eat all main-output text
-- and paragraph spacing.
--
-- States: idle -> fields -> gps -> next? -> legend_or_blank ->
-- capturing_grid -> idle. v2's header carries no per-block Legend flag
-- (unlike v1), so legend-line presence is detected positionally:
-- legend_or_blank covers both "about to see the legend line" and "about to
-- see the grid-opening blank" — on_legend_line() (if it fires) leaves state
-- unchanged, since the next required line is the same blank either way.

local M = {}
M.__index = M

function M.new()
  return setmetatable({ state = "idle" }, M)
end

-- Header line always arms a fresh capture (also self-heals: a second header
-- arriving mid-capture discards whatever was buffered instead of erroring).
function M:on_header(area_name)
  self.state     = "fields"
  self.area_name = area_name
  self.zone      = nil
  self.room      = nil
  self.vertical  = nil
  self.memory    = nil
  self.gps       = nil
  self.rows      = {}
  return true
end

function M:on_fields(zone, room, vertical, memory)
  if self.state ~= "fields" then return false end
  self.zone     = tostring(zone)
  self.room     = tostring(room)
  self.vertical = vertical
  self.memory   = memory
  self.state    = "gps"
  return true
end

function M:on_gps_inactive()
  if self.state ~= "gps" then return false end
  self.gps   = nil
  self.state = "legend_or_blank"
  return true
end

function M:on_gps_destination(kind, target)
  if self.state ~= "gps" then return false end
  self.gps   = { kind = kind, target = target }
  self.state = "next"
  return true
end

function M:on_gps_raw(text)
  if self.state ~= "gps" then return false end
  self.gps   = { raw = text }
  self.state = "next"
  return true
end

function M:on_next(dir_glyph, dir_word, distance)
  if self.state ~= "next" then return false end
  self.gps.next_glyph = dir_glyph
  self.gps.next_word  = dir_word
  self.gps.distance   = tonumber(distance)
  self.state = "legend_or_blank"
  return true
end

function M:on_legend_line()
  if self.state ~= "legend_or_blank" then return false end
  return true
end

-- Blank lines do double duty: from "legend_or_blank" (whether or not a
-- legend line was just consumed — both leave state here) it arms grid
-- capture; from "capturing_grid" it closes the block and returns it. Any
-- other blank line in ordinary output (state "idle", "fields", "gps", or
-- "next") is not consumed.
function M:on_blank()
  if self.state == "legend_or_blank" then
    self.state = "capturing_grid"
    self.rows  = {}
    return true, nil
  elseif self.state == "capturing_grid" then
    local block = {
      zone = self.zone, room = self.room, vertical = self.vertical,
      memory = self.memory, area_name = self.area_name,
      gps = self.gps, rows = self.rows,
    }
    self.state = "idle"
    return true, block
  end
  return false, nil
end

function M:on_row(text)
  if self.state ~= "capturing_grid" then return false end
  table.insert(self.rows, text)
  return true
end

return M
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `luajit tests/bigmap_parser_test.lua`
Expected: every line starts with `ok`, ending with `all ok` and exit code 0.

- [ ] **Step 5: Commit**

```bash
git add src/bigmap_parser.lua tests/bigmap_parser_test.lua
git commit -m "Rewrite bigmap_parser for NukeFire's v2 Bigmap format"
```

---

### Task 2: `main.lua` v2 trigger wiring

**Files:**
- Modify (full rewrite): `src/main.lua`

**Interfaces:**
- Consumes: `bigmap_parser.new()` and the v2 `parser:on_*` methods from Task 1 (exact signatures above).
- Produces: `panel:post("map_block", block)` with the v2 block shape — Task 3's `ui/bigmap.js` must read `block.area_name`/`block.vertical`/`block.gps` (not the old `block.vert`/`block.route`/`block.legend`). `zoom_data`/`save_zoom`/`ready`/`gag_raw_output` unchanged from the v1 implementation.

- [ ] **Step 1: Replace `src/main.lua`**

Replace the full file contents with:

```lua
-- NukeFire Bigmap — captures NukeFire's plain-text Bigmap block (no GMCP
-- map object exists for this MUD) and renders it in a dedicated panel.
-- v2 format (in effect since 2026-07-18) — see
-- docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md's "Addendum:
-- NukeFire format change" section.

local bigmap_parser = require('bigmap_parser')

local panel  = mud.panel("bigmap")
local parser = bigmap_parser.new()

local last_block = nil

local function maybe_gag(m)
  if settings.get('gag_raw_output') then m:gag() end
end

-- Header: "[ BIGMAP ] Tek Angeles" — just the area name; v2 dropped the
-- Zone/Room/Vert/Memory/Legend fields v1 carried on this line.
mud.trigger([[^\[ BIGMAP \] (.+)$]], function(m)
  parser:on_header(m[1])
  maybe_gag(m)
end, { name = "bigmap_header" })

-- Fields: "Zone: 30  Room: 3010  Vertical: —  Memory: OFF" — new line, not
-- present in v1 (those fields lived on the header line there).
mud.trigger([[^Zone: (\d+)  Room: (\d+)  Vertical: (\S*)  Memory: (ON|OFF)$]], function(m)
  if parser:on_fields(m[1], m[2], m[3], m[4]) then maybe_gag(m) end
end, { name = "bigmap_fields" })

-- GPS: "GPS: inactive" or "GPS: destination  Target: <name>" (replaces v1's
-- "Route: ..."; no Distance field on this line anymore — it moved to the
-- Next line below). Three shapes in one pattern to avoid any ordering race
-- between separate triggers matching the same line.
mud.trigger([[^GPS: (?:inactive|(\S+)  Target: (.+)|(.+))$]], function(m)
  local consumed
  if m[1] ~= "" then
    consumed = parser:on_gps_destination(m[1], m[2])
  elseif m[3] ~= "" then
    consumed = parser:on_gps_raw(m[3])
  else
    consumed = parser:on_gps_inactive()
  end
  if consumed then maybe_gag(m) end
end, { name = "bigmap_gps" })

-- Next: "Next: ↓ south  Distance: 4 steps" — only present when GPS is
-- active (new line; v1 had no equivalent, its Distance lived on the Route
-- line directly).
mud.trigger([[^Next: (\S+) (\S+)  Distance: (\d+) steps?$]], function(m)
  if parser:on_next(m[1], m[2], m[3]) then maybe_gag(m) end
end, { name = "bigmap_next" })

-- Legend line: stable "@ you  " prefix, present or absent (v2 has no header
-- flag for this — bigmap_parser detects presence positionally). Content
-- isn't parsed — the panel draws its own legend key.
mud.trigger([[^@ you  ]], function(m)
  if parser:on_legend_line() then maybe_gag(m) end
end, { name = "bigmap_legend" })

-- Blank line: arms grid capture, then later closes it and yields the block.
-- Blank lines are extremely common in ordinary NukeFire output (paragraph
-- spacing) — parser:on_blank()'s `consumed` return is what keeps this from
-- gagging every blank line in the game outside an active block.
mud.trigger([[^$]], function(m)
  local consumed, block = parser:on_blank()
  if block then
    last_block = block
    panel:post("map_block", block)
  end
  if consumed then maybe_gag(m) end
end, { name = "bigmap_blank" })

-- Grid row: matches every non-empty line in the whole game (needs at least
-- one char, so it never collides with the blank trigger above). Only
-- actually appended — and only gagged — while parser state is
-- "capturing_grid".
mud.trigger([[^.+$]], function(m)
  if parser:on_row(m.text) then maybe_gag(m) end
end, { name = "bigmap_row" })

-- ─── Panel lifecycle ─────────────────────────────────────────────────────

panel:on_message("ready", function()
  if last_block then panel:post("map_block", last_block) end
  local zoom = storage.get('zoom')
  if type(zoom) == 'number' then panel:post('zoom_data', { size = zoom }) end
end)

panel:on_message("save_zoom", function(data)
  storage.set('zoom', data.size)
end)
```

- [ ] **Step 2: Verify the file parses as valid Lua**

`main.lua` calls host globals that don't exist outside the Mallard runtime, so it can't be executed standalone — `loadfile` only compiles/parses without running it, which is enough to catch syntax errors.

Run: `luajit -e "assert(loadfile('src/main.lua')); print('parses ok')"`
Expected: `parses ok`

- [ ] **Step 3: Commit**

```bash
git add src/main.lua
git commit -m "Rewrite main.lua trigger wiring for v2 Bigmap format"
```

---

### Task 3: Panel v2 rendering — glyph map, legend key, status bar

**Files:**
- Modify: `ui/bigmap_render.js` (glyph map, legend array, `formatRoute` → `formatGps` rename/reshape)
- Modify: `ui/bigmap.js` (status bar fields, `formatGps` usage)
- Modify: `ui/bigmap.css` (`--glyph-gps`/`--glyph-dest` → `--glyph-route`/`--glyph-target`, `.glyph-gps`/`.glyph-dest` → `.glyph-route`/`.glyph-target`)
- Modify: `tests/bigmap_render_test.js` (glyphRole/segmentRow/formatGps cases; zoom tests unchanged, keep them)
- Modify: `tests/manual_preview.html` (sample payload updated to v2 shape)

**Interfaces:**
- Consumes: `panel.on("map_block", handler)` payload shape from Task 2 — `{area_name, zone, room, vertical, memory, gps, rows}`.
- Produces: same export names as before except `formatRoute` is renamed `formatGps` with a new signature (`gps` object shape, not the old `route` shape) — `glyphRole`, `segmentRow`, `GLYPH_LEGEND`, `clampZoom`, `ZOOM_MIN`, `ZOOM_MAX`, `ZOOM_DEFAULT` are unchanged from the v1 implementation and must still be exported.

- [ ] **Step 1: Update the failing tests**

In `tests/bigmap_render_test.js`, replace the `glyphRole` block, the `formatRoute` block, and the `require` line at the top with the following (leave the `segmentRow`/`clampZoom`/`ZOOM_MIN`/`ZOOM_MAX`/`ZOOM_DEFAULT` sections as they already are — they don't change):

```js
// Pure tests for bigmap_render.js's glyph/row/route formatting.
// Run with: node tests/bigmap_render_test.js
// bigmap_render.js has no DOM dependency, so plain node is enough.
const {
  glyphRole,
  segmentRow,
  formatGps,
  clampZoom,
  ZOOM_MIN,
  ZOOM_MAX,
  ZOOM_DEFAULT,
} = require("../ui/bigmap_render.js");

let failures = 0;
function check(label, got, want) {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g === w) {
    console.log("ok   " + label);
  } else {
    failures++;
    console.log("FAIL " + label + " — got " + g + ", want " + w);
  }
}

// ── glyphRole (v2 glyph set) ──────────────────────────────────────────────
check("player glyph",        glyphRole("@"), "you");
check("room glyph",          glyphRole("■"), "room"); // ■
check("route glyph",         glyphRole("▣"), "route");
check("target glyph",        glyphRole("◆"), "target");
check("horizontal connector", glyphRole("═"), "connector");
check("vertical connector",  glyphRole("║"), "connector");
check("next/one-way up",     glyphRole("↑"), "warn");
check("next/one-way down",   glyphRole("↓"), "warn");
check("next/one-way left",   glyphRole("←"), "warn");
check("next/one-way right",  glyphRole("→"), "warn");
check("door dash-horizontal", glyphRole("┄"), "door");
check("door dash-vertical",  glyphRole("┆"), "door");
check("locked",              glyphRole("×"), "locked");
check("space",                glyphRole(" "), "plain");
check("unknown glyph falls back to plain", glyphRole("?"), "plain");

// ── segmentRow: groups consecutive same-role characters ────────────────
check(
  "simple corridor row",
  segmentRow("  ■ ═ ■  "),
  [
    { role: "plain", text: "  " },
    { role: "room", text: "■" },
    { role: "plain", text: " " },
    { role: "connector", text: "═" },
    { role: "plain", text: " " },
    { role: "room", text: "■" },
    { role: "plain", text: "  " },
  ],
);
check("empty row segments to nothing", segmentRow(""), []);
check(
  "adjacent same-role glyphs merge into one segment",
  segmentRow("┄┄"),
  [{ role: "door", text: "┄┄" }],
);

// ── formatGps ─────────────────────────────────────────────────────────────
check("no gps (undefined)", formatGps(undefined), "No active route");
check("no gps (null)", formatGps(null), "No active route");
check(
  "destination gps with resolved next",
  formatGps({ kind: "destination", target: "Igor's Weapons, Tek", next_glyph: "↓", next_word: "south", distance: 4 }),
  "destination → Igor's Weapons, Tek, next: south (4 steps)",
);
check(
  "destination gps, singular step",
  formatGps({ kind: "destination", target: "Casablanca", next_glyph: "↓", next_word: "south", distance: 1 }),
  "destination → Casablanca, next: south (1 step)",
);
check(
  "raw fallback gps",
  formatGps({ raw: "some new future shape", next_glyph: "↓", next_word: "south", distance: 2 }),
  "some new future shape",
);
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `node tests/bigmap_render_test.js`
Expected: failures for every `glyphRole`/`formatGps` check (old glyph map / `formatRoute` name still in place) — `segmentRow`/`clampZoom` checks still pass since those didn't change.

- [ ] **Step 3: Update `ui/bigmap_render.js`**

Replace the `GLYPH_ROLE_MAP` constant, the `formatRoute` function, the `GLYPH_LEGEND` constant, and the `module.exports` block with:

```js
// Legend, per NukeFire's in-game "map"/"bigmap" help and the v2 legend
// line format (in effect since 2026-07-18): "@ you  ■ room  ▣ route
// ◆ target  → next  ═║ route-line  ↑↓←→ one-way  ┄┆ closed  × locked".
// "═"/"║" cover both plain corridors and gps-path segments (same as v1's
// "-"/"|"), so both map to a single "connector" role. The four arrow
// glyphs (↑↓←→) cover both the "next step" indicator and "one-way"
// warnings — the same characters serve both meanings in the grid, and
// distinguishing them would require reasoning about grid position
// relative to the player marker, which is out of scope here — both map to
// a single "warn" role.
const GLYPH_ROLE_MAP = {
  "@": "you",
  "■": "room", // ■
  "▣": "route",
  "◆": "target",
  "═": "connector",
  "║": "connector",
  "↑": "warn",
  "↓": "warn",
  "←": "warn",
  "→": "warn",
  "┄": "door",
  "┆": "door",
  "×": "locked",
};

function glyphRole(ch) {
  return GLYPH_ROLE_MAP[ch] || "plain";
}

// One row of the grid, grouped into runs of consecutive same-role
// characters — cuts DOM node count for wide grids versus one span per char,
// with identical visual result since role coloring is uniform per glyph.
function segmentRow(rowText) {
  const segments = [];
  for (const ch of rowText) {
    const role = glyphRole(ch);
    const last = segments[segments.length - 1];
    if (last && last.role === role) {
      last.text += ch;
    } else {
      segments.push({ role, text: ch });
    }
  }
  return segments;
}

// `gps` is undefined/null (inactive), {kind, target, next_glyph, next_word,
// distance} (recognized "GPS: destination  Target: X" + "Next: <glyph>
// <word>  Distance: N steps" shape — kind may also be "anchor"/"rally" per
// NukeFire's gps help text), or {raw, next_glyph, next_word, distance} (an
// unrecognized "GPS: ..." shape, shown verbatim, with the Next line's data
// still resolved since a Next line is expected any time GPS isn't
// "inactive").
function formatGps(gps) {
  if (gps == null) return "No active route";
  if (gps.raw !== undefined) return gps.raw;
  const steps = gps.distance === 1 ? "step" : "steps";
  return gps.kind + " → " + gps.target + ", next: " + gps.next_word + " (" + gps.distance + " " + steps + ")";
}

// Legend key strip content — always shown in the panel regardless of
// whether the in-game legend line happened to be present in the last
// block (design doc: "always-visible legend key").
const GLYPH_LEGEND = [
  { glyph: "@", role: "you", label: "you" },
  { glyph: "■", role: "room", label: "room" },
  { glyph: "▣", role: "route", label: "route" },
  { glyph: "◆", role: "target", label: "target" },
  { glyph: "→", role: "warn", label: "next" },
  { glyph: "═║", role: "connector", label: "route-line" },
  { glyph: "↑↓←→", role: "warn", label: "one-way" },
  { glyph: "┄┆", role: "door", label: "closed" },
  { glyph: "×", role: "locked", label: "locked" },
];

const ZOOM_MIN = 9;
const ZOOM_MAX = 28;
const ZOOM_DEFAULT = 13;

function clampZoom(value) {
  return Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, value));
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    glyphRole, segmentRow, formatGps, GLYPH_LEGEND,
    clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT,
  };
}
```

(This merges in the zoom helpers from the v1 implementation's Task 5 unchanged — they're included here so this step fully replaces the file in one piece rather than requiring a separate patch step.)

- [ ] **Step 4: Run the tests to verify they pass**

Run: `node tests/bigmap_render_test.js`
Expected: every line starts with `ok`, ending with `all ok` and exit code 0.

- [ ] **Step 5: Update `ui/bigmap.js`**

Replace the `renderStatus` function with:

```js
  function renderStatus(block) {
    const el = $("status");
    el.innerHTML = "";
    el.appendChild(statusField("Area", block.area_name));
    el.appendChild(statusField("Zone", block.zone));
    el.appendChild(statusField("Room", block.room));
    el.appendChild(statusField("Vertical", block.vertical));
    el.appendChild(statusField("Memory", block.memory));
    el.appendChild(statusField("GPS", formatGps(block.gps)));
  }
```

- [ ] **Step 6: Update `ui/bigmap.css`**

Replace the two glyph-color custom properties:

```css
  --glyph-gps:       #4ade80;
  --glyph-dest:      #ff6b6b;
```

with:

```css
  --glyph-route:     #4ade80;
  --glyph-target:    #ff6b6b;
```

And replace the two corresponding glyph-role selectors:

```css
.glyph-gps       { color: var(--glyph-gps); }
.glyph-dest      { color: var(--glyph-dest);       font-weight: bold; }
```

with:

```css
.glyph-route     { color: var(--glyph-route); }
.glyph-target    { color: var(--glyph-target);     font-weight: bold; }
```

- [ ] **Step 7: Update `tests/manual_preview.html`**

Replace the `map_block` mock payload (the `window.panel._handlers["map_block"]({...})` call) with:

```js
    window.panel._handlers["map_block"]({
      area_name: "Tek Angeles", zone: "30", room: "3010", vertical: "—", memory: "OFF",
      gps: { kind: "destination", target: "Igor's Weapons, Tek", next_glyph: "↓", next_word: "south", distance: 4 },
      rows: [
        "                                         ■",
        "                                         │",
        "                                     ■ ─ ■ ─ ■ ─ ■",
        "                                         │",
        "                                     ■ ─ ■ ─ ■",
        "                                         │",
        "                              ■ ┄ ■ ─ ■ ─ @ ─ ■ ─ ■",
        "                                         ↓",
        "                                 ■ ─ ■ ─ ▣ ═ ▣ ═ ▣",
        "                                         │   │",
        "                                     ■ ─ ■   ■",
        "                                         │",
        "                                         ■",
      ],
    });
```

Leave the rest of the file (the `window.panel` mock, the wheel-event zoom exercise script) unchanged.

- [ ] **Step 8: Verify static file-serving still works**

Run: `python3 -m http.server 8123 --directory .` (from the repo root) in the background, then:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8123/tests/manual_preview.html
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8123/ui/bigmap.css
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8123/ui/bigmap_render.js
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8123/ui/bigmap.js
```

Expected: `200` four times. Stop the server afterward.

(Note: as with the v1 implementation's Tasks 4/5, if this environment has no
browser/headless-browser tooling available, this static-file-serving check
is the substitute for visually confirming the rendered glyph colors/legend —
state that plainly in the task report, same as before. True visual
confirmation is part of Task 6 of the base plan, live in Mallard.)

- [ ] **Step 9: Commit**

```bash
git add ui/bigmap_render.js ui/bigmap.js ui/bigmap.css tests/bigmap_render_test.js tests/manual_preview.html
git commit -m "Update Bigmap panel for v2 glyph set and block shape"
```
