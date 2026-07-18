# NukeFire Bigmap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Mallard plugin that captures NukeFire's plain-text Bigmap block and renders it as a styled, zoomable grid in a dedicated panel.

**Architecture:** A pure-Lua state machine (`src/bigmap_parser.lua`) classifies incoming lines event-by-event (header/route/legend/blank/row), called from five `mud.trigger` registrations in `src/main.lua` that also handle gagging and posting completed blocks to the panel. The panel (`ui/bigmap.html` + `bigmap_render.js` + `bigmap.js` + `bigmap.css`) renders a status bar, a glyph-colorized grid, an always-visible legend key, and wheel-driven zoom persisted via `storage`.

**Tech Stack:** Lua (Mallard plugin runtime, LuaJIT-compatible — verified `luajit` is available for running pure-Lua tests), vanilla JS/HTML/CSS (no build step, dual Node/browser export pattern for pure logic, matching sibling plugins `mallardx-nukefire-chat`/`mallardx-discworld-cowtography`).

## Global Constraints

- `id = "se.broaty.nukefire-bigmap"`, `authors = ["John"]`, `license = "MIT"` — matches sibling plugins.
- `worlds.match = ["tdome.nukefire.org:*"]` — NukeFire only.
- `mallard_api_version = "1.0"`, `minimum_app_version = "0.10.0"` — matches `se.broaty.nukefire-chat`/`se.broaty.nukefire-misc`.
- No `sends`, `gmcp_access`, or `network` permissions — this plugin only reads main-output text and renders it; it never talks to the MUD or the network.
- Never gag a line unless the parser explicitly reports it as consumed (part of an in-progress or completed Bigmap block) — the row/blank triggers match constantly against ordinary game output, so gagging must never be unconditional on "the trigger pattern matched." Getting this wrong silently eats all main-output blank lines and text, which is why every parser method below returns a `consumed` boolean and `main.lua` only calls `m:gag()` when it's true.
- Pure logic lives in host-free modules (`src/bigmap_parser.lua`, `ui/bigmap_render.js`) so it's testable with plain `luajit`/`node`, no mocking. `src/main.lua`/`ui/bigmap.js` are thin host-API wiring, verified manually via the dev-link install (Task 6), matching the testing scope of the sibling plugins.

---

## File Structure

```
plugin.toml
README.md
.gitignore
src/
  bigmap_parser.lua      # pure-Lua state machine, no mud.*/storage.*/settings.* calls
  main.lua                # mud.trigger wiring, panel, settings, gag
ui/
  bigmap.html             # panel shell
  bigmap.css              # panel styling, host theme vars + custom glyph-role vars
  bigmap_render.js        # pure rendering/formatting logic, dual Node/browser export
  bigmap.js               # DOM + panel.on/post wiring, uses bigmap_render.js globals
tests/
  bigmap_parser_test.lua  # luajit tests/bigmap_parser_test.lua
  bigmap_render_test.js   # node tests/bigmap_render_test.js
  manual_preview.html     # opens bigmap.html's rendering in a plain browser with a
                           # mocked window.panel + sample data, for visual checks
                           # without a running Mallard instance
```

---

### Task 1: Plugin manifest and repo scaffolding

**Files:**
- Create: `plugin.toml`
- Create: `.gitignore`
- Create: `README.md`
- Create: `src/main.lua` (empty-but-valid placeholder, filled in by Task 3)

**Interfaces:**
- Produces: the panel id `"bigmap"` and setting key `"gag_raw_output"` that Tasks 3–5 read via `mud.panel("bigmap")` / `settings.get('gag_raw_output')`.

- [ ] **Step 1: Write `plugin.toml`**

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

- [ ] **Step 2: Write `.gitignore`**

```
.DS_Store
/.claude/
*.mallardx
/.superpowers/
```

- [ ] **Step 3: Write `README.md`**

```markdown
# NukeFire Bigmap

A Mallard plugin for the MUD [NukeFire](https://www.nukefire.org)
(`tdome.nukefire.org`). Captures the Bigmap ASCII block NukeFire prints in
response to `map`/`bigmap` (and automatically after every room look while
Bigmap is on) and renders it as a styled, zoomable grid in a dedicated
panel, with a parsed status bar and an always-visible legend key.

NukeFire has no GMCP map object — see `docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md`
for why this parses the plain-text block instead, and how the variable-length
grid is captured without a fixed-length chain trigger.

## Settings

- **Hide raw Bigmap text in main output** (on by default) — the raw ASCII
  block is gagged from main output since it's shown in the panel. Turn off
  to see both, or just use the in-game `bigmap` command to turn Bigmap off
  entirely.

## Panel

- Status bar: Zone / Room / Vert / Memory / Legend / Route, parsed from the
  block.
- Grid: NukeFire's own glyphs (`@ ■ * X - | ^ v : / = !`), colorized by role.
- Legend key strip, always visible regardless of the in-game `Legend: ON/OFF`.
- Mouse wheel over the grid zooms the font size; the size persists across
  panel reopen/reload.

## Install (dev)

Symlink this directory into Mallard's `plugins-dev/` folder, named after the
plugin id:

\`\`\`sh
ln -s /home/john/dev/mallardx-nukefire-bigmap <mallard_app_data_dir>/plugins-dev/se.broaty.nukefire-bigmap
\`\`\`

Then in Mallard: command palette → **Open Plugins…** → **Reload plugins**.

Note: reloading only refreshes the plugin registry — it doesn't re-attach an
already-loaded plugin to a world that was connected before the plugin
existed. After first install, either reconnect to NukeFire or toggle the
plugin's per-world enabled switch off/on to attach it to a live session.

## Tests

\`\`\`sh
luajit tests/bigmap_parser_test.lua
node   tests/bigmap_render_test.js
\`\`\`
```

