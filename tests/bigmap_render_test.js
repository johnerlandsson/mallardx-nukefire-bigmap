// Pure tests for bigmap_render.js's glyph/row/route formatting.
// Run with: node tests/bigmap_render_test.js
// bigmap_render.js has no DOM dependency, so plain node is enough.
const {
  glyphRole,
  segmentRow,
  formatRoute,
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

// ── glyphRole ───────────────────────────────────────────────────────────
check("player glyph",        glyphRole("@"), "you");
check("room glyph",          glyphRole("■"), "room"); // ■
check("gps glyph",           glyphRole("*"), "gps");
check("dest glyph",          glyphRole("X"), "dest");
check("horizontal connector", glyphRole("-"), "connector");
check("vertical connector",  glyphRole("|"), "connector");
check("one-way up",          glyphRole("^"), "warn");
check("one-way down",        glyphRole("v"), "warn");
check("door colon",          glyphRole(":"), "door");
check("door slash",          glyphRole("/"), "door");
check("door equals",         glyphRole("="), "door");
check("locked",              glyphRole("!"), "locked");
check("space",                glyphRole(" "), "plain");
check("unknown glyph falls back to plain", glyphRole("?"), "plain");

// ── segmentRow: groups consecutive same-role characters ────────────────
check(
  "simple corridor row",
  segmentRow("  ■ - ■  "),
  [
    { role: "plain", text: "  " },
    { role: "room", text: "■" },
    { role: "plain", text: " " },
    { role: "connector", text: "-" },
    { role: "plain", text: " " },
    { role: "room", text: "■" },
    { role: "plain", text: "  " },
  ],
);
check("empty row segments to nothing", segmentRow(""), []);
check(
  "adjacent same-role glyphs merge into one segment",
  segmentRow("::"),
  [{ role: "door", text: "::" }],
);

// ── formatRoute ─────────────────────────────────────────────────────────
check("no route", formatRoute(undefined), "No active route");
check("no route (null)", formatRoute(null), "No active route");
check(
  "destination route, plural steps",
  formatRoute({ kind: "destination", target: "The Radwarren.", distance: 6 }),
  "destination → The Radwarren. (6 steps)",
);
check(
  "destination route, singular step",
  formatRoute({ kind: "destination", target: "Casablanca", distance: 1 }),
  "destination → Casablanca (1 step)",
);
check(
  "raw fallback route",
  formatRoute({ raw: "some new future shape" }),
  "some new future shape",
);

const { clampZoom, ZOOM_MIN, ZOOM_MAX, ZOOM_DEFAULT } = require("../ui/bigmap_render.js");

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
