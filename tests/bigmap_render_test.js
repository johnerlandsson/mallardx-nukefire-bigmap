// Pure tests for bigmap_render.js's glyph/row/route formatting.
// Run with: node tests/bigmap_render_test.js
// bigmap_render.js has no DOM dependency, so plain node is enough.
const {
  glyphRole,
  segmentRow,
  formatGps,
  dedentRows,
  clampZoom,
  ZOOM_MIN,
  ZOOM_MAX,
  ZOOM_DEFAULT,
} = require("../ui/bigmap_render.js");

let failures = 0;
function check(label, got, want) {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g === w) {
    console.log("ok   " + label);
  } else {
    failures++;
    console.log("FAIL " + label + " — got " + g + ", want " + w);
  }
}

// ── glyphRole (v2 glyph set) ──────────────────────────────────────────────
check("player glyph",        glyphRole("@"), "you");
check("room glyph",          glyphRole("■"), "room"); // ■
check("route glyph",         glyphRole("▣"), "route");
check("target glyph",        glyphRole("◆"), "target");
check("horizontal connector", glyphRole("═"), "connector");
check("vertical connector",  glyphRole("║"), "connector");
check("plain horizontal connector", glyphRole("─"), "connector");
check("plain vertical connector", glyphRole("│"), "connector");
check("next/one-way up",     glyphRole("↑"), "warn");
check("next/one-way down",   glyphRole("↓"), "warn");
check("next/one-way left",   glyphRole("←"), "warn");
check("next/one-way right",  glyphRole("→"), "warn");
check("door dash-horizontal", glyphRole("┄"), "door");
check("door dash-vertical",  glyphRole("┆"), "door");
check("locked",              glyphRole("×"), "locked");
check("space",                glyphRole(" "), "plain");
check("unknown glyph falls back to plain", glyphRole("?"), "plain");

// ── segmentRow: groups consecutive same-role characters ────────────────
check(
  "simple corridor row",
  segmentRow("  ■ ═ ■  "),
  [
    { role: "plain", text: "  " },
    { role: "room", text: "■" },
    { role: "plain", text: " " },
    { role: "connector", text: "═" },
    { role: "plain", text: " " },
    { role: "room", text: "■" },
    { role: "plain", text: "  " },
  ],
);
check("empty row segments to nothing", segmentRow(""), []);
check(
  "adjacent same-role glyphs merge into one segment",
  segmentRow("┄┄"),
  [{ role: "door", text: "┄┄" }],
);

// ── formatGps ─────────────────────────────────────────────────────────────
// `gps` is now the raw Char.GPS GMCP payload (see docs/superpowers/specs/
// 2026-07-18-nukefire-bigmap-design.md's "Addendum: Char.GPS via GMCP").
check("no gps (undefined)", formatGps(undefined), "No active route");
check("no gps (null)", formatGps(null), "No active route");
check(
  "gps inactive (real Char.GPS shape)",
  formatGps({ active: false, destination: "", next: "", route: "", steps: 0, type: "none" }),
  "No active route",
);
check(
  "gps active, plural steps (real Char.GPS shape)",
  formatGps({ active: true, destination: "Casablanca", next: "east", steps: 17, type: "destination", room: 13265 }),
  "destination → Casablanca, next: east (17 steps)",
);
check(
  "gps active, singular step",
  formatGps({ active: true, destination: "Casablanca", next: "east", steps: 1, type: "destination", room: 13265 }),
  "destination → Casablanca, next: east (1 step)",
);

// ── dedentRows: trim the shared empty margin to the map's real footprint ──
check(
  "trims shared leading/trailing margin, keeps rows aligned",
  dedentRows(["   ab ", "  cdef", "    g "]),
  [" ab ", "cdef", "  g "],
);
check(
  "whitespace-only row excluded from bounding box but still cut to it",
  dedentRows(["  x ", "     ", " y"]),
  [" x", "  ", "y"],
);
check("empty rows array stays empty", dedentRows([]), []);
check(
  "all-whitespace rows pass through unchanged (no content to bound)",
  dedentRows(["   ", "  "]),
  ["   ", "  "],
);

// ── clampZoom ──────────────────────────────────────────────────────────
check("clamp within range is unchanged", clampZoom(16), 16);
check("clamp below min snaps to min", clampZoom(ZOOM_MIN - 5), ZOOM_MIN);
check("clamp above max snaps to max", clampZoom(ZOOM_MAX + 5), ZOOM_MAX);
check("clamp at exact min is unchanged", clampZoom(ZOOM_MIN), ZOOM_MIN);
check("clamp at exact max is unchanged", clampZoom(ZOOM_MAX), ZOOM_MAX);
check("default is within [min, max]", ZOOM_DEFAULT >= ZOOM_MIN && ZOOM_DEFAULT <= ZOOM_MAX, true);

if (failures > 0) {
  console.log(failures + " failure(s)");
  process.exit(1);
} else {
  console.log("all ok");
}
