// Bigmap panel — iframe-side glue. `window.panel` is injected by the host:
//   - panel.on(name, fn)   — subscribe to Lua -> iframe messages
//   - panel.post(name, fn) — iframe -> Lua
// CSP forbids inline scripts; loaded via <script src="bigmap.js">.
// Pure formatting logic lives in bigmap_render.js (loaded first, as a
// plain global — see its dual Node/browser export).

(function init() {
  const $ = (id) => document.getElementById(id);

  function buildLegend() {
    const el = $("legend");
    el.innerHTML = "";
    for (const entry of GLYPH_LEGEND) {
      const item = document.createElement("span");
      item.className = "item";
      const glyph = document.createElement("span");
      glyph.className = "glyph glyph-" + entry.role;
      glyph.textContent = entry.glyph;
      item.appendChild(glyph);
      item.appendChild(document.createTextNode(entry.label));
      el.appendChild(item);
    }
  }

  function statusField(key, value) {
    const wrap = document.createElement("span");
    wrap.className = "field";
    const k = document.createElement("span");
    k.className = "k";
    k.textContent = key;
    const v = document.createElement("span");
    v.className = "v";
    v.textContent = value;
    wrap.appendChild(k);
    wrap.appendChild(v);
    return wrap;
  }

  // Block (Zone/Room/Vertical/Memory) and GPS status arrive as two
  // independent messages — map_block only on a Bigmap render, gps_data on
  // every Char.GPS GMCP update (which can fire on any room change, more
  // often than Bigmap renders) — so the status bar re-renders from both
  // cached values whenever either one updates. No Area field — that's a
  // v2-only addition; NukeFire's current v1 format carries no area name.
  let lastBlock = null;
  let lastGps = null;

  function renderStatus() {
    const el = $("status");
    el.innerHTML = "";
    if (!lastBlock) return;
    el.appendChild(statusField("Zone", lastBlock.zone));
    el.appendChild(statusField("Room", lastBlock.room));
    el.appendChild(statusField("Vertical", lastBlock.vertical));
    el.appendChild(statusField("Memory", lastBlock.memory));
    el.appendChild(statusField("GPS", formatGps(lastGps)));
  }

  function renderGrid(rows) {
    const grid = $("grid");
    grid.innerHTML = "";
    rows = dedentRows(rows);
    rows.forEach((row, i) => {
      for (const seg of segmentRow(row)) {
        const span = document.createElement("span");
        span.className = "glyph-" + seg.role;
        span.textContent = seg.text;
        grid.appendChild(span);
      }
      if (i < rows.length - 1) grid.appendChild(document.createTextNode("\n"));
    });
  }

  // ── Zoom: mouse wheel over the grid steps the font size, clamped and
  // persisted via storage (main.lua's "save_zoom"/"zoom_data" handshake). ──

  let zoomSize = ZOOM_DEFAULT;

  function applyZoom(size) {
    zoomSize = clampZoom(size);
    document.documentElement.style.setProperty("--grid-font-size", zoomSize + "px");
  }

  $("grid-wrap").addEventListener("wheel", (e) => {
    e.preventDefault();
    applyZoom(zoomSize + (e.deltaY < 0 ? 1 : -1));
    panel.post("save_zoom", { size: zoomSize });
  }, { passive: false });

  panel.on("zoom_data", (data) => {
    if (data && typeof data.size === "number") applyZoom(data.size);
  });

  // ── Lua -> iframe ────────────────────────────────────────────────────

  panel.on("map_block", (data) => {
    lastBlock = data;
    renderStatus();
    renderGrid(data.rows || []);
  });

  panel.on("gps_data", (data) => {
    lastGps = data;
    renderStatus();
  });

  applyZoom(ZOOM_DEFAULT);
  buildLegend();
  panel.post("ready", {});
})();
