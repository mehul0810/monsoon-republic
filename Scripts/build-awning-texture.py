#!/usr/bin/env python3
"""Generate the original private canvas awning and its optional color texture."""
import argparse
import base64
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Assets" / "Environment"
COLOR = [0.055, 0.29, 0.32]
vertices = []
indices = []


def unit(vector):
    length = math.sqrt(sum(component * component for component in vector))
    return tuple(component / length for component in vector)


def vertex(position, normal, uv):
    vertices.append([*(round(value, 6) for value in position),
                     *(round(value, 6) for value in normal),
                     *(round(value, 6) for value in uv)])


def canopy_point(u, v):
    x, z = 9.48 - 1.5 * u, 5.5 + 3 * v
    width_sag = 0.6 + 0.4 * math.sin(math.pi * v)
    y = (2.8 - 0.3 * u - 0.032 * math.sin(math.pi * u) * width_sag
         - 0.006 * math.sin(math.pi * u) * math.sin(4 * math.pi * v))
    du = (-0.3 - 0.032 * math.pi * math.cos(math.pi * u) * width_sag
          - 0.006 * math.pi * math.cos(math.pi * u) * math.sin(4 * math.pi * v))
    dv = (-0.0128 * math.pi * math.sin(math.pi * u) * math.cos(math.pi * v)
          - 0.024 * math.pi * math.sin(math.pi * u) * math.cos(4 * math.pi * v))
    return (x, y, z), unit((du / 1.5, 1, -dv / 3))


# A 3 m by 1.53 m canopy with a shallow, continuous sag.
DEPTH_SEGMENTS, WIDTH_SEGMENTS = 16, 24
for j in range(DEPTH_SEGMENTS + 1):
    for i in range(WIDTH_SEGMENTS + 1):
        u, v = j / DEPTH_SEGMENTS, i / WIDTH_SEGMENTS
        point, normal = canopy_point(u, v)
        vertex(point, normal, ((2.5 + 37 * v) / 64, (0.5 + 63 * u) / 64))
for j in range(DEPTH_SEGMENTS):
    for i in range(WIDTH_SEGMENTS):
        a = j * (WIDTH_SEGMENTS + 1) + i
        b = (j + 1) * (WIDTH_SEGMENTS + 1) + i
        indices.extend((a, b, b + 1, a, b + 1, a + 1))


# The front valance has small depth folds and a 14 mm lower hem.
def lower_edge(v):
    return 2.34 + 0.040 * (2 * v - 1) ** 2 + 0.003 * math.sin(3 * math.pi * v) ** 2


def front_x(v):
    return 8.005 + 0.015 * math.sin(3 * math.pi * v) ** 2


VALANCE_SEGMENTS = 48
for i in range(VALANCE_SEGMENTS + 1):
    v = i / VALANCE_SEGMENTS
    z, x, bottom = 5.5 + 3 * v, front_x(v), lower_edge(v)
    dz = 0.015 * math.pi * math.sin(6 * math.pi * v)
    normal = unit((-1, 0, dz))
    rows = ((2.5, ((2.5 + 37 * v) / 64, 0.1)),
            (bottom + 0.014, ((2.5 + 37 * v) / 64, 0.82)),
            (bottom, (46.5 / 64, 0.5)))
    for y, uv in rows:
        vertex((x, y, z), normal, uv)
for i in range(VALANCE_SEGMENTS):
    a = (DEPTH_SEGMENTS + 1) * (WIDTH_SEGMENTS + 1) + 3 * i
    b = a + 3
    indices.extend((a, a + 1, b + 1, a, b + 1, b,
                    a + 1, a + 2, b + 2, a + 1, b + 2, b + 1))


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2],
            a[0] * b[1] - a[1] * b[0])


def tube(a, b, radius):
    direction = unit(tuple(b[k] - a[k] for k in range(3)))
    reference = (0, 1, 0) if abs(direction[1]) < 0.9 else (1, 0, 0)
    basis = unit(cross(direction, reference))
    other = unit(cross(direction, basis))
    start, sides = len(vertices), 8
    for end in (a, b):
        for k in range(sides):
            angle = 2 * math.pi * k / sides
            normal = tuple(math.cos(angle) * basis[q] + math.sin(angle) * other[q]
                           for q in range(3))
            position = tuple(end[q] + radius * normal[q] for q in range(3))
            vertex(position, normal, (56.5 / 64, 0.5))
    for k in range(sides):
        q = (k + 1) % sides
        indices.extend((start + k, start + q, start + sides + q,
                        start + k, start + sides + q, start + sides + k))


# Painted front rail and wall braces are 20–24 mm in diameter.
tube((7.99, 2.49, 5.52), (7.99, 2.49, 8.48), 0.010)
for z in (5.54, 8.46):
    tube((8.04, 2.46, z), (9.46, 2.08, z), 0.012)
    first = len(vertices)
    for y, side in ((2.04, -1), (2.12, -1), (2.12, 1), (2.04, 1)):
        vertex((9.47, y, z + side * 0.03), (-1, 0, 0), (56.5 / 64, 0.5))
    indices.extend((first, first + 1, first + 2, first, first + 2, first + 3))

# A compact original sRGB atlas: cloth, darker hem and dark painted metal.
SIZE = 64
pixels = bytearray()
for y in range(SIZE):
    for x in range(SIZE):
        fleck = ((x * 29 + y * 17 + (x * y) % 11) % 5) - 2
        if x < 42:
            value = 207 + fleck + (3 if (x // 9) % 2 == 0 else -3)
        elif x < 51:
            value = 165 + fleck
        else:
            value = 91 + fleck
        pixels.extend((value, min(255, value + 3), value + 1, 255))

bounds = [(min(v[axis] for v in vertices), max(v[axis] for v in vertices)) for axis in range(3)]
assert bounds == [(7.98, 9.48), (2.04, 2.8), (5.5, 8.5)], bounds
assert len(vertices) <= 4096 and len(indices) <= 12288
texture = {"width": SIZE, "height": SIZE, "srgbRGBA": base64.b64encode(pixels).decode()}
# Both variants share exactly the same geometry; only the texture is optional.
plain = {"version": 1, "linearColor": COLOR,
         "vertices": [row[:6] for row in vertices], "indices": indices}
textured = {"version": 2, "linearColor": COLOR, "vertices": vertices,
            "indices": indices, "baseColor": texture}
outputs = {"room-awning.mesh.json": plain, "room-awning-textured.mesh.json": textured}
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="verify both generated meshes without writing")
args = parser.parse_args()
for name, asset in outputs.items():
    data = (json.dumps(asset, separators=(",", ":")) + "\n").encode()
    if len(data) > 768 * 1024:
        parser.exit(1, f"Asset exceeds the mesh-pack limit: {name}\n")
    target = ROOT / name
    if args.check:
        if not target.is_file() or target.read_bytes() != data:
            parser.exit(1, f"Missing or stale awning: {target}\n")
    else:
        target.write_bytes(data)
print("Bundled awning matches the procedural source." if args.check else "Wrote the original awning mesh and texture.")
