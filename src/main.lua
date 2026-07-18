-- NukeFire Bigmap — captures NukeFire's plain-text Bigmap block (no GMCP
-- map object exists for this MUD) and renders it in a dedicated panel.
-- v2 format (in effect since 2026-07-18) — see
-- docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md's "Addendum:
-- NukeFire format change" section.

local bigmap_parser = require('bigmap_parser')

local panel  = mud.panel("bigmap")
local parser = bigmap_parser.new()

local last_block = nil

local function maybe_gag(m)
  if settings.get('gag_raw_output') then m:gag() end
end

-- Header: "[ BIGMAP ] Tek Angeles" — just the area name; v2 dropped the
-- Zone/Room/Vert/Memory/Legend fields v1 carried on this line.
mud.trigger([[^\[ BIGMAP \] (.+)$]], function(m)
  parser:on_header(m[1])
  maybe_gag(m)
end, { name = "bigmap_header" })

-- Fields: "Zone: 30  Room: 3010  Vertical: —  Memory: OFF" — new line, not
-- present in v1 (those fields lived on the header line there).
mud.trigger([[^Zone: (\d+)  Room: (\d+)  Vertical: (\S*)  Memory: (ON|OFF)$]], function(m)
  if parser:on_fields(m[1], m[2], m[3], m[4]) then maybe_gag(m) end
end, { name = "bigmap_fields" })

-- GPS: "GPS: inactive" or "GPS: destination  Target: <name>" (replaces v1's
-- "Route: ..."; no Distance field on this line anymore — it moved to the
-- Next line below). Three shapes in one pattern to avoid any ordering race
-- between separate triggers matching the same line.
mud.trigger([[^GPS: (?:inactive|(\S+)  Target: (.+)|(.+))$]], function(m)
  local consumed
  if m[1] ~= "" then
    consumed = parser:on_gps_destination(m[1], m[2])
  elseif m[3] ~= "" then
    consumed = parser:on_gps_raw(m[3])
  else
    consumed = parser:on_gps_inactive()
  end
  if consumed then maybe_gag(m) end
end, { name = "bigmap_gps" })

-- GPS line word-wrap recovery: confirmed in live data that a long GPS
-- line can wrap onto two terminal rows ("GPS: " truncated, continuation
-- arrives as a separate, unprefixed line). This exact pattern (nothing
-- after "GPS: ") never matches bigmap_gps's alternation above (which
-- requires at least one character there), so the two patterns are
-- disjoint — no ordering race between them.
mud.trigger([[^GPS: $]], function(m)
  if parser:on_gps_wrapped() then maybe_gag(m) end
end, { name = "bigmap_gps_wrapped" })

-- Next: "Next: ↓ south  Distance: 4 steps" — only present when GPS is
-- active (new line; v1 had no equivalent, its Distance lived on the Route
-- line directly).
mud.trigger([[^Next: (\S+) (\S+)  Distance: (\d+) steps?$]], function(m)
  if parser:on_next(m[1], m[2], m[3]) then maybe_gag(m) end
end, { name = "bigmap_next" })

-- Legend line: stable "@ you  " prefix, present or absent (v2 has no header
-- flag for this — bigmap_parser detects presence positionally). Content
-- isn't parsed — the panel draws its own legend key.
mud.trigger([[^@ you  ]], function(m)
  if parser:on_legend_line() then maybe_gag(m) end
end, { name = "bigmap_legend" })

-- Blank line: arms grid capture, then later closes it and yields the block.
-- Blank lines are extremely common in ordinary NukeFire output (paragraph
-- spacing) — parser:on_blank()'s `consumed` return is what keeps this from
-- gagging every blank line in the game outside an active block.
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
-- "capturing_grid".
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
