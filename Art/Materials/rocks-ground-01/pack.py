#!/usr/bin/env python3
"""Pack the original 1K Rocks Ground 01 JPEGs into raw RGBA8 maps."""
import argparse
import importlib.util
from pathlib import Path

SOURCES = {
    "diff": "294214908cbb1785125954ac5e631cb12ad05f2c2960458cf5fc485799841294",
    "nor_gl": "3e4b405b57d3515169e585e005a0b8d6155a169350e6190124669ca6ed334c51",
    "rough": "cfdf41c4c78634f7fa11666ec39c190eb5f48880efe073fb20e9f243cb4e7398",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_directory", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    path = Path(__file__).resolve().parent.parent / "asphalt-04" / "pack.py"
    spec = importlib.util.spec_from_file_location("material_packer", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.pack(args.source_directory, args.output_directory, "rocks_ground_01", SOURCES, "terrain-rock")


if __name__ == "__main__":
    main()
