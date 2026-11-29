#!/usr/bin/env python3
"""Build the bounded, private route decoration from the authored awning and planter."""
import argparse
import base64
import binascii
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Assets" / "Environment"
PACK_LIMIT = 768 * 1024
VERTEX_LIMIT = 4096
INDEX_LIMIT = 12288


class BuildError(ValueError):
    pass


def keys(value, expected, label):
    if not isinstance(value, dict):
        raise BuildError(f"{label} must be an object")
    extra, missing = set(value) - set(expected), set(expected) - set(value)
    if extra or missing:
        raise BuildError(f"{label}: unsupported fields {sorted(extra)}, missing fields {sorted(missing)}")


def read_pack(path):
    try:
        with path.open("rb") as source:
            data = source.read(PACK_LIMIT + 1)
        if len(data) > PACK_LIMIT:
            raise BuildError(f"{path.name} exceeds the pack limit")
        def reject_constant(value):
            raise BuildError(f"non-finite number in {path.name}: {value}")
        def unique_fields(pairs):
            result = {}
            for key, value in pairs:
                if key in result:
                    raise BuildError(f"Duplicate field in {path.name}: {key}")
                result[key] = value
            return result
        return json.loads(data, parse_constant=reject_constant, object_pairs_hook=unique_fields)
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        raise BuildError(f"Cannot read {path.name}: {error}") from error


def finite_number(value):
    if not isinstance(value, (int, float)) or isinstance(value, bool):
        return False
    try:
        return math.isfinite(value)
    except OverflowError:
        return False


def validate_mesh(mesh, version, label):
    required = {"version", "linearColor", "vertices", "indices"}
    if version == 2:
        required.add("baseColor")
    keys(mesh, required, label)
    if type(mesh["version"]) is not int or mesh["version"] != version:
        raise BuildError(f"{label}: unsupported mesh version {mesh['version']}")
    color, points, faces = mesh["linearColor"], mesh["vertices"], mesh["indices"]
    if not isinstance(color, list) or len(color) != 3 or not all(finite_number(c) and 0 <= c <= 1 for c in color):
        raise BuildError(f"{label}: invalid color")
    if not isinstance(points, list) or not 3 <= len(points) <= VERTEX_LIMIT:
        raise BuildError(f"{label}: invalid vertex count")
    if not isinstance(faces, list) or not 3 <= len(faces) <= INDEX_LIMIT or len(faces) % 3:
        raise BuildError(f"{label}: invalid index count")
    for row in points:
        if not isinstance(row, list) or len(row) != (6 if version == 1 else 8) or not all(finite_number(v) for v in row):
            raise BuildError(f"{label}: unsupported vertex format or non-finite data")
        if any(abs(value) > 1024 for value in row[:3]) or any(abs(value) > 1 for value in row[3:6]):
            raise BuildError(f"{label}: vertex out of bounds")
        if not 0.98 <= sum(n*n for n in row[3:6]) <= 1.02:
            raise BuildError(f"{label}: invalid normal")
        if version == 2 and not all(0 <= v <= 1 for v in row[6:8]):
            raise BuildError(f"{label}: texture coordinate out of bounds")
    if not all(isinstance(i, int) and not isinstance(i, bool) and 0 <= i < len(points) for i in faces):
        raise BuildError(f"{label}: invalid triangle index")
    for i in range(0, len(faces), 3):
        a, b, c = (points[faces[i + j]][:3] for j in range(3))
        ab = [b[k] - a[k] for k in range(3)]
        ac = [c[k] - a[k] for k in range(3)]
        cross = (ab[1]*ac[2]-ab[2]*ac[1], ab[2]*ac[0]-ab[0]*ac[2], ab[0]*ac[1]-ab[1]*ac[0])
        if sum(n*n for n in cross) <= 1e-10:
            raise BuildError(f"{label}: degenerate triangle")


