#!/usr/bin/env python3
"""Validate the original private plaster maps without external dependencies."""
import importlib.util
import struct
import statistics
import unittest
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "Scripts" / "build-plaster-material.py"
MAPS = ROOT / "Art" / "Materials" / "worn-exterior-plaster"
spec = importlib.util.spec_from_file_location("plaster_material", SCRIPT)
material = importlib.util.module_from_spec(spec)
spec.loader.exec_module(material)


def read_png(path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("Invalid PNG signature")
    chunks = []
    offset = 8
    while offset < len(data):
        length = struct.unpack_from(">I", data, offset)[0]
        kind = data[offset + 4:offset + 8]
        body = data[offset + 8:offset + 8 + length]
        expected = struct.unpack_from(">I", data, offset + 8 + length)[0]
        if zlib.crc32(kind + body) & 0xFFFFFFFF != expected:
            raise ValueError("PNG checksum mismatch")
        chunks.append((kind, body))
        offset += length + 12
    return chunks


class PlasterMaterialTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base, cls.packed = material.pixels()

    def test_source_is_repeatable_and_periodic(self):
        for x, y in [(0, 0), (31, 127), (255, 255), (193, 8)]:
            pixel = material.sample(x, y)
            self.assertEqual(pixel, material.sample(x + material.SIZE, y))
            self.assertEqual(pixel, material.sample(x, y + material.SIZE))
        self.assertEqual(len(self.base), 256 * 256 * 4)
        self.assertEqual(len(self.packed), 256 * 256 * 4)
        # Both wrapped edges should be comparable to ordinary neighbors in color and roughness.
        for pixels, channel in [(self.base, 0), (self.base, 1), (self.base, 2), (self.packed, 1)]:
            horizontal_seam = sum(abs(pixels[(y * 256 + 255) * 4 + channel] - pixels[y * 256 * 4 + channel])
                                  for y in range(256)) / 256
            horizontal_interior = sum(abs(pixels[(y * 256 + x) * 4 + channel]
                                          - pixels[(y * 256 + x + 1) * 4 + channel])
                                      for y in range(256) for x in range(255)) / (256 * 255)
            vertical_seam = sum(abs(pixels[(255 * 256 + x) * 4 + channel] - pixels[x * 4 + channel])
                                for x in range(256)) / 256
            vertical_interior = sum(abs(pixels[(y * 256 + x) * 4 + channel]
                                        - pixels[((y + 1) * 256 + x) * 4 + channel])
                                    for y in range(255) for x in range(256)) / (256 * 255)
            self.assertLessEqual(horizontal_seam, horizontal_interior * 1.5)
            self.assertLessEqual(vertical_seam, vertical_interior * 1.5)

    def test_broad_mottle_is_subtle_but_fine_grain_remains(self):
        # A prominent tile-sized mark repeats across a frontage. Compare 32px block
        # averages separately from neighboring texels, which carry the fine grain.
        red = self.base[::4]
        blocks = [sum(red[y * 256 + x] for y in range(by, by + 32)
                      for x in range(bx, bx + 32)) / 1024
                  for by in range(0, 256, 32) for bx in range(0, 256, 32)]
        neighbor_delta = sum(abs(red[y * 256 + x] - red[y * 256 + x + 1])
                             for y in range(256) for x in range(255)) / (256 * 255)
        self.assertLess(statistics.pstdev(blocks), 3.5)
        self.assertGreater(neighbor_delta, 2.5)

    def test_color_and_linear_material_channels(self):
        self.assertEqual(set(self.base[3::4]), {255})
        self.assertEqual(set(self.packed[0::4]), {255})  # Reserved; ignored.
        self.assertEqual(set(self.packed[2::4]), {0})    # Non-metal plaster.
        self.assertEqual(set(self.packed[3::4]), {255})
        roughness = self.packed[1::4]
        self.assertGreaterEqual(min(roughness), 184)
        self.assertLessEqual(max(roughness), 247)
        self.assertGreater(max(roughness) - min(roughness), 10)

    def test_maps_match_source_and_png_color_metadata(self):
        for name, pixels, srgb in [
            ("base-color-srgb.png", self.base, True),
            ("metallic-roughness-linear.png", self.packed, False),
        ]:
            path = MAPS / name
            self.assertEqual(path.read_bytes(), material.png(256, 256, pixels, srgb))
            chunks = read_png(path)
            values = dict(chunks)
            self.assertEqual(struct.unpack(">IIBBBBB", values[b"IHDR"]), (256, 256, 8, 6, 0, 0, 0))
            if srgb:
                self.assertEqual(values[b"sRGB"], b"\x00")
                self.assertNotIn(b"gAMA", values)
            else:
                self.assertNotIn(b"sRGB", values)
                self.assertEqual(struct.unpack(">I", values[b"gAMA"])[0], 100000)
            decompressed = zlib.decompress(b"".join(body for kind, body in chunks if kind == b"IDAT"))
            self.assertEqual(len(decompressed), 256 * (1 + 256 * 4))
            rows = []
            for y in range(256):
                offset = y * (1 + 256 * 4)
                self.assertEqual(decompressed[offset], 0)
                rows.append(decompressed[offset + 1:offset + 1 + 256 * 4])
            self.assertEqual(b"".join(rows), pixels)


if __name__ == "__main__":
    unittest.main()
