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

  function renderStatus(block) {
    const el = $("status");
    el.innerHTML = "";
    el.appendChild(statusField("Zone", block.zone));
    el.appendChild(statusField("Room", block.room));
    el.appendChild(statusField("Vert", block.vert));
    el.appendChild(statusField("Memory", block.memory));
    el.appendChild(statusField("Legend", block.legend ? "ON" : "OFF"));
    el.appendChild(statusField("Route", formatRoute(block.route)));
  }

  function renderGrid(rows) {
    const grid = $("grid");
    grid.innerHTML = "";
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

  // ── Lua -> iframe ────────────────────────────────────────────────────

  panel.on("map_block", (data) => {
    renderStatus(data);
    renderGrid(data.rows || []);
  });

  buildLegend();
  panel.post("ready", {});
})();