- [ ] **Step 4: Write a placeholder `src/main.lua`**

```lua
-- NukeFire Bigmap — filled in by Task 3.
```

- [ ] **Step 5: Verify `plugin.toml` is well-formed TOML**

Run: `python3 -c "import tomllib,sys; tomllib.load(open('plugin.toml','rb')); print('ok')"`
Expected: `ok`

- [ ] **Step 6: Commit**

```bash
git add plugin.toml .gitignore README.md src/main.lua
git commit -m "Scaffold plugin manifest, README, and gitignore"
```

---

### Task 2: `bigmap_parser.lua` state machine (TDD)

**Files:**
- Create: `src/bigmap_parser.lua`
- Test: `tests/bigmap_parser_test.lua`

**Interfaces:**
- Produces (consumed by Task 3's `main.lua`):
  - `bigmap_parser.new() -> parser` — fresh state machine, initial state `"idle"`.
  - `parser:on_header(zone, room, vert, memory, legend) -> consumed (boolean, always true)`
  - `parser:on_route_none() -> consumed (boolean)`
  - `parser:on_route_destination(kind, target, distance) -> consumed (boolean)`
  - `parser:on_route_raw(text) -> consumed (boolean)`
  - `parser:on_legend_line() -> consumed (boolean)`
  - `parser:on_blank() -> consumed (boolean), block (table or nil)`
  - `parser:on_row(text) -> consumed (boolean)`
  - Completed `block` shape: `{ zone: string, room: string, vert: string, memory: "ON"|"OFF", legend: boolean, route: table|nil, rows: array<string> }`. `route` is `nil`, `{kind, target, distance}`, or `{raw}`.

- [ ] **Step 1: Write the failing tests**

Create `tests/bigmap_parser_test.lua`:

```lua
-- Pure-Lua tests for bigmap_parser's state machine.
--
-- Run with: luajit tests/bigmap_parser_test.lua
--
-- bigmap_parser.lua has no host-API dependencies (no mud.*/storage.*/
-- settings.* calls), so a vanilla Lua interpreter is enough.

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

-- ── A full block: legend on, an active destination route, 3 grid rows ──────

local p = bigmap_parser.new()
check("header always consumed", p:on_header(30, 3010, "--", "OFF", "ON"), true)
check("route consumed while armed", p:on_route_destination("destination", "The Radwarren.", 6), true)
check("legend line consumed after route", p:on_legend_line(), true)
check("blank starts grid capture (no block yet)", select(1, p:on_blank()), true)
check("row consumed while capturing", p:on_row("   ■   "), true)
check("row consumed while capturing (2)", p:on_row("   |   "), true)
check("row consumed while capturing (3)", p:on_row("   @   "), true)
local consumed, block = p:on_blank()
check("closing blank consumed", consumed, true)
check_deep("completed block shape", block, {
  zone = "30", room = "3010", vert = "--", memory = "OFF", legend = true,
  route = { kind = "destination", target = "The Radwarren.", distance = 6 },
  rows = { "   ■   ", "   |   ", "   @   " },
})

-- ── No active route, legend off — legend line is skipped entirely ──────────

local p2 = bigmap_parser.new()
p2:on_header(45, 4501, "U", "OFF", "OFF")
check("route-none consumed", p2:on_route_none(), true)
-- No legend line sent (Legend: OFF) — next line is the blank starting the grid.
check("blank starts grid (legend off)", select(1, p2:on_blank()), true)
p2:on_row("x")
local _, block2 = p2:on_blank()
check_deep("block with no route", block2, {
  zone = "45", room = "4501", vert = "U", memory = "OFF", legend = false,
  route = nil, rows = { "x" },
})

-- ── Unrecognized Route: shape falls back to raw text, still advances state ─

local p3 = bigmap_parser.new()
p3:on_header(1, 1, "--", "OFF", "OFF")
check("route raw fallback consumed", p3:on_route_raw("some new future shape"), true)
check("blank starts grid after raw route", select(1, p3:on_blank()), true)
p3:on_row("y")
local _, block3 = p3:on_blank()
check_deep("block with raw route", block3, {
  zone = "1", room = "1", vert = "--", memory = "OFF", legend = false,
  route = { raw = "some new future shape" }, rows = { "y" },
})

-- ── Lines outside an active block must NOT be reported as consumed ─────────
-- This is the critical safety property: main.lua only gags a line when
-- `consumed` is true, and the row/blank patterns match constantly against
-- ordinary game output. If these ever return true while idle, real chat
-- lines and paragraph spacing would get silently eaten from main output.

local idle = bigmap_parser.new()
check("route-none while idle is not consumed", idle:on_route_none(), false)
check("route-destination while idle is not consumed", idle:on_route_destination("destination", "X", 1), false)
check("route-raw while idle is not consumed", idle:on_route_raw("whatever"), false)
check("legend line while idle is not consumed", idle:on_legend_line(), false)
check("row while idle is not consumed", idle:on_row("some ordinary game text"), false)
local idle_consumed, idle_block = idle:on_blank()
check("blank while idle is not consumed", idle_consumed, false)
check("blank while idle produces no block", idle_block, nil)

-- A row is never consumed between header and the grid's opening blank either
-- (state is "route"/"legend"/"blank", never "capturing_grid" yet).
local mid = bigmap_parser.new()
mid:on_header(1, 1, "--", "OFF", "ON")
check("row before route line is not consumed", mid:on_row("Obvious exits:"), false)
mid:on_route_none()
check("row before legend line is not consumed", mid:on_row("A hunk of jerky has been left here."), false)

-- ── A second header mid-capture resets rather than getting stuck ───────────

local reset = bigmap_parser.new()
reset:on_header(1, 1, "--", "OFF", "OFF")
reset:on_route_none()
reset:on_blank()
reset:on_row("stale row from an interrupted block")
check("second header resets state", reset:on_header(2, 2, "U", "OFF", "OFF"), true)
reset:on_route_none()
reset:on_blank()
local _, reset_block = reset:on_blank()
check_deep("reset block has no stale rows", reset_block, {
  zone = "2", room = "2", vert = "U", memory = "OFF", legend = false,
  route = nil, rows = {},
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
Expected: error, e.g. `module 'bigmap_parser' not found` (the file doesn't exist yet).

- [ ] **Step 3: Write `src/bigmap_parser.lua`**

```lua
-- Pure-Lua state machine that classifies NukeFire Bigmap block lines and
-- accumulates a variable-length grid into a completed block. No mud.*/
-- storage.*/settings.* calls — src/main.lua owns the mud.trigger wiring and
-- calls these methods from five trigger callbacks (header/route/legend/
-- blank/row), each already having done its own regex matching.
--
-- Every method returns `consumed` (boolean): whether this line is actually
-- part of an in-progress or completed Bigmap block. main.lua must only gag
-- a line when `consumed` is true — the row (`^.+$`) and blank (`^$`)
-- triggers match constantly against ordinary game output, so gagging
-- unconditionally on "the pattern matched" would eat all main-output text
-- and paragraph spacing.
--
-- States: idle -> route -> (legend ->)? blank -> capturing_grid -> idle
-- (blank appears twice: once to arm grid capture, once to close it).

local M = {}
M.__index = M

function M.new()
  return setmetatable({ state = "idle" }, M)
end

-- Header line always arms a fresh capture (also self-heals: a second header
-- arriving mid-capture discards whatever was buffered instead of erroring).
function M:on_header(zone, room, vert, memory, legend)
  self.state     = "route"
  self.zone      = tostring(zone)
  self.room      = tostring(room)
  self.vert      = vert
  self.memory    = memory
  self.legend_on = (legend == "ON")
  self.route     = nil
  self.rows      = {}
  return true
end

local function advance_past_route(self)
  self.state = self.legend_on and "legend" or "blank"
end

function M:on_route_none()
  if self.state ~= "route" then return false end
  self.route = nil
  advance_past_route(self)
  return true
end

function M:on_route_destination(kind, target, distance)
  if self.state ~= "route" then return false end
  self.route = { kind = kind, target = target, distance = tonumber(distance) }
  advance_past_route(self)
  return true
end

function M:on_route_raw(text)
  if self.state ~= "route" then return false end
  self.route = { raw = text }
  advance_past_route(self)
  return true
end

function M:on_legend_line()
  if self.state ~= "legend" then return false end
  self.state = "blank"
  return true
end

-- Blank lines do double duty: the first one (state "blank") arms grid
-- capture; the next one (state "capturing_grid") closes it and returns the
-- completed block. Any other blank line in ordinary output (state "idle",
-- "route", or "legend") is not consumed.
function M:on_blank()
  if self.state == "blank" then
    self.state = "capturing_grid"
    self.rows  = {}
    return true, nil
  elseif self.state == "capturing_grid" then
    local block = {
      zone = self.zone, room = self.room, vert = self.vert,
      memory = self.memory, legend = self.legend_on,
      route = self.route, rows = self.rows,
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
git commit -m "Add bigmap_parser state machine with unit tests"
```

---

### Task 3: `main.lua` trigger wiring, panel, and gag setting

**Files:**
- Modify: `src/main.lua` (replace Task 1's placeholder)

**Interfaces:**
- Consumes: `bigmap_parser.new()` and the `parser:on_*` methods from Task 2 (exact signatures above).
- Produces: `panel:post("map_block", block)` — the payload Task 4's `ui/bigmap.js` listens for via `panel.on("map_block", ...)`. Also `panel:post("zoom_data", { size = N })` on the panel's `"ready"` message, and `panel:on_message("save_zoom", function(data) ... end)` storing `data.size` — the two ends of the zoom persistence handshake Task 5 implements on the JS side.

- [ ] **Step 1: Write `src/main.lua`**

```lua
-- NukeFire Bigmap — captures NukeFire's plain-text Bigmap block (no GMCP
-- map object exists for this MUD) and renders it in a dedicated panel.
-- See docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md.

local bigmap_parser = require('bigmap_parser')

local panel  = mud.panel("bigmap")
local parser = bigmap_parser.new()

local last_block = nil

local function maybe_gag(m)
  if settings.get('gag_raw_output') then m:gag() end
end

-- Header: "[ BIGMAP ]  Zone: 30  Room: 3010  Vert: --  Memory: OFF  Legend: ON"
mud.trigger([[^\[ BIGMAP \]  Zone: (\d+)  Room: (\d+)  Vert: (\S*)  Memory: (ON|OFF)  Legend: (ON|OFF)$]], function(m)
  parser:on_header(m[1], m[2], m[3], m[4], m[5])
  maybe_gag(m)
end, { name = "bigmap_header" })

-- Route: three shapes in one pattern to avoid any ordering race between
-- separate triggers matching the same line — see the design doc's "why not
-- a chain trigger" note. Group 1 = kind (destination shape only), group 2 =
-- target, group 3 = distance, group 4 = raw fallback text (unrecognized
-- shape). Exactly one of "group 1 populated" / "group 4 populated" / "none
-- populated" (the literal no-route sentence) holds per match.
mud.trigger([[^Route: (?:No GPS destination, anchor, or rally route is active\.|(\S+)  Target: (.+?)  Distance: (\d+) steps?|(.+))$]], function(m)
  local consumed
  if m[1] ~= "" then
    consumed = parser:on_route_destination(m[1], m[2], m[3])
  elseif m[4] ~= "" then
    consumed = parser:on_route_raw(m[4])
  else
    consumed = parser:on_route_none()
  end
  if consumed then maybe_gag(m) end
end, { name = "bigmap_route" })

-- Legend line only appears when the header said "Legend: ON". Its content
-- isn't parsed — the panel draws its own legend key (design doc: "always-
-- visible legend key"). Matching just the stable prefix avoids having to
-- escape the whole literal legend string's regex metacharacters (■ * ^ etc).
mud.trigger([[^@ you  ]], function(m)
  if parser:on_legend_line() then maybe_gag(m) end
end, { name = "bigmap_legend" })

-- Blank line: arms grid capture, then later closes it and yields the block.
-- Blank lines are extremely common in ordinary NukeFire output (paragraph
-- spacing) — parser:on_blank()'s `consumed` return is what keeps this from
-- gagging every blank line in the game when Legend/Memory/etc aren't
-- mid-capture. See the Global Constraints note at the top of this plan.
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
-- "capturing_grid"; see the same Global Constraints note.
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

`main.lua` calls host globals (`mud`, `settings`, `panel`/`storage`) that don't exist outside the Mallard runtime, so it can't be executed standalone — but `loadfile` only compiles/parses without running it, which is enough to catch syntax errors.

Run: `luajit -e "assert(loadfile('src/main.lua')); print('parses ok')"`
Expected: `parses ok`

- [ ] **Step 3: Commit**

```bash
git add src/main.lua
git commit -m "Wire bigmap_parser to mud.trigger, panel, and gag setting"
```

---

### Task 4: Panel rendering — status bar, grid, legend key

**Files:**
- Create: `ui/bigmap_render.js`
- Create: `ui/bigmap.html`
- Create: `ui/bigmap.css`
- Create: `ui/bigmap.js`
- Create: `tests/manual_preview.html`
- Test: `tests/bigmap_render_test.js`

**Interfaces:**
- Consumes: `panel.on("map_block", handler)` payload shape from Task 3 — `{zone, room, vert, memory, legend, route, rows}` (JS side: `route` is `undefined` when NukeFire's `Route:` line said no active route, since Lua's `route = nil` field is dropped entirely from the JSON, not sent as `null`).
- Produces (consumed by Task 5): `GLYPH_ROLES`, `glyphRole(ch)`, `segmentRow(rowText)`, `formatRoute(route)`, `GLYPH_LEGEND` as globals in the browser / `module.exports` under Node (dual export, matching `ui/tab_index.js` in the sibling chat plugin). Task 5 adds `clampZoom`, `ZOOM_MIN`, `ZOOM_MAX`, `ZOOM_DEFAULT` to this same file.

- [ ] **Step 1: Write the failing tests**

Create `tests/bigmap_render_test.js`:

```js
// Pure tests for bigmap_render.js's glyph/row/route formatting.
// Run with: node tests/bigmap_render_test.js
// bigmap_render.js has no DOM dependency, so plain node is enough.
const {
  glyphRole,
  segmentRow,
  formatRoute,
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

// ── glyphRole ───────────────────────────────────────────────────────────
check("player glyph",        glyphRole("@"), "you");
check("room glyph",          glyphRole("■"), "room"); // ■
check("gps glyph",           glyphRole("*"), "gps");
check("dest glyph",          glyphRole("X"), "dest");
check("horizontal connector", glyphRole("-"), "connector");
check("vertical connector",  glyphRole("|"), "connector");
check("one-way up",          glyphRole("^"), "warn");
check("one-way down",        glyphRole("v"), "warn");
check("door colon",          glyphRole(":"), "door");
check("door slash",          glyphRole("/"), "door");
check("door equals",         glyphRole("="), "door");
check("locked",              glyphRole("!"), "locked");
check("space",                glyphRole(" "), "plain");
check("unknown glyph falls back to plain", glyphRole("?"), "plain");

// ── segmentRow: groups consecutive same-role characters ────────────────
check(
  "simple corridor row",
  segmentRow("  ■ - ■  "),
  [
    { role: "plain", text: "  " },
    { role: "room", text: "■" },
    { role: "plain", text: " " },
    { role: "connector", text: "-" },
    { role: "plain", text: " " },
    { role: "room", text: "■" },
    { role: "plain", text: "  " },
  ],
);
check("empty row segments to nothing", segmentRow(""), []);
check(
  "adjacent same-role glyphs merge into one segment",
  segmentRow("::"),
  [{ role: "door", text: "::" }],
);

// ── formatRoute ─────────────────────────────────────────────────────────
check("no route", formatRoute(undefined), "No active route");
check("no route (null)", formatRoute(null), "No active route");
check(
  "destination route, plural steps",
  formatRoute({ kind: "destination", target: "The Radwarren.", distance: 6 }),
  "destination → The Radwarren. (6 steps)",
);
check(
  "destination route, singular step",
  formatRoute({ kind: "destination", target: "Casablanca", distance: 1 }),
  "destination → Casablanca (1 step)",
);
check(
  "raw fallback route",
  formatRoute({ raw: "some new future shape" }),
  "some new future shape",
);

if (failures > 0) {
  console.log(failures + " failure(s)");
  process.exit(1);
} else {
  console.log("all ok");
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `node tests/bigmap_render_test.js`
Expected: error, e.g. `Cannot find module '../ui/bigmap_render.js'`.

- [ ] **Step 3: Write `ui/bigmap_render.js`**

```js
// Pure rendering/formatting logic for the Bigmap panel — no DOM access, so
// it's usable both from the browser (bigmap.js, loaded as a plain global)
// and from node (tests/bigmap_render_test.js, via require()). Dual export
// pattern matches ui/tab_index.js in the sibling nukefire-chat plugin.

// Legend, per NukeFire's in-game "map"/"bigmap" help: "@ you  ■ room
// * gps  X dest  - gps-line  ^v no-link-back  :/= closed  ! locked".
// "-"/"|" cover both plain corridors and gps-path segments (the game reuses
// the same connector glyphs for both), so both map to a single "connector"
// role rather than trying to distinguish gps-path from ordinary corridor.
const GLYPH_ROLE_MAP = {
  "@": "you",
  "■": "room", // ■
  "*": "gps",
  "X": "dest",
  "-": "connector",
  "|": "connector",
  "^": "warn",
  "v": "warn",
  ":": "door",
  "/": "door",
  "=": "door",
  "!": "locked",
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

// `route` is undefined/null (no active route), {kind, target, distance}
// (recognized "Route: destination  Target: X  Distance: N steps" shape —
// kind may also be "anchor"/"rally" per NukeFire's gps help text), or
// {raw} (an unrecognized "Route: ..." shape, shown verbatim).
function formatRoute(route) {
  if (route == null) return "No active route";
  if (route.raw !== undefined) return route.raw;
  const steps = route.distance === 1 ? "step" : "steps";
  return route.kind + " → " + route.target + " (" + route.distance + " " + steps + ")";
}

// Legend key strip content — always shown in the panel regardless of the
// in-game "Legend: ON/OFF" toggle (design doc: "always-visible legend key").
const GLYPH_LEGEND = [
  { glyph: "@", role: "you", label: "you" },
  { glyph: "■", role: "room", label: "room" },
  { glyph: "*", role: "gps", label: "gps route" },
  { glyph: "X", role: "dest", label: "destination" },
  { glyph: "-", role: "connector", label: "corridor" },
  { glyph: "^v", role: "warn", label: "one-way" },
  { glyph: ":/=", role: "door", label: "closed door" },
  { glyph: "!", role: "locked", label: "locked" },
];

if (typeof module !== "undefined" && module.exports) {
  module.exports = { glyphRole, segmentRow, formatRoute, GLYPH_LEGEND };
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `node tests/bigmap_render_test.js`
Expected: every line starts with `ok`, ending with `all ok` and exit code 0.

- [ ] **Step 5: Write `ui/bigmap.css`**

```css
/* Host theme tokens (see src/themes.css in the mallard repo) — the host
   pushes these onto :root as inline styles on iframe ready and on every
   theme change; the values below are first-paint fallbacks only. */
:root {
  --bg:           #0d0d0d;
  --bg-elevated:  #111111;
  --fg:           #dddddd;
  --fg-muted:     #888888;
  --border:       #2a2a2a;
  --accent:       #4ade80;

  /* Custom glyph-role colors — not part of the host vocabulary, so the
     theme push never touches these; picked for contrast against --bg. */
  --glyph-you:       #ffd54a;
  --glyph-room:      #d8d8d8;
  --glyph-gps:       #4ade80;
  --glyph-dest:      #ff6b6b;
  --glyph-connector: #666666;
  --glyph-warn:      #ffa94d;
  --glyph-door:      #66ccff;
  --glyph-locked:    #ff6b6b;
}

* { box-sizing: border-box; }

html, body {
  margin: 0;
  padding: 0;
  height: 100%;
  background: var(--bg);
  color: var(--fg);
  font: 13px/1.4 system-ui, sans-serif;
  overflow: hidden;
}

body {
  display: flex;
  flex-direction: column;
}

.status {
  flex: 0 0 auto;
  padding: 6px 10px;
  background: var(--bg-elevated);
  border-bottom: 1px solid var(--border);
  display: flex;
  flex-wrap: wrap;
  gap: 4px 14px;
  font-size: 12px;
}

.status .field .k { color: var(--fg-muted); margin-right: 4px; }
.status .field .v { color: var(--fg); }

.grid-wrap {
  flex: 1 1 auto;
  overflow: auto;
  padding: 8px;
}

.grid {
  margin: 0;
  font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
  font-size: var(--grid-font-size, 13px);
  line-height: 1.15;
  white-space: pre;
}

/* Unscoped (not `.grid .glyph-you`) — these classes are reused verbatim by
   the legend key strip's swatches (see ui/bigmap.js's buildLegend()), which
   live outside .grid, so the rule must apply in both places. */
.glyph-you       { color: var(--glyph-you);       font-weight: bold; }
.glyph-room      { color: var(--glyph-room); }
.glyph-gps       { color: var(--glyph-gps); }
.glyph-dest      { color: var(--glyph-dest);       font-weight: bold; }
.glyph-connector { color: var(--glyph-connector); }
.glyph-warn      { color: var(--glyph-warn); }
.glyph-door      { color: var(--glyph-door); }
.glyph-locked    { color: var(--glyph-locked); }
.glyph-plain     { color: var(--fg); }

.legend {
  flex: 0 0 auto;
  padding: 6px 10px;
  background: var(--bg-elevated);
  border-top: 1px solid var(--border);
  display: flex;
  flex-wrap: wrap;
  gap: 4px 12px;
  font-size: 11px;
  color: var(--fg-muted);
}

.legend .item .glyph { font-weight: bold; margin-right: 3px; }
```

- [ ] **Step 6: Write `ui/bigmap.html`**

```html
<!doctype html>
<meta charset="utf-8">
<title>Bigmap</title>
<link rel="stylesheet" href="bigmap.css">
<body>
  <div id="status" class="status">
    <span class="field"><span class="k">No map yet</span></span>
  </div>
  <div id="grid-wrap" class="grid-wrap">
    <pre id="grid" class="grid"></pre>
  </div>
  <div id="legend" class="legend"></div>
  <script src="bigmap_render.js" defer></script>
  <script src="bigmap.js" defer></script>
</body>
```

- [ ] **Step 7: Write `ui/bigmap.js`**

```js
// Bigmap panel — iframe-side glue. `window.panel` is injected by the host:
//   - panel.on(name, fn)   — subscribe to Lua -> iframe messages
//   - panel.post(name, fn) — iframe -> Lua
// CSP forbids inline scripts; loaded via <script src="bigmap.js">.
// Pure formatting logic lives in bigmap_render.js (loaded first, as a
// plain global — see its dual Node/browser export).

(function init() {
  const $ = (id) => document.getElementById(id);

  function buildLegend() {
    const el = $("legend");
    el.innerHTML = "";
    for (const entry of GLYPH_LEGEND) {
      const item = document.createElement("span");
      item.className = "item";
      const glyph = document.createElement("span");
      glyph.className = "glyph glyph-" + entry.role;
      glyph.textContent = entry.glyph;
      item.appendChild(glyph);
      item.appendChild(document.createTextNode(entry.label));
      el.appendChild(item);
    }
  }

  function statusField(key, value) {
    const wrap = document.createElement("span");
    wrap.className = "field";
    const k = document.createElement("span");
    k.className = "k";
    k.textContent = key;
    const v = document.createElement("span");
    v.className = "v";
    v.textContent = value;
    wrap.appendChild(k);
    wrap.appendChild(v);
    return wrap;
  }

  function renderStatus(block) {
    const el = $("status");
    el.innerHTML = "";
    el.appendChild(statusField("Zone", block.zone));
    el.appendChild(statusField("Room", block.room));
    el.appendChild(statusField("Vert", block.vert));
    el.appendChild(statusField("Memory", block.memory));
    el.appendChild(statusField("Legend", block.legend ? "ON" : "OFF"));
    el.appendChild(statusField("Route", formatRoute(block.route)));
  }

  function renderGrid(rows) {
    const grid = $("grid");
    grid.innerHTML = "";
    rows.forEach((row, i) => {
      for (const seg of segmentRow(row)) {
        const span = document.createElement("span");
        span.className = "glyph-" + seg.role;
        span.textContent = seg.text;
        grid.appendChild(span);
      }
      if (i < rows.length - 1) grid.appendChild(document.createTextNode("\n"));
    });
  }

  // ── Lua -> iframe ────────────────────────────────────────────────────

  panel.on("map_block", (data) => {
    renderStatus(data);
    renderGrid(data.rows || []);
  });

  buildLegend();
  panel.post("ready", {});
})();
```

- [ ] **Step 8: Write `tests/manual_preview.html`**

A standalone browser test harness (not part of the shipped plugin, not
loaded by Mallard) that mocks `window.panel` and feeds a sample block, for
visually checking the status bar/grid/legend rendering without a running
Mallard instance. Sample rows are trimmed from the real capture at
`/home/john/.local/share/net.mallard.app/logs/nukefire-2/2026-07-16.log`
around `[137]`–`[158]`.

```html
<!doctype html>
<meta charset="utf-8">
<title>Bigmap manual preview</title>
<link rel="stylesheet" href="../ui/bigmap.css">
<body>
  <script>
    // Mock window.panel: capture handlers, log outgoing posts.
    window.panel = {
      _handlers: {},
      on(name, fn) { this._handlers[name] = fn; },
      post(name, data) { console.log("panel.post", name, data); },
    };
  </script>
  <div id="status" class="status"></div>
  <div id="grid-wrap" class="grid-wrap">
    <pre id="grid" class="grid"></pre>
  </div>
  <div id="legend" class="legend"></div>
  <script src="../ui/bigmap_render.js"></script>
  <script src="../ui/bigmap.js"></script>
  <script>
    // bigmap.js's init() already ran (non-deferred, loaded after the mock).
    window.panel._handlers["map_block"]({
      zone: "30", room: "3010", vert: "--", memory: "OFF", legend: true,
      route: { kind: "destination", target: "The Radwarren.", distance: 6 },
      rows: [
        "                         ■                                         ",
        "                         |                                         ",
        "                     * - * - ■ - ■                                 ",
        "                         |                                         ",
        "                     ■ - * - ■                                     ",
        "                         |                                         ",
        "              ■ = ■ - ■ - @ - ■ - ■                                 ",
        "                         |                                         ",
        "                  ■ - ■ - ■ - ■ - ■                             ",
        "                         |   |                                     ",
        "                     ■ - ■   ■                                     ",
        "                         |                                         ",
        "                         ■                                         ",
      ],
    });
  </script>
</body>
```

- [ ] **Step 9: Open the manual preview and confirm rendering**

Run: `python3 -m http.server 8123 --directory .` (from the repo root), then
open `http://localhost:8123/tests/manual_preview.html` in a browser.

Expected: a status bar reading `Zone 30 · Room 3010 · Vert -- · Memory OFF
· Legend ON · Route destination → The Radwarren. (6 steps)`; a monospace
grid below it with `■` in the room color, `@` bold in the player color, `*`
in the gps color, and `|`/`-` connectors in a muted color; a legend strip
along the bottom showing all 8 entries. Stop the server afterward
(`Ctrl+C`).

- [ ] **Step 10: Commit**

```bash
git add ui/bigmap_render.js ui/bigmap.html ui/bigmap.css ui/bigmap.js \
        tests/bigmap_render_test.js tests/manual_preview.html
git commit -m "Add Bigmap panel: status bar, colorized grid, legend key"
```

---

### Task 5: Zoom (mouse wheel + persistence)

**Files:**
- Modify: `ui/bigmap_render.js` (add zoom helpers)
- Modify: `ui/bigmap.js` (wheel handler, apply/persist zoom)
- Modify: `tests/bigmap_render_test.js` (add zoom tests)
- Modify: `tests/manual_preview.html` (exercise zoom in the mock)

**Interfaces:**
- Consumes: `panel.on("zoom_data", handler)` payload `{ size: number }` and `panel:on_message("save_zoom", ...)` from Task 3's `main.lua`.
- Produces: `clampZoom(value)`, `ZOOM_MIN`, `ZOOM_MAX`, `ZOOM_DEFAULT` added to `ui/bigmap_render.js`'s exports.

- [ ] **Step 1: Write the failing test additions**

Append to `tests/bigmap_render_test.js` (before the `if (failures > 0)` block at the end — re-require to pick up the new exports):

```js
const { clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT } = require("../ui/bigmap_render.js");

// ── clampZoom ──────────────────────────────────────────────────────────
check("clamp within range is unchanged", clampZoom(16), 16);
check("clamp below min snaps to min", clampZoom(ZOOM_MIN - 5), ZOOM_MIN);
check("clamp above max snaps to max", clampZoom(ZOOM_MAX + 5), ZOOM_MAX);
check("clamp at exact min is unchanged", clampZoom(ZOOM_MIN), ZOOM_MIN);
check("clamp at exact max is unchanged", clampZoom(ZOOM_MAX), ZOOM_MAX);
check("default is within [min, max]", ZOOM_DEFAULT >= ZOOM_MIN && ZOOM_DEFAULT <= ZOOM_MAX, true);
```

- [ ] **Step 2: Run the tests to verify the new ones fail**

Run: `node tests/bigmap_render_test.js`
Expected: the new `clampZoom`/`ZOOM_MIN`/etc checks fail (`undefined` vs expected), since `bigmap_render.js` doesn't export them yet. (Note: `require` caches by path, so the second `require("../ui/bigmap_render.js")` call reuses the same module object as the first — this is fine, it's one module with all its exports.)

- [ ] **Step 3: Add zoom helpers to `ui/bigmap_render.js`**

Add above the `module.exports` line:

```js
const ZOOM_MIN = 9;
const ZOOM_MAX = 28;
const ZOOM_DEFAULT = 13;

function clampZoom(value) {
  return Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, value));
}
```

Update the `module.exports` line to:

```js
if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    glyphRole, segmentRow, formatRoute, GLYPH_LEGEND,
    clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT,
  };
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `node tests/bigmap_render_test.js`
Expected: every line starts with `ok`, ending with `all ok` and exit code 0.

- [ ] **Step 5: Wire zoom into `ui/bigmap.js`**

Replace the file's final two lines (`buildLegend(); panel.post("ready",
{});`) and the `panel.on("map_block", ...)` registration above them with the
zoom setup plus a single relocated copy of that registration, so the full
`ui/bigmap.js` reads:

```js
// Bigmap panel — iframe-side glue. `window.panel` is injected by the host:
//   - panel.on(name, fn)   — subscribe to Lua -> iframe messages
//   - panel.post(name, fn) — iframe -> Lua
// CSP forbids inline scripts; loaded via <script src="bigmap.js">.
// Pure formatting logic lives in bigmap_render.js (loaded first, as a
// plain global — see its dual Node/browser export).

(function init() {
  const $ = (id) => document.getElementById(id);

  function buildLegend() {
    const el = $("legend");
    el.innerHTML = "";
    for (const entry of GLYPH_LEGEND) {
      const item = document.createElement("span");
      item.className = "item";
      const glyph = document.createElement("span");
      glyph.className = "glyph glyph-" + entry.role;
      glyph.textContent = entry.glyph;
      item.appendChild(glyph);
      item.appendChild(document.createTextNode(entry.label));
      el.appendChild(item);
    }
  }

  function statusField(key, value) {
    const wrap = document.createElement("span");
    wrap.className = "field";
    const k = document.createElement("span");
    k.className = "k";
    k.textContent = key;
    const v = document.createElement("span");
    v.className = "v";
    v.textContent = value;
    wrap.appendChild(k);
    wrap.appendChild(v);
    return wrap;
  }

  function renderStatus(block) {
    const el = $("status");
    el.innerHTML = "";
    el.appendChild(statusField("Zone", block.zone));
    el.appendChild(statusField("Room", block.room));
    el.appendChild(statusField("Vert", block.vert));
    el.appendChild(statusField("Memory", block.memory));
    el.appendChild(statusField("Legend", block.legend ? "ON" : "OFF"));
    el.appendChild(statusField("Route", formatRoute(block.route)));
  }

  function renderGrid(rows) {
    const grid = $("grid");
    grid.innerHTML = "";
    rows.forEach((row, i) => {
      for (const seg of segmentRow(row)) {
        const span = document.createElement("span");
        span.className = "glyph-" + seg.role;
        span.textContent = seg.text;
        grid.appendChild(span);
      }
      if (i < rows.length - 1) grid.appendChild(document.createTextNode("\n"));
    });
  }

  // ── Zoom: mouse wheel over the grid steps the font size, clamped and
  // persisted via storage (main.lua's "save_zoom"/"zoom_data" handshake). ──

  let zoomSize = ZOOM_DEFAULT;

  function applyZoom(size) {
    zoomSize = clampZoom(size);
    document.documentElement.style.setProperty("--grid-font-size", zoomSize + "px");
  }

  $("grid-wrap").addEventListener("wheel", (e) => {
    e.preventDefault();
    applyZoom(zoomSize + (e.deltaY < 0 ? 1 : -1));
    panel.post("save_zoom", { size: zoomSize });
  }, { passive: false });

  panel.on("zoom_data", (data) => {
    if (data && typeof data.size === "number") applyZoom(data.size);
  });

  // ── Lua -> iframe ────────────────────────────────────────────────────

  panel.on("map_block", (data) => {
    renderStatus(data);
    renderGrid(data.rows || []);
  });

  applyZoom(ZOOM_DEFAULT);
  buildLegend();
  panel.post("ready", {});
})();
```

- [ ] **Step 6: Add a zoom exercise to `tests/manual_preview.html`**

Add before the closing `</body>` tag, after the existing `map_block` mock call:

```html
  <script>
    // Exercise zoom: simulate two wheel-up steps on the grid.
    const gridWrap = document.getElementById("grid-wrap");
    gridWrap.dispatchEvent(new WheelEvent("wheel", { deltaY: -100, bubbles: true, cancelable: true }));
    gridWrap.dispatchEvent(new WheelEvent("wheel", { deltaY: -100, bubbles: true, cancelable: true }));
  </script>
```

- [ ] **Step 7: Re-open the manual preview and confirm zoom**

Run: `python3 -m http.server 8123 --directory .` (from the repo root), open
`http://localhost:8123/tests/manual_preview.html`, and check the browser
console.

Expected: the grid's font size is visibly larger than the Task 4 preview
(two wheel-up steps from `ZOOM_DEFAULT=13` → `15`), and the console shows
two `panel.post save_zoom {size: 14}` / `{size: 15}` log lines. Manually
scroll the mouse wheel over the grid in both directions and confirm the
font size responds live and stays within roughly 9–28px. Stop the server
afterward (`Ctrl+C`).

- [ ] **Step 8: Commit**

```bash
git add ui/bigmap_render.js ui/bigmap.js tests/bigmap_render_test.js tests/manual_preview.html
git commit -m "Add wheel-driven zoom with persisted font size"
```

---

### Task 6: Live verification in Mallard against NukeFire

**Files:** none (manual verification only — this task exercises the whole
plugin end-to-end against the real MUD, which is out of reach for automated
tests in this environment).

**Interfaces:** none produced; this is the terminal task.

- [ ] **Step 1: Symlink the plugin into Mallard's dev plugins folder**

Run:
```bash
ln -s /home/john/dev/mallardx-nukefire-bigmap /home/john/.local/share/net.mallard.app/plugins-dev/se.broaty.nukefire-bigmap
```

- [ ] **Step 2: Load the plugin and connect to NukeFire**

In Mallard: command palette → **Open Plugins…** → **Reload plugins**, then
connect (or reconnect) to `tdome.nukefire.org`. Per the README's dev-link
note, reconnect (or toggle the plugin's per-world enabled switch) if it was
already connected before the plugin was installed.

- [ ] **Step 3: Verify the Bigmap panel opens and renders**

Send `bigmap` (or `map`) in-game. Confirm:
- The Bigmap panel appears docked to the right of output.
- The status bar shows the current Zone/Room/Vert/Memory/Legend/Route.
- The grid renders with colorized glyphs matching the legend strip at the
  bottom of the panel.
- Move one room (e.g. a cardinal direction) and confirm the panel updates
  automatically (Bigmap re-renders on every room look while it's on).

- [ ] **Step 4: Verify gagging**

With **Hide raw Bigmap text in main output** on (default), confirm the raw
`[ BIGMAP ]` ASCII block no longer appears in main output, while ordinary
room descriptions, chat, and combat text are all still visible and blank
lines between them still render as blank lines (i.e., nothing outside an
actual Bigmap block got eaten). Then open the plugin's settings (gear
icon/command palette → plugin settings) and turn the setting off; confirm
the raw block reappears in main output alongside the panel.

- [ ] **Step 5: Verify zoom persistence**

Scroll the mouse wheel over the grid to change its size, then reload the
plugin (command palette → **Open Plugins…** → **Reload plugins**) or close
and reopen the panel. Confirm the grid comes back at the same zoomed size
rather than resetting to default.

- [ ] **Step 6: Verify `map memory`/`map legend` toggles don't break capture**

In-game, run `map legend off`, then move a room and confirm the panel still
updates correctly (no legend line present in that case). Run `map legend
on` and `map memory on`/`map memory off` and confirm the panel keeps
tracking correctly through each toggle.

- [ ] **Step 7: Final commit**

If any of the above steps surfaced a fix, commit it now with a message
describing what live testing caught. If everything worked as designed with
no changes needed, this step is a no-op — the plugin is complete as of
Task 5's commit.
