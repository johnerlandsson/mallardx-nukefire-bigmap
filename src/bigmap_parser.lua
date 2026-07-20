-- Pure-Lua state machine that classifies NukeFire Bigmap block lines and
-- accumulates a variable-length grid into a completed block. No mud.*/
-- storage.*/settings.*/gmcp.* calls — src/main.lua owns the mud.trigger/
-- gmcp.on wiring and calls these methods from trigger callbacks, each
-- already having done its own regex matching.
--
-- Targets NukeFire's v1 Bigmap block shape (the plugin briefly ran a v2
-- parser from 2026-07-18, but NukeFire reverted server-side to v1 on
-- 2026-07-19 — see the design doc's "Addendum: reverted to v1" section for
-- the full v2 shape/glyphs, kept there for reference in case NukeFire
-- switches back).
--
-- GPS/route status is NOT tracked here: it comes from the Char.GPS GMCP
-- packet instead (structured JSON, immune to the display-text word-wrap
-- that plain-text Route-line parsing would be vulnerable to — see the
-- design spec's "Addendum: Char.GPS via GMCP" section, which predates the
-- v1/v2 format flip and applies unchanged to either). The Route: line is
-- still consumed here (so main.lua can gag it), but its content is ignored.
--
-- Every method returns `consumed` (boolean): whether this line is
-- actually part of an in-progress or completed Bigmap block. main.lua
-- must only gag a line when `consumed` is true — the row (`^.+$`) and
-- blank (`^$`) triggers match constantly against ordinary game output.
--
-- States: idle -> route -> (legend ->)? meta -> capturing_grid -> idle.
-- "legend" is skipped when the header said "Legend: OFF".

local M = {}
M.__index = M

function M.new()
  return setmetatable({ state = "idle" }, M)
end

-- Header line always arms a fresh capture (also self-heals: a second header
-- arriving mid-capture discards whatever was buffered instead of erroring).
-- Carries Zone/Room/Vertical/Memory/Legend all on one line — v1 has no
-- separate area name (that was a v2-only addition).
function M:on_header(zone, room, vertical, memory, legend)
  self.state     = "route"
  self.zone      = tostring(zone)
  self.room      = tostring(room)
  self.vertical  = vertical
  self.memory    = memory
  self.legend_on = (legend == "ON")
  self.rows      = {}
  return true
end

-- Consumes the Route: line — content ignored, Char.GPS GMCP is the data
-- source instead. Moves to "legend" if the header said Legend: ON, else
-- straight to "meta" (grid-arming) since no legend line is coming.
function M:on_route_line()
  if self.state ~= "route" then return false end
  self.state = self.legend_on and "legend" or "meta"
  return true
end

-- Legend line: only expected (and only consumed) when the header said
-- Legend: ON. Content isn't parsed — the panel draws its own legend key.
function M:on_legend_line()
  if self.state ~= "legend" then return false end
  self.state = "meta"
  return true
end

-- Blank lines do double duty: from "meta" it arms grid capture; from
-- "capturing_grid" it closes the block and returns it. Any other blank
-- line in ordinary output (state "idle", "route", or "legend") is not
-- consumed.
function M:on_blank()
  if self.state == "meta" then
    self.state = "capturing_grid"
    self.rows  = {}
    return true, nil
  elseif self.state == "capturing_grid" then
    -- A blank before any real row has arrived is spurious, not the grid's
    -- closing blank -- no real render is ever zero rows (even a dead-end
    -- room shows "@"), so stay armed and keep waiting instead of yielding
    -- an empty block. (Confirmed necessary for this exact hazard under the
    -- v2 parser; kept here as a cheap, general safety net.)
    if #self.rows == 0 then
      return true, nil
    end
    local block = {
      zone = self.zone, room = self.room, vertical = self.vertical,
      memory = self.memory, rows = self.rows,
    }
    self.state = "idle"
    return true, block
  end
  return false, nil
end

-- Grid rows are built only from box-drawing glyphs and spaces -- NukeFire
-- never puts Latin letters in one. A line containing letters that shows up
-- while capturing a grid is a stray meta/status line arriving out of order,
-- not a real row, so it must not be appended. (Confirmed necessary for this
-- exact hazard under the v2 parser; kept here as a cheap, general safety
-- net.)
--
-- A row can also word-wrap mid-line when it's wider than the terminal
-- (confirmed in a real capture: nukefire-2/2026-07-20.log lines 14443-
-- 14444) -- NukeFire draws every row on a wide, padded virtual canvas (see
-- ui/bigmap_render.js's dedentRows comment), so a genuine row always starts
-- with either significant leading whitespace or nothing at all. A "row"
-- with no leading whitespace is therefore the wrapped-to tail of the
-- previous row, not a new one -- concatenating it back on reconstructs the
-- original line exactly, the same reassembly principle as the header/fields
-- wrap fixes.
function M:on_row(text)
  if self.state ~= "capturing_grid" then return false end
  if text:match("%a") then return false end
  if #self.rows > 0 and text:sub(1, 1) ~= " " then
    self.rows[#self.rows] = self.rows[#self.rows] .. text
    return true
  end
  table.insert(self.rows, text)
  return true
end

return M
