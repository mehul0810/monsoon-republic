#!/usr/bin/env python3
"""Check route compilation preserves supported data and rejects lost channels."""
import base64
import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "Scripts" / "build-route-decoration.py"
SOURCE = ROOT / "Assets" / "Environment"
spec = importlib.util.spec_from_file_location("route_decoration", SCRIPT)
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class RouteDecorationBuilderTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in ("room-awning.mesh.json", "room-awning-textured.mesh.json"):
            shutil.copyfile(SOURCE / name, self.root / name)

    def edit(self, name, change):
        path = self.root / name
        mesh = json.loads(path.read_text())
        change(mesh)
        path.write_text(json.dumps(mesh))

    def test_generated_meshes_are_current_and_keep_color_and_geometry(self):
        outputs = builder.build(self.root)
        for name, data in outputs.items():
            self.assertEqual(data, (SOURCE / name).read_bytes())
        old = json.loads((self.root / "room-awning-textured.mesh.json").read_text())
        combined = json.loads(outputs["route-decoration.mesh.json"])
        flat = json.loads(outputs["route-decoration-untextured.mesh.json"])
        self.assertEqual(combined["linearColor"], old["linearColor"])
        self.assertEqual(flat["vertices"], [row[:6] for row in combined["vertices"]])
        self.assertEqual(flat["indices"], combined["indices"])
        for before, after in zip(old["vertices"], combined["vertices"]):
            self.assertEqual(after, before[:6] + [before[6] * 0.5, before[7]])
        image, atlas = old["baseColor"], combined["baseColor"]
        self.assertEqual(atlas["width"], image["width"] * 2)
        self.assertEqual(atlas["height"], image["height"])
        original = base64.b64decode(image["srgbRGBA"], validate=True)
        packed = base64.b64decode(atlas["srgbRGBA"], validate=True)
        w = image["width"]
        for y in range(image["height"]):
            self.assertEqual(packed[y * w * 8:y * w * 8 + w * 4], original[y * w * 4:(y + 1) * w * 4])
            self.assertEqual(packed[y * w * 8 + w * 4:y * w * 8 + (w + 1) * 4],
                             original[(y + 1) * w * 4 - 4:(y + 1) * w * 4])

    def test_unsupported_material_channels_are_rejected(self):
        name = "room-awning-textured.mesh.json"
        for field in ("normalMap", "metallicRoughness", "metallicRoughnessMap", "emissive", "occlusion"):
            with self.subTest(field=field):
                shutil.copyfile(SOURCE / name, self.root / name)
                self.edit(name, lambda mesh: mesh.update({field: {}}))
                with self.assertRaisesRegex(builder.BuildError, "unsupported fields"):
                    builder.build(self.root)
        shutil.copyfile(SOURCE / name, self.root / name)
        self.edit(name, lambda mesh: mesh["baseColor"].update({"colorSpaceOverride": "linear"}))
        with self.assertRaisesRegex(builder.BuildError, "unsupported fields"):
            builder.build(self.root)
        self.assertFalse((self.root / "route-decoration.mesh.json").exists())
        self.assertFalse((self.root / "route-decoration-untextured.mesh.json").exists())
        shutil.copyfile(SOURCE / name, self.root / name)
        self.edit("room-awning.mesh.json", lambda mesh: mesh.update({"normalMap": {}}))
        with self.assertRaisesRegex(builder.BuildError, "unsupported fields"):
            builder.build(self.root)

    def test_unsupported_vertex_and_mismatched_variants_are_rejected(self):
        name = "room-awning-textured.mesh.json"
        self.edit(name, lambda mesh: mesh["vertices"][0].append(0.5))
        with self.assertRaisesRegex(builder.BuildError, "unsupported vertex"):
            builder.build(self.root)
        shutil.copyfile(SOURCE / name, self.root / name)
        self.edit(name, lambda mesh: mesh["vertices"][0].__setitem__(0, mesh["vertices"][0][0] + 0.1))
        with self.assertRaisesRegex(builder.BuildError, "identical geometry"):
            builder.build(self.root)

    def test_duplicate_source_fields_are_rejected(self):
        path = self.root / "room-awning-textured.mesh.json"
        raw = path.read_text()
        self.assertIn('"version":2', raw)
        path.write_text(raw.replace('"version":2', '"version":2,"version":2', 1))
        with self.assertRaisesRegex(builder.BuildError, "Duplicate field"):
            builder.build(self.root)

    def test_unrepresentable_atlas_and_nonfinite_values_are_rejected(self):
        name = "room-awning-textured.mesh.json"
        self.edit(name, lambda mesh: mesh["baseColor"].update({"width": 129}))
        with self.assertRaisesRegex(builder.BuildError, "cannot fit"):
            builder.build(self.root)
        shutil.copyfile(SOURCE / name, self.root / name)
        self.edit(name, lambda mesh: mesh["vertices"][0].__setitem__(0, float("nan")))
        with self.assertRaisesRegex(builder.BuildError, "non-finite"):
            builder.build(self.root)


if __name__ == "__main__":
    unittest.main()
