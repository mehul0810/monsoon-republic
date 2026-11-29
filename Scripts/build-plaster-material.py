#!/usr/bin/env python3
"""Generate original periodic worn-plaster base color and packed material maps."""
import argparse
import json
import struct
import zlib
from pathlib import Path

SIZE = 256
SEED = 0x6D6F6E73


def noise_hash(x, y, seed):
    value = (x * 0x1F123BB5 + y * 0x5F356495 + seed) & 0xFFFFFFFF
    value ^= value >> 16
    value = (value * 0x7FEB352D) & 0xFFFFFFFF
    value ^= value >> 15
    value = (value * 0x846CA68B) & 0xFFFFFFFF
    value ^= value >> 16
    return (value & 255) - 128


def value_noise(x, y, cells, seed):
    xscaled, yscaled = x * cells, y * cells
    ix, rx = divmod(xscaled, SIZE)
    iy, ry = divmod(yscaled, SIZE)
    # Smoothstep in fixed-point; the periodic lattice wraps at the tile boundary.
    def weight(n):
        t = n * 65536 // SIZE
        return t * t * (196608 - 2 * t) // (65536 * 65536)
    tx, ty = weight(rx), weight(ry)
    def lerp(a, b, t):
        return (a * (65536 - t) + b * t) // 65536
    a = lerp(noise_hash(ix % cells, iy % cells, seed),
             noise_hash((ix + 1) % cells, iy % cells, seed), tx)
    b = lerp(noise_hash(ix % cells, (iy + 1) % cells, seed),
             noise_hash((ix + 1) % cells, (iy + 1) % cells, seed), tx)
    return lerp(a, b, ty)


def sample(x, y):
    x, y = x % SIZE, y % SIZE
    macro = value_noise(x, y, 3, SEED)
    mottle = value_noise(x, y, 9, SEED + 11)
    fleck = value_noise(x, y, 37, SEED + 23)
    grain = noise_hash(x, y, SEED + 37)
    fissure = value_noise(x, y, 5, SEED + 47) + value_noise(x, y, 17, SEED + 53) // 3
    fissure_mask = value_noise(x, y, 3, SEED + 61)
    # Material color variation only; there is no baked directional light or ambient occlusion.
    wear = max(0, -mottle - 45) // 4
    chip = 13 if grain < -121 and fleck < 5 else 0
    hairline = max(0, 13 - abs(fissure) * 6) if fissure_mask > 8 else 0
    # Keep broad marks quiet when the tile repeats; retain small flecks and hairlines.
    tone = macro // 42 + mottle // 30 + fleck // 18 + grain // 28 - wear // 3 - chip - hairline
    base = (max(0, min(255, 194 + tone)), max(0, min(255, 181 + tone)),
            max(0, min(255, 159 + tone)), 255)
    roughness = max(184, min(247, 225 + mottle // 12 + fleck // 14 + grain // 48 + wear))
    return base, (255, roughness, 0, 255)


def pixels():
    base, packed = bytearray(), bytearray()
    for y in range(SIZE):
        for x in range(SIZE):
            color, data = sample(x, y)
            base.extend(color)
            packed.extend(data)
    return bytes(base), bytes(packed)


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def png(width, height, rgba, srgb):
    if len(rgba) != width * height * 4:
        raise ValueError("Invalid RGBA length")
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    color = chunk(b"sRGB", b"\x00") if srgb else chunk(b"gAMA", struct.pack(">I", 100000))
    rows = b"".join(b"\x00" + rgba[y * width * 4:(y + 1) * width * 4] for y in range(height))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + color + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")


def preview_pixels(base, packed):
    # Two-by-two repeat: color at left, roughness visualized as gray at right.
    out = bytearray()
    for y in range(SIZE * 2):
        for x in range(SIZE * 4):
            ix, iy = x % SIZE, y % SIZE
            index = (iy * SIZE + ix) * 4
            if x < SIZE * 2:
                out.extend(base[index:index + 4])
            else:
                r = packed[index + 1]
                out.extend((r, r, r, 255))
    return bytes(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the two generated source maps")
    parser.add_argument("--preview", metavar="NEW_DIRECTORY", help="write a diagnostic tile preview to a fresh directory")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1] / "Art" / "Materials" / "worn-exterior-plaster"
    base, packed = pixels()
    outputs = {
        "base-color-srgb.png": png(SIZE, SIZE, base, True),
        "metallic-roughness-linear.png": png(SIZE, SIZE, packed, False),
    }
    if args.check:
        for name, expected in outputs.items():
            try:
                matches = (root / name).read_bytes() == expected
            except FileNotFoundError:
                matches = False
            if not matches:
                parser.exit(1, f"Missing or stale map: {root / name}\n")
        print("Worn-plaster maps match the deterministic source.")
    elif not args.preview:
        root.mkdir(parents=True, exist_ok=True)
        for name, data in outputs.items():
            (root / name).write_bytes(data)
        print(f"Wrote worn-plaster maps to {root}.")
    if args.preview:
        directory = Path(args.preview)
        try:
            directory.mkdir(mode=0o700)
            with (directory / "tile-preview.png").open("xb") as output:
                output.write(png(SIZE * 4, SIZE * 2, preview_pixels(base, packed), True))
        except OSError as error:
            parser.exit(2, f"Cannot create fresh preview: {error}\n")
        print(f"Wrote a diagnostic tile preview to {directory}.")


if __name__ == "__main__":
    main()
