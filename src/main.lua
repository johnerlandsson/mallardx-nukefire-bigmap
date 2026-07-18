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
