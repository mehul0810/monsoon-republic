"""Remove Blender display metadata outside AEGIS's static GLB subset."""
import json
from pathlib import Path
import struct
import sys


def conform(source: Path, destination: Path):
    # The next step is the AEGIS compiler's bounded 24 MiB GLB reader.
    limit = 24 * 1024 * 1024
    with source.open("rb") as stream:
        raw = stream.read(limit + 1)
    if not 28 <= len(raw) <= limit:
        raise ValueError("Unexpected Blender GLB size")
    magic, version, length, json_length, chunk_type = struct.unpack_from("<4sIIII", raw)
    if (magic != b"glTF" or version != 2 or length != len(raw) or chunk_type != 0x4E4F534A
            or not 0 < json_length <= len(raw) - 28):
        raise ValueError("Invalid Blender GLB")
    root = json.loads(raw[20:20 + json_length])
    primitive = root["meshes"][0]["primitives"][0]
    uv = root["accessors"][primitive["attributes"]["TEXCOORD_0"]]
    view = root["bufferViews"][uv["bufferView"]]
    if uv["componentType"] != 5126 or uv["type"] != "VEC2" or view.get("byteStride", 8) != 8:
        raise ValueError("Expected tightly packed floating-point UV coordinates")
    offset = 20 + json_length + 8 + view.get("byteOffset", 0) + uv.get("byteOffset", 0)
    stop = offset + uv["count"] * 8
    if not 20 + json_length + 8 <= offset < stop <= len(raw) or any(not (0 <= u <= 1 and 0 <= v <= 1)
                              for u, v in struct.iter_unpack("<ff", raw[offset:stop])):
        raise ValueError("Clamped samplers require UV coordinates inside the texture")
    for key in ("scenes", "nodes", "meshes", "images", "materials"):
        for item in root[key]:
            item.pop("name", None)
    for item in root["accessors"]:
        item.pop("min", None)
        item.pop("max", None)
    for item in root["materials"]:
        # The original surface is double-sided. The game renderer must also use
        # two-sided rasterization, as the AEGIS mesh format has no such flag.
        if item.pop("doubleSided", None) is not True:
            raise ValueError("Unexpected source material sidedness")
    for sampler in root["samplers"]:
        sampler["wrapS"] = sampler["wrapT"] = 33071
    data = json.dumps(root, separators=(",", ":")).encode()
    data += b" " * (-len(data) % 4)
    binary = raw[20 + json_length:]
    output = struct.pack("<4sIIII", b"glTF", 2, 20 + len(data) + len(binary),
                         len(data), 0x4E4F534A) + data + binary
    destination.write_bytes(output)


if len(sys.argv) != 3:
    raise SystemExit("Pass INPUT.glb OUTPUT.glb")
conform(Path(sys.argv[1]), Path(sys.argv[2]))
