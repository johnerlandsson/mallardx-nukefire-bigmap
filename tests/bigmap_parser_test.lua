-- Pure-Lua tests for bigmap_parser's state machine. GPS/route status is no
-- longer tracked here — it comes from the Char.GPS GMCP packet instead
-- (see docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md's
-- "Addendum: Char.GPS via GMCP" section), so the GPS/Next lines are just
-- generic "consume and stay" lines now.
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

-- ── A full block: GPS line, Next line, and legend line all present ─────────

local p = bigmap_parser.new()
check("header always consumed", p:on_header("Tek Angeles"), true)
check("fields consumed while armed", p:on_fields(30, 3010, "—", "OFF"), true)
check("gps line consumed (content ignored)", p:on_meta_line(), true)
check("next line consumed (content ignored)", p:on_meta_line(), true)
check("legend line consumed (content ignored)", p:on_meta_line(), true)
check("blank starts grid capture (no block yet)", select(1, p:on_blank()), true)
p:on_row("   ■   ")
p:on_row("   |   ")
p:on_row("   @   ")
local consumed, block = p:on_blank()
check("closing blank consumed", consumed, true)
check_deep("completed block shape", block, {
  zone = "30", room = "3010", vertical = "—", memory = "OFF", area_name = "Tek Angeles",
  rows = { "   ■   ", "   |   ", "   @   " },
})

-- ── Minimal block: zero meta lines (GPS/Next/legend) consumed at all ───────
-- The state machine doesn't need to know which of them NukeFire actually
-- sent, since their content isn't parsed here anymore — any combination
-- (zero, one, two, or three of them) reaches the same "meta" state and the
-- same blank-starts-the-grid transition.

local p2 = bigmap_parser.new()
p2:on_header("Spider Swamp")
p2:on_fields(19, 1956, "—", "OFF")
check("blank starts grid with zero meta lines consumed", select(1, p2:on_blank()), true)
p2:on_row("x")
local _, block2 = p2:on_blank()
check_deep("block with no meta lines", block2, {
  zone = "19", room = "1956", vertical = "—", memory = "OFF", area_name = "Spider Swamp",
  rows = { "x" },
})

-- ── Lines outside an active block must NOT be reported as consumed ─────────
-- This is the critical safety property: main.lua only gags a line when
-- `consumed` is true, and the row/blank patterns match constantly against
-- ordinary game output.

local idle = bigmap_parser.new()
check("fields while idle is not consumed", idle:on_fields(1, 1, "—", "OFF"), false)
check("meta line while idle is not consumed", idle:on_meta_line(), false)
check("row while idle is not consumed", idle:on_row("some ordinary game text"), false)
local idle_consumed, idle_block = idle:on_blank()
check("blank while idle is not consumed", idle_consumed, false)
check("blank while idle produces no block", idle_block, nil)

-- A row is never consumed between header and the grid's opening blank either.
local mid = bigmap_parser.new()
mid:on_header("Tek Angeles")
check("row before fields line is not consumed", mid:on_row("Obvious exits:"), false)
mid:on_fields(1, 1, "—", "OFF")
check("row before meta/blank is not consumed", mid:on_row("An official looking sign is posted here"), false)

-- ── A second header mid-capture resets rather than getting stuck ───────────

local reset = bigmap_parser.new()
reset:on_header("Tek Angeles")
reset:on_fields(1, 1, "—", "OFF")
reset:on_blank()
reset:on_row("stale row from an interrupted block")
check("second header resets state", reset:on_header("Spider Swamp"), true)
reset:on_fields(2, 2, "↑↓", "OFF")
reset:on_blank()
local _, reset_block = reset:on_blank()
check_deep("reset block has no stale rows", reset_block, {
  zone = "2", room = "2", vertical = "↑↓", memory = "OFF", area_name = "Spider Swamp",
  rows = {},
})

if failures > 0 then
  io.write(failures .. " failure(s)\n")
  os.exit(1)
else
  io.write("all ok\n")
end
