#!/usr/bin/env python3
"""Generate an original bungalow dress on Monsoon's existing Elena mesh."""
import argparse
import json
import math
from pathlib import Path
import struct

DIRECTORY = Path(__file__).resolve().parents[1] / "Assets" / "District"
SEGMENTS = 32

# Height, half width, depth and depth centre in the bundled Elena bind space.
PROFILE = (
    (.29, .37, .26, -.061),
    (.40, .34, .24, -.063),
    (.55, .30, .22, -.065),
    (.71, .273, .207, -.066),
    (.87, .247, .186, -.068),
    (1.01, .171, .135, -.066),
    (1.10, .143, .122, -.068),
    (1.16, .145, .128, -.070),
    (1.24, .161, .140, -.065),
    (1.31, .165, .140, -.065),
    (1.34, .160, .130, -.081),
)


def create_dress():
    source = json.loads((DIRECTORY / "elena.mesh.json").read_bytes())
    poses = (DIRECTORY / "elena.poses").read_bytes()
    magic, count, clips, frames = struct.unpack_from("<4sIII", poses)
    vertices = source["vertices"]
    assert magic == b"KVP1" and clips in (2, 6) and frames == 12 and len(vertices) == count
    assert len(poses) == 16 + count * clips * frames * 12
    indices = []
    parts = []
    for part in source["submeshes"]:
        slot = part["material"]
        # Remove the original walk bag and straps for the evening outfit.
        if slot >= 4:
            continue
        part_start = len(indices)
        start, end = part["indexStart"], part["indexStart"] + part["indexCount"]
        for offset in range(start, end, 3):
            triangle = source["indices"][offset:offset + 3]
            points = [vertices[i] for i in triangle]
            # The original body mesh includes the painted trousers. Keep arms
            # and lower legs visible beyond the boundaries of the new skirt.
            x = sum(p[0] for p in points) / 3
            y = sum(p[1] for p in points) / 3
            limit = .295 if y < .76 else .194 if y < 1.02 else .175
            if slot == 0 and .305 < y < 1.345 and abs(x) < limit:
                continue
            indices.extend(triangle)
        if len(indices) > part_start:
            parts.append(dict(indexStart=part_start, indexCount=len(indices) - part_start, material=slot))

    cloth = []
    for row, (height, width, depth, centre) in enumerate(PROFILE):
        for j in range(SEGMENTS):
            angle = math.tau * j / SEGMENTS
            fold = 1 + .055 * max(0, 1.05 - height) * math.cos(angle * 8)
            x = math.cos(angle)
            z = math.sin(angle)
            neckline = .035 * abs(x) ** 4 if row == len(PROFILE) - 1 else 0
            hem = .012 * math.cos(angle * 4) if row == 0 else 0
            normal_length = math.hypot(x / width, z / depth)
            cloth.append([width * fold * x, height + neckline + hem, centre + depth * fold * z,
                          x / width / normal_length, .1, z / depth / normal_length,
                          j / SEGMENTS, row / (len(PROFILE) - 1)])

    materials = [m for m in source["materials"] if m["id"] < 4]
    for color, slot in [([.035, .26, .118], 4), ([.025, .14, .071], 5)]:
        materials.append(dict(id=slot, linearColor=color, metallicRoughness=dict(metallic=0, roughness=.79)))
    for is_trim in (False, True):
        start = len(indices)
        for row in range(len(PROFILE) - 1):
            if is_trim != (row == 0 or row == 5):
                continue
            for j in range(SEGMENTS):
                a = count + row * SEGMENTS + j
                b = count + row * SEGMENTS + ((j + 1) % SEGMENTS)
                c, d = a + SEGMENTS, b + SEGMENTS
                indices.extend([a, c, b, b, c, d])
        parts.append(dict(indexStart=start, indexCount=len(indices) - start, material=5 if is_trim else 4))

    # Drive the dress in all bundled poses from the same torso anchors, with a
    # small skirt sway in the walk cycle. This keeps the base rig and eyes intact.
    anchors = [i for i, (x, y, *_) in enumerate(vertices) if abs(x) < .105 and 1.07 < y < 1.24]
    assert len(anchors) >= 5
    output = bytearray(struct.pack("<4sIII", magic, count + len(cloth), clips, frames))
    anchor_origin = [sum(vertices[i][axis] for i in anchors) / len(anchors) for axis in range(3)]
    for frame in range(clips * frames):
        offset = 16 + frame * count * 12
        output.extend(poses[offset:offset + count * 12])
        anchor_pose = [sum(struct.unpack_from("<h", poses, offset + i * 12 + 2 * axis)[0]
                           for i in anchors) / (len(anchors) * 1000) for axis in range(3)]
        sway = math.sin(math.tau * (frame % frames) / frames) * (.008 if frame >= frames else .002)
        for x, y, z, nx, ny, nz, *_ in cloth:
            positions = [x + sway * max(0, 1 - y), y, z]
            positions = [round((p + anchor_pose[i] - anchor_origin[i]) * 1000) for i, p in enumerate(positions)]
            length = math.sqrt(nx*nx + ny*ny + nz*nz)
            normals = [round(n / length * 32767) for n in (nx, ny, nz)]
            output.extend(struct.pack("<6h", *positions, *normals))
    source.update(vertices=vertices + cloth, materials=materials, indices=indices, submeshes=parts)
    return {"elena-green-dress.mesh.json": json.dumps(source, separators=(",", ":")).encode() + b"\n",
            "elena-green-dress.poses": bytes(output)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for filename, expected in create_dress().items():
        target = DIRECTORY / filename
        if args.check:
            if not target.is_file() or target.read_bytes() != expected:
                raise SystemExit(f"{filename} needs regeneration")
        else:
            target.write_bytes(expected)


if __name__ == "__main__":
    main()
