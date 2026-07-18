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

-- ── GPS line word-wrap: state recovers instead of getting stuck ────────────

local p5 = bigmap_parser.new()
p5:on_header("Tek Angeles")
p5:on_fields(30, 3001, "↑↓", "OFF")
check("gps wrapped consumed while armed", p5:on_gps_wrapped(), true)
check("next consumed after gps wrapped", p5:on_next("→", "east", 5), true)
check("legend consumed after wrapped gps + next", p5:on_legend_line(), true)
check("blank starts grid after wrapped gps recovery", select(1, p5:on_blank()), true)
p5:on_row("w")
local _, block5 = p5:on_blank()
check_deep("block recovers with placeholder gps after wrap", block5, {
  zone = "30", room = "3001", vertical = "↑↓", memory = "OFF", area_name = "Tek Angeles",
  gps = { raw = "(wrapped; target unavailable)", next_glyph = "→", next_word = "east", distance = 5 },
  rows = { "w" },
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
check("gps-wrapped while idle is not consumed", idle:on_gps_wrapped(), false)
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
