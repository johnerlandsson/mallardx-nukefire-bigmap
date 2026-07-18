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

-- v2's server sometimes wraps a long GPS line across two terminal rows
-- (confirmed in live data: "GPS: " truncated with nothing following, the
-- continuation arriving as a separate, unprefixed line). The continuation
-- can't be reliably reconstructed, so this drops the destination/target
-- text but still advances to await the Next line — recovering the rest
-- of the block (including the grid) instead of leaving state stuck at
-- "gps" until the next header, which would otherwise leak the whole
-- remaining block (Next line, legend, every grid row, closing blank)
-- ungagged with nothing ever posted to the panel.
function M:on_gps_wrapped()
  if self.state ~= "gps" then return false end
  self.gps   = { raw = "(wrapped; target unavailable)" }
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
