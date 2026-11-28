"""Bake the original, procedural textile prototype to bundled sRGB RGBA8."""
import base64
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1] / "Assets" / "Environment"
mesh = json.loads((root / "room-awning.mesh.json").read_text())
uv = [(0,0),(0,1),(1,1),(1,0),(0,0),(0,1),(1,1),(1,0),(0,0),(1,0),(1,1),(0,0),(1,0),(1,1)]
mesh["version"] = 2
if len(mesh["vertices"]) != len(uv):
    raise ValueError("Mesh changed; review authored UVs before rebuilding.")

mesh["vertices"] = [row + list(texcoord) for row, texcoord in zip(mesh["vertices"], uv)]
size = 32
pixels = bytearray()
for y in range(size):
    for x in range(size):
        thread = 9 if (x + y) % 2 == 0 else -9
        panels = 211 if (x // 4) % 2 == 0 else 151
        fade = int((size - 1 - y) * 0.6)
        value = panels + fade + thread
        pixels.extend((value, value + 3, value + 1, 255))
mesh["baseColor"] = {
    "width": size, "height": size, "srgbRGBA": base64.b64encode(pixels).decode("ascii")
}
(root / "room-awning-textured.mesh.json").write_text(json.dumps(mesh, indent=2) + "\n")