def build(source_dir):
    plain = read_pack(source_dir / "room-awning.mesh.json")
    awning = read_pack(source_dir / "room-awning-textured.mesh.json")
    validate_mesh(plain, 1, "untextured awning")
    validate_mesh(awning, 2, "textured awning")
    if (plain["linearColor"] != awning["linearColor"] or plain["indices"] != awning["indices"] or
            plain["vertices"] != [row[:6] for row in awning["vertices"]]):
        raise BuildError("Awning variants must have identical geometry and tint")
    image = awning["baseColor"]
    keys(image, {"width", "height", "srgbRGBA"}, "base color")
    width, height = image["width"], image["height"]
    if (not isinstance(width, int) or isinstance(width, bool) or not isinstance(height, int) or
            isinstance(height, bool) or not 24 <= width <= 128 or not 3 <= height <= 256):
        raise BuildError("Source atlas cannot fit the bounded route atlas")
    encoded = image["srgbRGBA"]
    expected = width * height * 4
    if not isinstance(encoded, str) or len(encoded) != ((expected + 2) // 3) * 4:
        raise BuildError("Invalid source base-color length")
    try:
        original = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError) as error:
        raise BuildError("Invalid source base-color encoding") from error
    if len(original) != expected:
        raise BuildError("Invalid source base-color byte count")

    # Copy the source atlas into the left half. An edge-duplicate guard column
    # preserves clamp-to-edge sampling even for an awning vertex at u=1.
    atlas_width = width * 2
    pixels = bytearray(atlas_width * height * 4)
    for y in range(height):
        src, dst = y * width * 4, y * atlas_width * 4
        pixels[dst:dst + width * 4] = original[src:src + width * 4]
        pixels[dst + width * 4:dst + (width + 1) * 4] = original[src + (width - 1) * 4:src + width * 4]
    palette_y = height // 2
    colors = {"pot": (255, 126, 120, 255), "rim": (255, 151, 145, 255),
              "soil": (90, 55, 40, 255), "leaf": (130, 195, 82, 255),
              "leaf_light": (165, 225, 105, 255),
              "frame": (255, 100, 87, 255), "sill": (255, 145, 135, 255)}
    swatches = {}
    for i, (name, color) in enumerate(colors.items()):
        x = width + 3 + i * 4
        if x + 1 >= atlas_width or not 1 <= palette_y < height - 1:
            raise BuildError("Source atlas has insufficient palette space")
        swatches[name] = (x, palette_y, color)
        for y in range(palette_y - 1, palette_y + 2):
            for px in range(x - 1, x + 2):
                start = (y * atlas_width + px) * 4
                pixels[start:start + 4] = bytes(color)

    vertices, indices = [], []
    def sub(a, b):
        return tuple(a[k] - b[k] for k in range(3))

    def cross(a, b):
        return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])

    def unit(v):
        length = math.sqrt(sum(c * c for c in v))
        if length < 1e-8:
            raise BuildError("Generated planter contains a degenerate triangle")
        return tuple(c / length for c in v)

    def face(a, b, c, material):
        normal = unit(cross(sub(b, a), sub(c, a)))
        x, y, _ = swatches[material]
        uv = ((x + 0.5) / atlas_width, (y + 0.5) / height)
        first = len(vertices)
        for point in (a, b, c):
            vertices.append([*(round(v, 6) for v in point),
                             *(round(v, 6) for v in normal), *uv])
        indices.extend((first, first + 1, first + 2))

    # A tapered, 0.54 m wide glazed planter on the sidewalk at the room's far end.
    cx, cz = 9.02, 9.75
    sides = 16
    def circle(radius, y, index):
        angle = 2 * math.pi * index / sides
        return (cx + radius * math.cos(angle), y, cz + radius * math.sin(angle))

    def band(r0, y0, r1, y1, material):
        for i in range(sides):
            a, b = circle(r0, y0, i), circle(r1, y1, i)
            c, d = circle(r1, y1, i + 1), circle(r0, y0, i + 1)
            face(a, b, c, material)
            face(a, c, d, material)

    band(0.18, 0.345, 0.20, 0.38, "pot")
    band(0.20, 0.38, 0.245, 0.72, "pot")
    band(0.245, 0.72, 0.27, 0.735, "rim")
    band(0.27, 0.735, 0.27, 0.785, "rim")
    band(0.27, 0.785, 0.23, 0.80, "rim")
    for i in range(sides):
        face((cx, 0.795, cz), circle(0.23, 0.795, i + 1), circle(0.23, 0.795, i), "soil")

    # Individually folded, pointed leaves with varied lengths and directions.
    for i in range(13):
        angle = i * 2.399963229728653
        dx, dz = math.cos(angle), math.sin(angle)
        spread = 0.16 + 0.025 * (i % 4)
        leaf_height = 0.38 + 0.055 * ((i * 3) % 5) + (0.13 if i % 4 == 0 else 0)
        leaf_width = 0.045 + 0.006 * (i % 3)
        base = (cx + 0.025 * dx, 0.80, cz + 0.025 * dz)
        tip = (cx + spread * dx, 0.80 + leaf_height, cz + spread * dz)
        mid = (base[0] * 0.42 + tip[0] * 0.58, base[1] * 0.42 + tip[1] * 0.58,
               base[2] * 0.42 + tip[2] * 0.58)
        side = (-dz * leaf_width, 0, dx * leaf_width)
        left = tuple(mid[k] + side[k] for k in range(3))
        right = tuple(mid[k] - side[k] for k in range(3))
        ridge = (mid[0] + 0.012 * dx, mid[1] + 0.018, mid[2] + 0.012 * dz)
        face(base, left, ridge, "leaf")
        face(base, ridge, right, "leaf_light")
        face(left, tip, ridge, "leaf")
        face(ridge, tip, right, "leaf_light")

    # Narrow, solid painted jambs and a lintel outside the room opening. The
    # shallow sill is below foot level. These are art, not collision volumes.
    def box(x0, x1, y0, y1, z0, z1, material):
        sides = (
            ((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)),
            ((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)),
            ((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)),
            ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)),
            ((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)),
            ((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)),
        )
        for a, b, c, d in sides:
            face(a, b, c, material)
            face(a, c, d, material)

    box(9.43, 9.72, 0.025, 2.85, 5.68, 5.79, "frame")
    box(9.43, 9.72, 0.025, 2.85, 8.21, 8.32, "frame")
    box(9.43, 9.72, 2.86, 2.96, 5.68, 8.32, "frame")
    box(9.47, 9.72, 0.025, 0.045, 5.80, 8.20, "sill")

    offset = len(awning["vertices"])
    if offset + len(vertices) > VERTEX_LIMIT or len(awning["indices"]) + len(indices) > INDEX_LIMIT:
        raise BuildError("Route decoration exceeds the existing mesh limits")
    # u/2 maps to the same original texels in the doubled-width atlas.
    awning_vertices = [row[:6] + [row[6] * 0.5, row[7]] for row in awning["vertices"]]
    combined_vertices = awning_vertices + vertices
    combined_indices = awning["indices"] + [index + offset for index in indices]
    textured = {"version": 2, "linearColor": awning["linearColor"], "vertices": combined_vertices,
                "indices": combined_indices, "baseColor": {"width": atlas_width, "height": height,
                "srgbRGBA": base64.b64encode(pixels).decode("ascii")}}
    untextured = {"version": 1, "linearColor": awning["linearColor"],
                  "vertices": [row[:6] for row in combined_vertices], "indices": combined_indices}
    outputs = {"route-decoration.mesh.json": textured, "route-decoration-untextured.mesh.json": untextured}
    encoded_outputs = {name: (json.dumps(mesh, separators=(",", ":")) + "\n").encode() for name, mesh in outputs.items()}
    if any(len(data) > PACK_LIMIT for data in encoded_outputs.values()):
        raise BuildError("Route decoration exceeds the existing mesh pack limit")
    return encoded_outputs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify both generated route meshes")
    args = parser.parse_args()
    try:
        outputs = build(ROOT)
        if args.check:
            for name, data in outputs.items():
                if not (ROOT / name).is_file() or (ROOT / name).read_bytes() != data:
                    raise BuildError(f"Missing or stale route decoration: {name}")
        else:
            for name, data in outputs.items():
                (ROOT / name).write_bytes(data)
    except BuildError as error:
        parser.exit(1, f"Route decoration build failed: {error}\n")
    print("Route decoration matches the deterministic source." if args.check else "Wrote the route decoration meshes.")


if __name__ == "__main__":
    main()
