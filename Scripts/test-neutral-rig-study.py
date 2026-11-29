#!/usr/bin/env python3
"""Check the exported neutral rig, anchors and authored pose data without a DCC."""
import ast
import math
import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT / "Art/Characters/neutral-rig-study/neutral-rig-study.usda"
PREVIEW = ROOT / "Art/Characters/neutral-rig-study/preview.usda"


def read_array(section, declaration):
    line = next(line.strip() for line in section.splitlines() if line.strip().startswith(declaration + " = "))
    value = line.split(" = ", 1)[1]
    return ast.literal_eval(value[:value.rfind("]") + 1])


def samples(section, declaration):
    match = re.search(re.escape(declaration) + r" = \{\n(.*?)\n\s*\}", section, re.DOTALL)
    if not match:
        raise ValueError(f"missing {declaration}")
    result = {}
    for line in match.group(1).splitlines():
        frame, value = line.strip().rstrip(",").split(":", 1)
        result[int(frame)] = ast.literal_eval(value.strip())
    return result


def mul(a, b):
    aw, ax, ay, az = a
    bw, bx, by, bz = b
    return (aw*bw-ax*bx-ay*by-az*bz, aw*bx+ax*bw+ay*bz-az*by,
            aw*by-ax*bz+ay*bw+az*bx, aw*bz+ax*by-ay*bx+az*bw)


def rotate(q, v):
    # Match unit-quaternion rotation. Normalize for the six-decimal USD encoding.
    length = math.sqrt(sum(x*x for x in q))
    w, x, y, z = (v / length for v in q)
    p = mul(mul((w, x, y, z), (0, *v)), (w, -x, -y, -z))
    return p[1:]


def add(a, b):
    return tuple(a[i] + b[i] for i in range(3))


def sub(a, b):
    return tuple(a[i] - b[i] for i in range(3))


class NeutralRigStudyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.usd = ASSET.read_text()
        skeleton = cls.usd.split('def Skeleton "Skeleton"', 1)[1].split('def SkelAnimation', 1)[0]
        animation = cls.usd.split('def SkelAnimation "Animation"', 1)[1].split('def Mesh "Body"', 1)[0]
        body = cls.usd.split('def Mesh "Body"', 1)[1].split('def Scope "NeutralAnchors"', 1)[0]
        cls.joints = read_array(skeleton, "uniform token[] joints")
        cls.bind = read_array(skeleton, "uniform matrix4d[] bindTransforms")
        cls.rest = read_array(skeleton, "uniform matrix4d[] restTransforms")
        cls.animated = read_array(animation, "uniform token[] joints")
        cls.translations = samples(animation, "float3[] translations.timeSamples")
        cls.rotations = samples(animation, "quatf[] rotations.timeSamples")
        cls.points = read_array(body, "point3f[] points")
        cls.normals = read_array(body, "normal3f[] normals")
        cls.triangles = read_array(body, "int[] faceVertexIndices")
        cls.counts = read_array(body, "int[] faceVertexCounts")
        cls.indices = read_array(body, "int[] primvars:skel:jointIndices")
        cls.weights = read_array(body, "float[] primvars:skel:jointWeights")

    def test_units_dimensions_and_reference_anchors(self):
        self.assertIn('metersPerUnit = 1', self.usd)
        self.assertIn('upAxis = "Y"', self.usd)
        self.assertAlmostEqual(min(p[1] for p in self.points), 0, places=6)
        self.assertGreater(max(p[1] for p in self.points), 1.80)
        self.assertLess(max(p[1] for p in self.points), 1.82)
        for name, location in [("LeftSole", "(-0.105, 0, -0.055)"),
                               ("RightSole", "(0.105, 0, -0.055)"),
                               ("SeatReference", "(0, 0.93, 0)"),
                               ("SeatPlaneTarget", "(0, 0.52, 0)")]:
            self.assertIn(f'def Xform "{name}" {{ double3 xformOp:translate = {location}', self.usd)
        soles = [p for p in self.points if abs(p[1]) < 1e-7]
        self.assertTrue(any(p[0] < -.04 for p in soles) and any(p[0] > .04 for p in soles))

    def test_hierarchy_bind_skin_and_mesh_are_well_formed(self):
        self.assertEqual(self.joints, [
            "Root", "Root/Pelvis", "Root/Pelvis/Spine", "Root/Pelvis/Spine/Chest",
            "Root/Pelvis/Spine/Chest/Neck", "Root/Pelvis/Spine/Chest/Neck/Head",
            "Root/Pelvis/Spine/Chest/LeftUpperArm",
            "Root/Pelvis/Spine/Chest/LeftUpperArm/LeftForearm",
            "Root/Pelvis/Spine/Chest/LeftUpperArm/LeftForearm/LeftHand",
            "Root/Pelvis/Spine/Chest/RightUpperArm",
            "Root/Pelvis/Spine/Chest/RightUpperArm/RightForearm",
            "Root/Pelvis/Spine/Chest/RightUpperArm/RightForearm/RightHand",
            "Root/Pelvis/LeftThigh", "Root/Pelvis/LeftThigh/LeftShin",
            "Root/Pelvis/LeftThigh/LeftShin/LeftFoot", "Root/Pelvis/RightThigh",
            "Root/Pelvis/RightThigh/RightShin", "Root/Pelvis/RightThigh/RightShin/RightFoot",
        ])
        self.assertEqual(len(set(self.joints)), len(self.joints))
        self.assertEqual(len(self.joints), len(self.bind))
        self.assertEqual(len(self.joints), len(self.rest))
        for i, name in enumerate(self.joints):
            parent = name.rpartition("/")[0]
            if parent:
                self.assertIn(parent, self.joints[:i])
                p = self.joints.index(parent)
                for axis in range(3):
                    self.assertAlmostEqual(self.bind[i][3][axis], self.bind[p][3][axis] + self.rest[i][3][axis], places=6)
        self.assertEqual(len(self.points), len(self.normals))
        self.assertEqual(len(self.indices), 2 * len(self.points))
        self.assertEqual(len(self.weights), len(self.indices))
        self.assertTrue(all(0 <= index < len(self.joints) for index in self.indices))
        for i in range(0, len(self.weights), 2):
            self.assertTrue(all(0 <= w <= 1 for w in self.weights[i:i+2]))
            self.assertAlmostEqual(sum(self.weights[i:i+2]), 1, places=6)
        self.assertTrue(all(abs(sum(x*x for x in n)-1) < 1e-5 for n in self.normals))
        self.assertEqual(len(self.triangles), 3 * len(self.counts))
        self.assertTrue(all(n == 3 for n in self.counts))
        for i in range(0, len(self.triangles), 3):
            a, b, c = (self.points[index] for index in self.triangles[i:i+3])
            u, v = sub(b, a), sub(c, a)
            cross = (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])
            self.assertGreater(sum(x*x for x in cross), 1e-12)

    def posed(self, frame):
        global_pos, global_rot = [], []
        animated = {name: i for i, name in enumerate(self.animated)}
        for i, name in enumerate(self.joints):
            a = animated.get(name)
            translation = self.rest[i][3][:3] if a is None else self.translations[frame][a]
            rotation = (1, 0, 0, 0) if a is None else self.rotations[frame][a]
            parent = name.rpartition("/")[0]
            if parent:
                p = self.joints.index(parent)
                global_pos.append(add(global_pos[p], rotate(global_rot[p], translation)))
                global_rot.append(mul(global_rot[p], rotation))
            else:
                global_pos.append(tuple(translation))
                global_rot.append(tuple(rotation))
        deformed = []
        for vertex, point in enumerate(self.points):
            result = [0., 0., 0.]
            for influence in (0, 1):
                offset = vertex * 2 + influence
                j, w = self.indices[offset], self.weights[offset]
                p = add(global_pos[j], rotate(global_rot[j], sub(point, self.bind[j][3][:3])))
                for axis in range(3): result[axis] += w * p[axis]
            deformed.append(tuple(result))
        return global_pos, deformed

    def test_neutral_arm_and_hypothetical_seated_pose(self):
        self.assertEqual(set(self.translations), {0, 15, 30, 45, 60})
        self.assertEqual(set(self.rotations), set(self.translations))
        neutral_joints, neutral = self.posed(0)
        _, raised = self.posed(15)
        seated_joints, seated = self.posed(45)
        _, returned = self.posed(60)
        self.assertLess(max(math.dist(a, b) for a, b in zip(self.points, neutral)), 1e-5)
        self.assertLess(max(math.dist(a, b) for a, b in zip(neutral, returned)), 1e-5)
        self.assertGreater(max(math.dist(a, b) for a, b in zip(neutral, raised)), .2)
        self.assertAlmostEqual(neutral_joints[self.joints.index("Root/Pelvis")][1], .93, places=5)
        self.assertAlmostEqual(seated_joints[self.joints.index("Root/Pelvis")][1], .52, places=5)
        for i, p in enumerate(self.points):
            if abs(p[1]) < 1e-7:  # Soles remain on the hypothetical floor in the seated pose.
                self.assertAlmostEqual(seated[i][1], 0, delta=1e-5)

    @unittest.skipUnless(shutil.which("usdchecker"), "Apple/OpenUSD checker unavailable")
    def test_usd_schema_validation(self):
        for path in (ASSET, PREVIEW):
            with self.subTest(path=path.name):
                result = subprocess.run(["usdchecker", "--strict", str(path)], text=True, capture_output=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
