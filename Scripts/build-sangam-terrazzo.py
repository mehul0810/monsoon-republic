#!/usr/bin/env python3
"""Pack Poly Haven's CC0 1K terrazzo maps into two 512² game rasters.

Provide the three original JPEGs in INPUT_DIR with their published filenames.
Requires ffmpeg. RGB is sRGB in color-ao and linear in normal-roughness.
"""
import argparse
import hashlib
import subprocess
from pathlib import Path

SIZE = 512
SOURCES = {
    "diff": "12c27a579c2ed49de854b8a86e33647b",
    "nor_gl": "a5f6d05f27db4151227535bdbc82c048",
    "arm": "843e281304070827482b94ed7da24bc4",
}


def raster(path):
    return subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-vf",
         f"scale={SIZE}:{SIZE}:flags=lanczos", "-frames:v", "1",
         "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
        check=True, stdout=subprocess.PIPE,
    ).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_dir", type=Path)
    parser.add_argument("output_dir", type=Path)
    args = parser.parse_args()
    maps = {}
    for name, digest in SOURCES.items():
        path = args.input_dir / f"terrazzo_tiles_{name}_1k.jpg"
        if hashlib.md5(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Source does not match Poly Haven metadata: {path}")
        maps[name] = bytearray(raster(path))
        if len(maps[name]) != SIZE * SIZE * 4:
            raise ValueError(f"Unexpected decoded raster size: {path}")
    for i in range(SIZE * SIZE):
        maps["diff"][4*i+3] = maps["arm"][4*i]      # ambient occlusion
        maps["nor_gl"][4*i+3] = maps["arm"][4*i+1]  # roughness
    for name, key in [("sangam-terrazzo-color-ao.rgba", "diff"),
                      ("sangam-terrazzo-normal-roughness.rgba", "nor_gl")]:
        (args.output_dir / name).write_bytes(maps[key])


if __name__ == "__main__":
    main()
