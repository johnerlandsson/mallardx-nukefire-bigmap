# NukeFire Bigmap

A Mallard plugin for the MUD [NukeFire](https://www.nukefire.org)
(`tdome.nukefire.org`). Captures the Bigmap ASCII block NukeFire prints in
response to `map`/`bigmap` (and automatically after every room look while
Bigmap is on) and renders it as a styled, zoomable grid in a dedicated
panel, with a parsed status bar and an always-visible legend key.

NukeFire has no GMCP map object — see `docs/superpowers/specs/2026-07-18-nukefire-bigmap-design.md`
for why this parses the plain-text block instead, and how the variable-length
grid is captured without a fixed-length chain trigger.

## Settings

- **Hide raw Bigmap text in main output** (on by default) — the raw ASCII
  block is gagged from main output since it's shown in the panel. Turn off
  to see both, or just use the in-game `bigmap` command to turn Bigmap off
  entirely.

## Panel

- Status bar: Zone / Room / Vert / Memory / Legend / Route, parsed from the
  block.
- Grid: NukeFire's own glyphs (`@ ■ * X - | ^ v : / = !`), colorized by role.
- Legend key strip, always visible regardless of the in-game `Legend: ON/OFF`.
- Mouse wheel over the grid zooms the font size; the size persists across
  panel reopen/reload.

## Install (dev)

Symlink this directory into Mallard's `plugins-dev/` folder, named after the
plugin id:

```sh
ln -s /home/john/dev/mallardx-nukefire-bigmap <mallard_app_data_dir>/plugins-dev/se.broaty.nukefire-bigmap
```

Then in Mallard: command palette → **Open Plugins…** → **Reload plugins**.

Note: reloading only refreshes the plugin registry — it doesn't re-attach an
already-loaded plugin to a world that was connected before the plugin
existed. After first install, either reconnect to NukeFire or toggle the
plugin's per-world enabled switch off/on to attach it to a live session.

## Tests

```sh
luajit tests/bigmap_parser_test.lua
node   tests/bigmap_render_test.js
```
