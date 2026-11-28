"""Bake the original textile to sRGB RGBA8. Use --check to verify without writes."""
import argparse
import base64
import json
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="fail on stale or missing bundled output")
args = parser.parse_args()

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
target = root / "room-awning-textured.mesh.json"
expected = (json.dumps(mesh, indent=2) + "\n").encode("utf-8")
if args.check:
    try:
        actual = target.read_bytes()
    except FileNotFoundError:
        actual = None
    if actual != expected:
        parser.exit(1, "Bundled awning is missing or stale. Run Scripts/build-awning-texture.py with Python 3 to rebuild it.\n")
    print("Bundled awning matches the procedural source.")
else:
    target.write_bytes(expected)
