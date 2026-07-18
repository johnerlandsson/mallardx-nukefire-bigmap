// Pure rendering/formatting logic for the Bigmap panel — no DOM access, so
// it's usable both from the browser (bigmap.js, loaded as a plain global)
// and from node (tests/bigmap_render_test.js, via require()). Dual export
// pattern matches ui/tab_index.js in the sibling nukefire-chat plugin.

// Legend, per NukeFire's in-game "map"/"bigmap" help and the v2 legend
// line format (in effect since 2026-07-18): "@ you  ■ room  ▣ route
// ◆ target  → next  ═║ route-line  ↑↓←→ one-way  ┄┆ closed  × locked".
// "═"/"║" cover both plain corridors and gps-path segments (same as v1's
// "-"/"|"), so both map to a single "connector" role. "─"/"│" are the
// plain-line counterparts used for ordinary corridors not on the active
// GPS route (distinct from "═"/"║"'s double-line rendering, but visually
// the same kind of connector), so they share the "connector" role too.
// The four arrow glyphs (↑↓←→) cover both the "next step" indicator and
// "one-way" warnings — the same characters serve both meanings in the
// grid, and distinguishing them would require reasoning about grid
// position relative to the player marker, which is out of scope here —
// both map to a single "warn" role.
const GLYPH_ROLE_MAP = {
  "@": "you",
  "■": "room", // ■
  "▣": "route",
  "◆": "target",
  "═": "connector",
  "║": "connector",
  "─": "connector",
  "│": "connector",
  "↑": "warn",
  "↓": "warn",
  "←": "warn",
  "→": "warn",
  "┄": "door",
  "┆": "door",
  "×": "locked",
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

// `gps` is undefined/null (inactive), {kind, target, next_glyph, next_word,
// distance} (recognized "GPS: destination  Target: X" + "Next: <glyph>
// <word>  Distance: N steps" shape — kind may also be "anchor"/"rally" per
// NukeFire's gps help text), or {raw, next_glyph, next_word, distance} (an
// unrecognized "GPS: ..." shape, shown verbatim, with the Next line's data
// still resolved since a Next line is expected any time GPS isn't
// "inactive").
function formatGps(gps) {
  if (gps == null) return "No active route";
  if (gps.raw !== undefined) return gps.raw;
  const steps = gps.distance === 1 ? "step" : "steps";
  return gps.kind + " → " + gps.target + ", next: " + gps.next_word + " (" + gps.distance + " " + steps + ")";
}

// Legend key strip content — always shown in the panel regardless of
// whether the in-game legend line happened to be present in the last
// block (design doc: "always-visible legend key").
const GLYPH_LEGEND = [
  { glyph: "@", role: "you", label: "you" },
  { glyph: "■", role: "room", label: "room" },
  { glyph: "▣", role: "route", label: "route" },
  { glyph: "◆", role: "target", label: "target" },
  { glyph: "→", role: "warn", label: "next" },
  { glyph: "═║", role: "connector", label: "route-line" },
  { glyph: "↑↓←→", role: "warn", label: "one-way" },
  { glyph: "┄┆", role: "door", label: "closed" },
  { glyph: "×", role: "locked", label: "locked" },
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
