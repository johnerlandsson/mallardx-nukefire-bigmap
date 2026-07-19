// Pure rendering/formatting logic for the Bigmap panel — no DOM access, so
// it's usable both from the browser (bigmap.js, loaded as a plain global)
// and from node (tests/bigmap_render_test.js, via require()). Dual export
// pattern matches ui/tab_index.js in the sibling nukefire-chat plugin.

// Legend, per NukeFire's in-game "map"/"bigmap" help and the v1 legend line
// format: "@ you  ■ room  * gps  X dest  - gps-line  ^v<> no-link-back
// :/= closed  ! locked". "-"/"|" cover both plain corridors and gps-path
// segments (the game reuses the same connector glyphs for both), so both
// map to a single "connector" role. The four one-way glyphs (^v<>) all map
// to a single "warn" role — distinguishing direction would require
// reasoning about grid position relative to the player marker, out of
// scope here. NukeFire ran a v2 format with different (Unicode) glyphs from
// 2026-07-18 briefly, then reverted server-side to v1 on 2026-07-19 — see
// the design doc's "Addendum: reverted to v1" section for the v2 glyph set,
// kept there in case NukeFire switches back.
const GLYPH_ROLE_MAP = {
  "@": "you",
  "■": "room", // ■
  "*": "route",
  "X": "target",
  "-": "connector",
  "|": "connector",
  "^": "warn",
  "v": "warn",
  "<": "warn",
  ">": "warn",
  ":": "door",
  "/": "door",
  "=": "door",
  "!": "locked",
};

function glyphRole(ch) {
  return GLYPH_ROLE_MAP[ch] || "plain";
}

// One row of the grid, grouped into runs of consecutive same-role
// characters — cuts DOM node count for wide grids versus one span per char,
// with identical visual result since role coloring is uniform per glyph.
function segmentRow(rowText) {
  const segments = [];
  for (const ch of rowText) {
    const role = glyphRole(ch);
    const last = segments[segments.length - 1];
    if (last && last.role === role) {
      last.text += ch;
    } else {
      segments.push({ role, text: ch });
    }
  }
  return segments;
}

// `gps` is the raw Char.GPS GMCP payload — undefined/null before the first
// packet arrives, or {active, destination, next, steps, type, ...} once it
// does (`active: false` for no route). Sourced from GMCP rather than
// parsed from the GPS:/Next: display-text lines (see the design spec's
// "Addendum: Char.GPS via GMCP") — structured JSON can't word-wrap the way
// display text can, which is what motivated the move.
function formatGps(gps) {
  if (!gps || !gps.active) return "No active route";
  const steps = gps.steps === 1 ? "step" : "steps";
  return gps.type + " → " + gps.destination + ", next: " + gps.next + " (" + gps.steps + " " + steps + ")";
}

// Legend key strip content — always shown in the panel regardless of
// whether the in-game legend line happened to be present in the last
// block (design doc: "always-visible legend key").
const GLYPH_LEGEND = [
  { glyph: "@", role: "you", label: "you" },
  { glyph: "■", role: "room", label: "room" },
  { glyph: "*", role: "route", label: "gps route" },
  { glyph: "X", role: "target", label: "destination" },
  { glyph: "-|", role: "connector", label: "corridor" },
  { glyph: "^v<>", role: "warn", label: "one-way" },
  { glyph: ":/=", role: "door", label: "closed door" },
  { glyph: "!", role: "locked", label: "locked" },
];

const ZOOM_MIN = 9;
const ZOOM_MAX = 28;
const ZOOM_DEFAULT = 13;

function clampZoom(value) {
  return Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, value));
}

// NukeFire draws the grid on a wide virtual canvas and pads every row with
// however much leading/trailing space places the player's room at that
// canvas's fixed position — the actual map shape can end up sitting far
// off to one side of the rendered block. Trim the shared margin down to
// the map's real footprint (the smallest bounding box that still contains
// every row's visible content) so the panel can center that footprint
// instead of centering the oversized padded block. The trim is uniform
// across all rows (same left cut, same right cut), so rows/columns stay
// aligned with each other exactly as before — only the shared empty
// border shrinks. Rows that are pure whitespace don't influence the
// bounding box (they carry no position information) but still get cut to
// the same window as everything else.
function dedentRows(rows) {
  let minIndent = Infinity;
  let maxEnd = 0;
  for (const row of rows) {
    const first = row.search(/\S/);
    if (first === -1) continue; // whitespace-only row — no content to bound
    if (first < minIndent) minIndent = first;
    let last = row.length - 1;
    while (last >= 0 && row[last] === " ") last--;
    if (last + 1 > maxEnd) maxEnd = last + 1;
  }
  if (!isFinite(minIndent)) return rows.slice();
  return rows.map((row) => row.slice(minIndent, maxEnd));
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    glyphRole, segmentRow, formatGps, GLYPH_LEGEND, dedentRows,
    clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT,
  };
}
