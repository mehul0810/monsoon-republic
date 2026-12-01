#!/usr/bin/env python3
"""Pack the verified 1K Rock 06 JPEG channels into raw RGBA8 maps."""
import argparse
import importlib.util
from pathlib import Path

SOURCES = {
    "diff": "0f9f0fc0438f99cdd9e33cfadc9ba01c527f74c1085fdac425e06e6a808a7736",
    "rough": "7ff234224bb9ad113951279a06890c017215804e49653bd085f8eb511bb7630c",
    "nor_gl": "e48374ac46351f6e3c45385074cc95bb936612ce9820bf78827b0d846de24869",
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
    module.pack(args.source_directory, args.output_directory, "rock_06", SOURCES, "kesar-bedrock")


if __name__ == "__main__":
    main()
