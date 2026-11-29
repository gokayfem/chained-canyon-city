#!/usr/bin/env python3
"""Build, bundle, validate, and render the Chained Canyon City shader via Chrome WebGL2."""
from __future__ import annotations
import argparse
import base64
import http.server
import json
import os
import shutil
import socketserver
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent
SHADER_SKILLS_TOOLS = Path("/Users/gokay/shader-skills/skills/shader-art-coding/scripts/glsl_tools.py")
CHROME_BIN = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def bundle_and_check(src_path: Path, out_path: Path, defines: dict[str, str] | None = None) -> str:
    """Bundle src_path using shader-skills glsl_tools.py and run glsl_tools check."""
    src_text = src_path.read_text()
    if defines:
        for k, v in defines.items():
            # Replace #define K <old> with #define K <v>
            lines = src_text.splitlines()
            replaced = False
            for idx, line in enumerate(lines):
                if line.strip().startswith(f"#define {k} "):
                    lines[idx] = f"#define {k} {v}"
                    replaced = True
                    break
            if not replaced:
                lines.insert(0, f"#define {k} {v}")
            src_text = "\n".join(lines) + "\n"

    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_src = out_path.with_suffix(".tmp.glsl")
    tmp_src.write_text(src_text)
    try:
        res = subprocess.run(
            [sys.executable, str(SHADER_SKILLS_TOOLS), "bundle", str(tmp_src), "-o", str(out_path)],
            capture_output=True, text=True
        )
        if res.returncode != 0:
            print("BUNDLE ERROR:\n", res.stdout, res.stderr, file=sys.stderr)
            sys.exit(1)

        chk = subprocess.run(
            [sys.executable, str(SHADER_SKILLS_TOOLS), "check", str(out_path)],
            capture_output=True, text=True
        )
        print(chk.stdout.strip())
        if chk.stderr.strip():
            print(chk.stderr.strip(), file=sys.stderr)
        if chk.returncode != 0:
            print("CHECK FAILED!", file=sys.stderr)
            sys.exit(1)
    finally:
        if tmp_src.exists():
            tmp_src.unlink()
    return out_path.read_text()


def render_png(bundled_glsl: str, out_png: Path, width: int, height: int, time_sec: float):
    """Render a Shadertoy GLSL ES 3.00 fragment shader to PNG using headless Chrome + WebGL2."""
    frag_code = """#version 300 es
precision highp float;
precision highp int;
uniform vec3 iResolution;
uniform float iTime;
uniform int iFrame;
uniform vec4 iMouse;
out vec4 _fragColor;
""" + bundled_glsl + """
void main() {
    mainImage(_fragColor, gl_FragCoord.xy);
    _fragColor.a = 1.0;
}
"""
    shader_b64 = base64.b64encode(frag_code.encode("utf-8")).decode("ascii")
    html = f"""<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><style>
html, body {{ margin: 0; padding: 0; overflow: hidden; background: #000; }}
canvas {{ display: block; width: {width}px; height: {height}px; }}
</style></head>
<body>
<canvas id="c" width="{width}" height="{height}"></canvas>
<script>
const canvas = document.getElementById('c');
const gl = canvas.getContext('webgl2', {{ preserveDrawingBuffer: true, antialias: false }});
if (!gl) {{ document.title = 'ERR:NO_WEBGL2'; throw new Error('No WebGL2'); }}
const vsSrc = `#version 300 es
void main() {{
  vec2 p = vec2((gl_VertexID & 1) * 4 - 1, (gl_VertexID & 2) * 2 - 1);
  gl_Position = vec4(p, 0.0, 1.0);
}}`;
const fsSrc = atob("{shader_b64}");
function compile(type, src) {{
  const s = gl.createShader(type);
  gl.shaderSource(s, src);
  gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) {{
    const log = gl.getShaderInfoLog(s);
    console.error('SHADER_ERR:', log);
    document.title = 'ERR:' + log.slice(0, 120);
    throw new Error(log);
  }}
  return s;
}}
const prog = gl.createProgram();
gl.attachShader(prog, compile(gl.VERTEX_SHADER, vsSrc));
gl.attachShader(prog, compile(gl.FRAGMENT_SHADER, fsSrc));
gl.linkProgram(prog);
if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {{
  console.error('LINK_ERR:', gl.getProgramInfoLog(prog));
  throw new Error(gl.getProgramInfoLog(prog));
}}
gl.useProgram(prog);
gl.viewport(0, 0, {width}, {height});
gl.uniform3f(gl.getUniformLocation(prog, 'iResolution'), {width}.0, {height}.0, 1.0);
gl.uniform1f(gl.getUniformLocation(prog, 'iTime'), {time_sec:.4f});
gl.uniform1i(gl.getUniformLocation(prog, 'iFrame'), 1);
gl.uniform4f(gl.getUniformLocation(prog, 'iMouse'), 0.0, 0.0, 0.0, 0.0);
gl.drawArrays(gl.TRIANGLES, 0, 3);
gl.finish();
document.title = 'RENDER_OK';
</script>
</body>
</html>"""

    with tempfile.TemporaryDirectory() as tmpdir:
        html_path = Path(tmpdir) / "render.html"
        html_path.write_text(html)
        out_png.parent.mkdir(parents=True, exist_ok=True)
        cmd = [
            CHROME_BIN,
            "--headless=new",
            "--disable-gpu-sandbox",
            "--use-gl=angle",
            "--use-angle=metal",
            "--enable-webgl",
            "--ignore-gpu-blocklist",
            "--hide-scrollbars",
            f"--window-size={width},{height}",
            f"--screenshot={out_png}",
            "--virtual-time-budget=8000",
            f"file://{html_path}",
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0 or not out_png.exists():
            print("CHROME RENDER FAILED:", res.stderr, file=sys.stderr)
            sys.exit(1)
        print(f"Rendered {out_png} ({width}x{height}, t={time_sec}s)")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--src", default=str(PROJECT_DIR / "src" / "chained_canyon_city.glsl"))
    p.add_argument("--out", default=str(PROJECT_DIR / "dist" / "chained_canyon_city.glsl"))
    p.add_argument("--png", default=None)
    p.add_argument("--width", type=int, default=576)
    p.add_argument("--height", type=int, default=1024)
    p.add_argument("--time", type=float, default=0.0)
    p.add_argument("--define", action="append", default=[], help="KEY=VAL")
    args = p.parse_args()

    defines = {}
    for d in args.define:
        k, v = d.split("=", 1)
        defines[k] = v

    bundled = bundle_and_check(Path(args.src), Path(args.out), defines if defines else None)
    if args.png:
        render_png(bundled, Path(args.png), args.width, args.height, args.time)


if __name__ == "__main__":
    main()
