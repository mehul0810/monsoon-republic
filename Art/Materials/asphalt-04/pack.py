#!/usr/bin/env python3
"""Pack the original 1K Asphalt 04 JPEG channels into two raw RGBA8 maps."""
import argparse
import hashlib
from pathlib import Path
import subprocess

SIZE = 1024
PIXELS = SIZE * SIZE
SOURCES = {
    "diff": "837a78bb1e94864c221f847c85480484e953a9ee958772481dd2c501e18def2e",
    "rough": "0e91a8117a8ec8c89e210dcd680186e66058b92028e89a858cc2fbde4bbfe6da",
    "nor_gl": "18b91c2a6d83a8fbaa8d7fe84e80a66bd6451e4ec2774a09bf4429498c8f3912",
}


def decode(path: Path, expected: str) -> bytes:
    with path.open("rb") as source_file:
        source = source_file.read(8_000_001)
    if len(source) > 8_000_000 or hashlib.sha256(source).hexdigest() != expected:
        raise ValueError(f"Unexpected source file: {path}")
    # Decode the exact bytes whose hash we checked, even if the source path changes.
    dimensions = subprocess.check_output([
        "ffprobe", "-v", "error", "-f", "mjpeg", "-select_streams", "v:0",
        "-show_entries", "stream=width,height", "-of", "csv=s=x:p=0", "pipe:0",
    ], input=source).decode("ascii").strip()
    if dimensions != f"{SIZE}x{SIZE}":
        raise ValueError(f"Unexpected dimensions for {path}: {dimensions}")
    raw = subprocess.check_output([
        "ffmpeg", "-v", "error", "-f", "mjpeg", "-i", "pipe:0", "-frames:v", "1",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
    ], input=source)
    if len(raw) != PIXELS * 3:
        raise ValueError(f"Unexpected decoded byte count: {path}")
    return raw


def pack(source_directory, output_directory, source_name, sources, output_name):
    maps = {key: decode(source_directory / f"{source_name}_{key}_1k.jpg", digest)
            for key, digest in sources.items()}
    color = bytearray(PIXELS * 4)
    normal = bytearray(PIXELS * 4)
    for lane in range(3):
        color[lane::4] = maps["diff"][lane::3]
        normal[lane::4] = maps["nor_gl"][lane::3]
    color[3::4] = maps["rough"][0::3]
    normal[3::4] = bytes([255]) * PIXELS
    for name, data in ((f"{output_name}-color-roughness.rgba", color),
                       (f"{output_name}-normal.rgba", normal)):
        destination = output_directory / name
        destination.write_bytes(data)
        print(f"{name} {len(data)} bytes sha256 {hashlib.sha256(data).hexdigest()}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_directory", type=Path)
    parser.add_argument("output_directory", type=Path)
    args = parser.parse_args()
    pack(args.source_directory, args.output_directory, "asphalt_04", SOURCES, "asphalt")


if __name__ == "__main__":
    main()
