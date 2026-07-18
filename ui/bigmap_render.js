// Pure rendering/formatting logic for the Bigmap panel — no DOM access, so
// it's usable both from the browser (bigmap.js, loaded as a plain global)
// and from node (tests/bigmap_render_test.js, via require()). Dual export
// pattern matches ui/tab_index.js in the sibling nukefire-chat plugin.

// Legend, per NukeFire's in-game "map"/"bigmap" help: "@ you  ■ room
// * gps  X dest  - gps-line  ^v no-link-back  :/= closed  ! locked".
// "-"/"|" cover both plain corridors and gps-path segments (the game reuses
// the same connector glyphs for both), so both map to a single "connector"
// role rather than trying to distinguish gps-path from ordinary corridor.
const GLYPH_ROLE_MAP = {
  "@": "you",
  "■": "room", // ■
  "*": "gps",
  "X": "dest",
  "-": "connector",
  "|": "connector",
  "^": "warn",
  "v": "warn",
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

// `route` is undefined/null (no active route), {kind, target, distance}
// (recognized "Route: destination  Target: X  Distance: N steps" shape —
// kind may also be "anchor"/"rally" per NukeFire's gps help text), or
// {raw} (an unrecognized "Route: ..." shape, shown verbatim).
function formatRoute(route) {
  if (route == null) return "No active route";
  if (route.raw !== undefined) return route.raw;
  const steps = route.distance === 1 ? "step" : "steps";
  return route.kind + " → " + route.target + " (" + route.distance + " " + steps + ")";
}

// Legend key strip content — always shown in the panel regardless of the
// in-game "Legend: ON/OFF" toggle (design doc: "always-visible legend key").
const GLYPH_LEGEND = [
  { glyph: "@", role: "you", label: "you" },
  { glyph: "■", role: "room", label: "room" },
  { glyph: "*", role: "gps", label: "gps route" },
  { glyph: "X", role: "dest", label: "destination" },
  { glyph: "-", role: "connector", label: "corridor" },
  { glyph: "^v", role: "warn", label: "one-way" },
  { glyph: ":/=", role: "door", label: "closed door" },
  { glyph: "!", role: "locked", label: "locked" },
];

const ZOOM_MIN = 9;
const ZOOM_MAX = 28;
const ZOOM_DEFAULT = 13;

function clampZoom(value) {
  return Math.min(ZOOM_MAX, Math.max(ZOOM_MIN, value));
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    glyphRole, segmentRow, formatRoute, GLYPH_LEGEND,
    clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT,
  };
}
