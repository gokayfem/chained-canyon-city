# Chained Canyon City

Endless procedural 3D sci-fi industrial megacity rendered in **100% pure texture-free GLSL ES 3.00 / WebGL2** (zero meshes, zero external textures).

## Live Demo

Open `index.html` via GitHub Pages to fly endlessly through the procedural canyon in real time.

- **Space** — Pause / Resume endless flythrough
- **H** — Hide / Show HUD
- **Scale** — Switch resolution scale (`0.5x` / `0.75x` / `1.0x`)
- **Speed** — Adjust camera flight speed

## Renders

| Widescreen (`t = 4s`) | Hero Winch-to-Island Sightline |
|---|---|
| ![Widescreen](renders/rev3_wide.png) | ![Hero Anchor](renders/rev3_hero_anchor.png) |

## Files

- `index.html` — Standalone zero-dependency WebGL2 player
- `dist/chained_canyon_city.glsl` — Paste-ready bundled Shadertoy GLSL (`mainImage`)
- `src/chained_canyon_city.glsl` — Modular source shader built with `shader-skills`
- `src/parts/` — Isolated component lookdev studies
- `build_and_render.py` — Bundle, `glslangValidator` check, and headless Chrome WebGL2 render harness
