-- NukeFire Bigmap — captures NukeFire's plain-text Bigmap block (grid,
-- zone/room/vertical/memory fields, area name) and renders it in a
-- dedicated panel. GPS/route status comes from the Char.GPS GMCP packet
-- instead of parsing display text — see
-- docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md's "Addendum:
-- Char.GPS via GMCP" section for why.

local bigmap_parser = require('bigmap_parser')

local panel  = mud.panel("bigmap")
local parser = bigmap_parser.new()

local last_block = nil
local last_gps   = nil

local function maybe_gag(m)
  if settings.get('gag_raw_output') then m:gag() end
end

-- Header: "[ BIGMAP ] Tek Angeles" — just the area name. NukeFire sometimes
-- word-wraps this mid-line in crowded rooms, leaving a bare "[ BIGMAP ]"
-- with the area name on its own continuation line (confirmed:
-- nukefire-2/2026-07-19.log lines 132119-132120) — the optional capture
-- group is nil in that case, and bigmap_header_wrap below picks up the
-- continuation instead of the render silently getting dropped.
mud.trigger([[^\[ BIGMAP \](?: (.+))?$]], function(m)
  parser:on_header(m[1])
  maybe_gag(m)
end, { name = "bigmap_header" })

-- Continuation of a word-wrapped header — only consumed while parser state
-- is "header_wrap" (i.e. the header line above had no area name on it), so
-- this is a no-op the rest of the time despite matching every line.
mud.trigger([[^.+$]], function(m)
  if parser:on_header_continuation(m.text) then maybe_gag(m) end
end, { name = "bigmap_header_wrap" })

-- Fields: "Zone: 30  Room: 3010  Vertical: —  Memory: OFF"
mud.trigger([[^Zone: (\d+)  Room: (\d+)  Vertical: (\S*)  Memory: (ON|OFF)$]], function(m)
  if parser:on_fields(m[1], m[2], m[3], m[4]) then maybe_gag(m) end
end, { name = "bigmap_fields" })

-- GPS line: content is ignored — Char.GPS GMCP is the data source instead
-- (see the module doc comment and gmcp.on('Char.GPS', ...) below); this
-- trigger exists only so the line still gets consumed/gagged. A broad
-- prefix match (rather than parsing the full shape) also means a
-- word-wrapped "GPS: " (confirmed possible in live data) still matches
-- and doesn't stall the state machine — no separate wrap-recovery trigger
-- needed anymore.
mud.trigger([[^GPS: ]], function(m)
  if parser:on_meta_line() then maybe_gag(m) end
end, { name = "bigmap_gps" })

-- Next line: only present when GPS is active; content ignored for the
-- same reason as the GPS line above.
mud.trigger([[^Next: ]], function(m)
  if parser:on_meta_line() then maybe_gag(m) end
end, { name = "bigmap_next" })

-- Legend line: stable "@ you  " prefix, present or absent. Content isn't
-- parsed — the panel draws its own legend key.
mud.trigger([[^@ you  ]], function(m)
  if parser:on_meta_line() then maybe_gag(m) end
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

-- ─── GPS/route status (Char.GPS GMCP) ────────────────────────────────────
-- Structured JSON, sent on login/room-change/on-request — separate from
-- the display-text stream, so it's immune to the word-wrap that plain-text
-- GPS/Next line parsing was vulnerable to. Posted independently of
-- map_block so the status bar's GPS field can refresh on any room change,
-- not just when a Bigmap render happens to occur.

gmcp.on('Char.GPS', function(_, data)
  last_gps = data
  panel:post("gps_data", data)
end)

-- ─── Panel lifecycle ─────────────────────────────────────────────────────

panel:on_message("ready", function()
  if last_block then panel:post("map_block", last_block) end
  if last_gps then panel:post("gps_data", last_gps) end
  local zoom = storage.get('zoom')
  if type(zoom) == 'number' then panel:post('zoom_data', { size = zoom }) end
end)

panel:on_message("save_zoom", function(data)
  storage.set('zoom', data.size)
end)
