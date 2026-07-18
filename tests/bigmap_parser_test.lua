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
