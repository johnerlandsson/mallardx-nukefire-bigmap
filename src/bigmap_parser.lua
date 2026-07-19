-- Pure-Lua state machine that classifies NukeFire Bigmap block lines and
-- accumulates a variable-length grid into a completed block. No mud.*/
-- storage.*/settings.*/gmcp.* calls — src/main.lua owns the mud.trigger/
-- gmcp.on wiring and calls these methods from trigger callbacks, each
-- already having done its own regex matching.
--
-- GPS/route status is NOT tracked here: it comes from the Char.GPS GMCP
-- packet instead (structured JSON, immune to the display-text word-wrap
-- that plain-text GPS/Next line parsing was vulnerable to — see the
-- design spec's "Addendum: Char.GPS via GMCP" section). The GPS: and
-- Next: lines are still consumed here (so main.lua can gag them), but
-- their content is ignored.
--
-- Every method returns `consumed` (boolean): whether this line is
-- actually part of an in-progress or completed Bigmap block. main.lua
-- must only gag a line when `consumed` is true — the row (`^.+$`) and
-- blank (`^$`) triggers match constantly against ordinary game output.
--
-- States: idle -> fields -> meta -> capturing_grid -> idle. "meta" covers
-- zero or more of the GPS line, Next line, and legend line, in whatever
-- combination NukeFire happens to send (each is independently optional
-- from this state machine's point of view, since none of their content is
-- parsed anymore) — all three are generic "consume and stay" lines that
-- leave state at "meta", converging on the same grid-opening blank.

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
  self.rows      = {}
  return true
end

function M:on_fields(zone, room, vertical, memory)
  if self.state ~= "fields" then return false end
  self.zone     = tostring(zone)
  self.room     = tostring(room)
  self.vertical = vertical
  self.memory   = memory
  self.state    = "meta"
  return true
end

-- Consumes a GPS line, a Next line, or a legend line — main.lua wires all
-- three trigger patterns to this same method, since none of them need to
-- leave any data behind anymore.
function M:on_meta_line()
  if self.state ~= "meta" then return false end
  return true
end

-- Blank lines do double duty: from "meta" it arms grid capture; from
-- "capturing_grid" it closes the block and returns it. Any other blank
-- line in ordinary output (state "idle" or "fields") is not consumed.
function M:on_blank()
  if self.state == "meta" then
    self.state = "capturing_grid"
    self.rows  = {}
    return true, nil
  elseif self.state == "capturing_grid" then
    local block = {
      zone = self.zone, room = self.room, vertical = self.vertical,
      memory = self.memory, area_name = self.area_name, rows = self.rows,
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
