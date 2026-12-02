"""Build the shared bungalow tree LOD from the verified Poly Haven source.

Run with Blender's bundled Python and NumPy:
    Blender --background --factory-startup --python Scripts/build-bungalow-tree.py -- SOURCE_DIR OUTPUT_DIR

SOURCE_DIR contains tree_small_02_1k.gltf, tree_small_02.bin and its textures
subdirectory. See Assets/District/bungalow-tree-source.txt for attribution.
"""

import hashlib
import json
from pathlib import Path
import struct
import sys

import bpy
import numpy as np


SOURCE_DIGESTS = {
    "tree_small_02_1k.gltf": "63f42b19687332f7b3a5c8b531734d8e",
    "tree_small_02.bin": "7a7019a87e6fe0d7475c0fa2e08d8962",
    "textures/tree_small_02_leaves_diff_1k.jpg": "315cbc2cebfb399e649ccd39112c109a",
    "textures/tree_small_02_leaves_alpha_1k.png": "63199ba87a9e8928424bd8c3b8017bd0",
    "textures/tree_small_02_diff_1k.jpg": "a7287a3f4e7f0d4577cb949b245f5b14",
}
COMPONENT_COUNTS = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}
COMPONENT_TYPES = {5126: "<f4", 5123: "<u2", 5125: "<u4"}
TEXTURE_SIZE = 1024


def verify_sources(source_dir):
    # The source's published MD5 values identify the exact CC0 input files;
    # they are not used as security or authenticity signatures.
    for name, expected in SOURCE_DIGESTS.items():
        digest = hashlib.md5()
        with (source_dir / name).open("rb") as source:
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
        if digest.hexdigest() != expected:
            raise ValueError(f"Unexpected source hash: {name}")


def accessor_array(document, buffer, index):
    accessor = document["accessors"][index]
    view = document["bufferViews"][accessor["bufferView"]]
    component_count = COMPONENT_COUNTS[accessor["type"]]
    return np.frombuffer(
        buffer,
        dtype=COMPONENT_TYPES[accessor["componentType"]],
        count=accessor["count"] * component_count,
        offset=view.get("byteOffset", 0) + accessor.get("byteOffset", 0),
    ).reshape((-1, component_count))


def write_mesh(output_dir, name, vertices, maximum_vertices):
    if len(vertices) > maximum_vertices or not np.isfinite(vertices).all():
        raise ValueError(f"Invalid or oversized mesh: {name}")
    with (output_dir / name).open("wb") as output:
        output.write(b"MTREE001")
        output.write(struct.pack("<I", len(vertices)))
        output.write(vertices.tobytes())


def source_pixels(source_dir, filename):
    image = bpy.data.images.load(str(source_dir / "textures" / filename), check_existing=False)
    pixels = np.empty(TEXTURE_SIZE * TEXTURE_SIZE * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    return pixels.reshape((TEXTURE_SIZE, TEXTURE_SIZE, 4))[::-1]


def to_bytes(channels):
    return np.clip(channels * 255 + 0.5, 0, 255).astype(np.uint8)


def main(source_dir, output_dir):
    verify_sources(source_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    with (source_dir / "tree_small_02_1k.gltf").open() as source:
        document = json.load(source)
    buffer = np.memmap(source_dir / "tree_small_02.bin", mode="r", dtype=np.uint8)

    def read(index):
        return accessor_array(document, buffer, index)

    positions, normals, uvs = read(5), read(6), read(7)
    source_triangles = read(9).reshape((-1, 3))
    # Retain source triangle pairs evenly across the canopy. These fixed 3D
    # faces do not rotate with the camera. Expand each pair around its center
    # to approximate the coverage of the dense original in a bounded LOD.
    pairs = np.linspace(0, (len(source_triangles) // 2) - 1, 20000, dtype=np.int64) * 2
    selected = np.stack([source_triangles[pairs], source_triangles[pairs + 1]], axis=1).reshape(-1)
    leaves = np.zeros((len(selected), 16), dtype="<f4")
    leaves[:, 0:3] = positions[selected]
    groups = leaves[:, 0:3].reshape((-1, 6, 3))
    centers = groups.mean(axis=1, keepdims=True)
    groups[:] = centers + (groups - centers) * 6.0
    leaves[:, 3] = 1
    leaves[:, 4:7] = normals[selected]
    leaves[:, 8:10] = uvs[selected]
    leaves[:, 12:16] = 1
    write_mesh(output_dir, "bungalow-tree-leaves.bin", leaves, 120000)

    # The original trunk is retained and uploaded once for all instances.
    trunk_indices = read(14).reshape(-1)
    trunk = np.zeros((len(trunk_indices), 16), dtype="<f4")
    trunk[:, 0:3] = read(10)[trunk_indices]
    trunk[:, 3] = 1
    trunk[:, 4:7] = read(11)[trunk_indices]
    trunk[:, 8:10] = read(12)[trunk_indices]
    trunk[:, 12:16] = 1
    write_mesh(output_dir, "bungalow-tree-trunk.bin", trunk, 90000)

    color = source_pixels(source_dir, "tree_small_02_leaves_diff_1k.jpg")
    alpha = source_pixels(source_dir, "tree_small_02_leaves_alpha_1k.png")
    rgba = np.empty((TEXTURE_SIZE, TEXTURE_SIZE, 4), np.uint8)
    # Image.pixels preserves the encoded source color values on this importer.
    rgba[:, :, :3] = to_bytes(color[:, :, :3])
    rgba[:, :, 3] = to_bytes(alpha[:, :, 0])
    (output_dir / "bungalow-tree-leaves.rgba").write_bytes(rgba.tobytes())

    trunk_color = source_pixels(source_dir, "tree_small_02_diff_1k.jpg")
    rgba[:, :, :3] = to_bytes(trunk_color[:, :, :3])
    rgba[:, :, 3] = 255
    (output_dir / "bungalow-tree-trunk.rgba").write_bytes(rgba.tobytes())
    print(f"Tree LOD: {len(leaves)} leaf vertices, {len(trunk)} trunk vertices", flush=True)


if __name__ == "__main__":
    arguments = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if len(arguments) != 2:
        raise SystemExit("Expected SOURCE_DIR OUTPUT_DIR after --")
    main(Path(arguments[0]), Path(arguments[1]))
