-- Pure-Lua tests for bigmap_parser's state machine, targeting NukeFire's v1
-- Bigmap block shape (the plugin was briefly switched to v2 on 2026-07-18,
-- but NukeFire reverted server-side to v1 on 2026-07-19 — see the design
-- doc's "Addendum: reverted to v1" section). GPS/route status is not
-- tracked here — it comes from the Char.GPS GMCP packet instead (see the
-- design spec's "Addendum: Char.GPS via GMCP" section), so the Route: line
-- is just a generic "consume and stay" line.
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

-- ── A full block: legend on, three grid rows ────────────────────────────────

local p = bigmap_parser.new()
check("header always consumed", p:on_header(30, 3010, "--", "OFF", "ON"), true)
check("route line consumed (content ignored)", p:on_route_line(), true)
check("legend line consumed (content ignored)", p:on_legend_line(), true)
check("blank starts grid capture (no block yet)", select(1, p:on_blank()), true)
p:on_row("   ■   ")
p:on_row("   |   ")
p:on_row("   @   ")
local consumed, block = p:on_blank()
check("closing blank consumed", consumed, true)
check_deep("completed block shape", block, {
  zone = "30", room = "3010", vertical = "--", memory = "OFF",
  rows = { "   ■   ", "   |   ", "   @   " },
})

-- ── Legend off — legend line is never sent, blank comes straight after route ─

local p2 = bigmap_parser.new()
p2:on_header(45, 4501, "U", "OFF", "OFF")
check("route line consumed (legend off)", p2:on_route_line(), true)
check("legend line not expected/consumed when legend is off", p2:on_legend_line(), false)
check("blank starts grid capture (legend off)", select(1, p2:on_blank()), true)
p2:on_row("■")
local _, block2 = p2:on_blank()
check_deep("block with legend off", block2, {
  zone = "45", room = "4501", vertical = "U", memory = "OFF",
  rows = { "■" },
})

-- ── Lines outside an active block must NOT be reported as consumed ─────────
-- This is the critical safety property: main.lua only gags a line when
-- `consumed` is true, and the row/blank patterns match constantly against
-- ordinary game output.

local idle = bigmap_parser.new()
check("route line while idle is not consumed", idle:on_route_line(), false)
check("legend line while idle is not consumed", idle:on_legend_line(), false)
check("row while idle is not consumed", idle:on_row("some ordinary game text"), false)
local idle_consumed, idle_block = idle:on_blank()
check("blank while idle is not consumed", idle_consumed, false)
check("blank while idle produces no block", idle_block, nil)

-- A row is never consumed between header and the grid's opening blank either.
local mid = bigmap_parser.new()
mid:on_header(1, 1, "--", "OFF", "ON")
check("row before route line is not consumed", mid:on_row("Obvious exits:"), false)
mid:on_route_line()
check("row before legend/blank is not consumed", mid:on_row("A hunk of jerky has been left here."), false)

-- ── A second header mid-capture resets rather than getting stuck ───────────

local reset = bigmap_parser.new()
reset:on_header(1, 1, "--", "OFF", "OFF")
reset:on_route_line()
reset:on_blank()
reset:on_row("■ - ■") -- stale row from the interrupted block, discarded below
check("second header resets state", reset:on_header(2, 2, "U", "OFF", "OFF"), true)
reset:on_route_line()
reset:on_blank()
reset:on_row("■")
local _, reset_block = reset:on_blank()
check_deep("reset block has no stale rows", reset_block, {
  zone = "2", room = "2", vertical = "U", memory = "OFF",
  rows = { "■" },
})

-- ── A stray meta-looking line arriving mid-grid-capture must not be
-- absorbed as a grid row, and a blank before any real row must not close
-- the block early — both are cheap, general safety nets against the class
-- of ordering hazard confirmed in a real v2 capture
-- (nukefire-2/2026-07-18.log lines 106676-106679, where a legend line
-- landed after the grid-opening blank instead of before it and got
-- absorbed as a bogus row).

local guarded = bigmap_parser.new()
guarded:on_header(323, 32303, "--", "OFF", "ON")
guarded:on_route_line()
guarded:on_legend_line()
guarded:on_blank() -- arms capture
check("a letter-containing line mid-grid-capture is not appended as a row",
  guarded:on_row("@ you  ■ room  * gps  X dest  - gps-line  ^v<> no-link-back  :/= closed  ! locked"),
  false)
local premature_consumed, premature_block = guarded:on_blank()
check("blank with zero rows captured stays armed instead of closing early", premature_consumed, true)
check("blank with zero rows captured yields no block yet", premature_block, nil)
guarded:on_row("                     ■ - ■ - @ - ■ - ■")
guarded:on_row("                                     |")
guarded:on_row("                                     ■")
local _, guarded_block = guarded:on_blank()
check_deep("real grid rows still captured after the guarded lines", guarded_block, {
  zone = "323", room = "32303", vertical = "--", memory = "OFF",
  rows = {
    "                     ■ - ■ - @ - ■ - ■",
    "                                     |",
    "                                     ■",
  },
})

-- ── A grid row itself can word-wrap mid-line ────────────────────────────────
-- Confirmed in a real capture (nukefire-2/2026-07-20.log lines 14443-14444):
-- a row wide enough to hit the terminal's wrap column split into
-- "              ■ = ■ " and "- ■ - @ - ■ - ■                                 "
-- on the next line. The wrapped-to fragment starts with (almost) no leading
-- whitespace, unlike every genuine row NukeFire sends (its grid is drawn on
-- a wide, padded virtual canvas -- see ui/bigmap_render.js's dedentRows
-- comment), which is what let the corrupted fragment throw off dedentRows's
-- shared-margin calculation and shove the whole map (including "@") far to
-- the left. Concatenating the fragment onto the previous row reconstructs
-- the original line exactly, same principle as the header/fields wrap fixes.

local row_wrap = bigmap_parser.new()
row_wrap:on_header(30, 3010, "--", "OFF", "OFF")
row_wrap:on_route_line()
row_wrap:on_blank() -- arms capture
row_wrap:on_row("                     ■                                         ")
row_wrap:on_row("                     |                                         ")
row_wrap:on_row("                 ■ - ■ - ■ - ■                                 ")
row_wrap:on_row("                     |                                         ")
row_wrap:on_row("                 ■ - ■ - ■                                     ")
row_wrap:on_row("                     |                                         ")
row_wrap:on_row("              ■ = ■ ")
check("a row with no leading whitespace is merged into the previous row, not appended as a new one",
  row_wrap:on_row("- ■ - @ - ■ - ■                                 "),
  true)
local _, row_wrap_block = row_wrap:on_blank()
check_deep("wrapped row is reassembled in place, row count unchanged", row_wrap_block, {
  zone = "30", room = "3010", vertical = "--", memory = "OFF",
  rows = {
    "                     ■                                         ",
    "                     |                                         ",
    "                 ■ - ■ - ■ - ■                                 ",
    "                     |                                         ",
    "                 ■ - ■ - ■                                     ",
    "                     |                                         ",
    "              ■ = ■ - ■ - @ - ■ - ■                                 ",
  },
})

-- The very first row of a grid has no previous row to merge into, even if
-- it happens to start flush left (a legitimately tiny/edge-of-canvas map) --
-- must not error or get dropped.
local first_row_flush_left = bigmap_parser.new()
first_row_flush_left:on_header(1, 1, "--", "OFF", "OFF")
first_row_flush_left:on_route_line()
first_row_flush_left:on_blank()
check("a flush-left first row is still inserted normally",
  first_row_flush_left:on_row("@"), true)
local _, first_row_block = first_row_flush_left:on_blank()
check_deep("flush-left first row is not lost", first_row_block, {
  zone = "1", room = "1", vertical = "--", memory = "OFF",
  rows = { "@" },
})

if failures > 0 then
  io.write(failures .. " failure(s)\n")
  os.exit(1)
else
  io.write("all ok\n")
end
