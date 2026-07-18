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
