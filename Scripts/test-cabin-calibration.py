#!/usr/bin/env python3
"""Verify the authored cabin against the source rig and referenced car envelope."""
import ast
import importlib.util
import json
import math
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIRECTORY = ROOT / "Art/Vehicles/cabin-calibration"
SPEC = DIRECTORY / "cabin.json"
SCENE = DIRECTORY / "cabin-calibration.usda"
RIG_TEST = ROOT / "Scripts/test-neutral-rig-study.py"


def bounds(points):
    return ([min(p[i] for p in points) for i in range(3)],
            [max(p[i] for p in points) for i in range(3)])


def box(spec):
    return ([spec["center"][i] - spec["size"][i]/2 for i in range(3)],
            [spec["center"][i] + spec["size"][i]/2 for i in range(3)])


def separated(a, b):
    return any(a[1][i] <= b[0][i] or b[1][i] <= a[0][i] for i in range(3))


def rotated_box_bounds(spec):
    angle = math.radians(spec["rotationXDegrees"])
    half = [n/2 for n in spec["size"]]
    # World-axis AABB encloses the rotated box, making disjointness conservative.
    hy = abs(math.cos(angle))*half[1] + abs(math.sin(angle))*half[2]
    hz = abs(math.sin(angle))*half[1] + abs(math.cos(angle))*half[2]
    c = spec["center"]
    return ([c[0]-half[0], c[1]-hy, c[2]-hz], [c[0]+half[0], c[1]+hy, c[2]+hz])


def triangle_intersects_box(triangle, spec):
    """SAT intersection of a triangle with a (possibly X-rotated) closed box."""
    angle = math.radians(spec.get("rotationXDegrees", 0))
    cosine, sine = math.cos(angle), math.sin(angle)
    center, half = spec["center"], [value/2 for value in spec["size"]]
    points = []
    for point in triangle:
        d = [point[i]-center[i] for i in range(3)]
        points.append((d[0], cosine*d[1]+sine*d[2], -sine*d[1]+cosine*d[2]))
    def subtract(a, b):
        return tuple(a[i]-b[i] for i in range(3))
    def cross(a, b):
        return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
    def dot(a, b):
        return sum(a[i]*b[i] for i in range(3))
    edges = [subtract(points[1], points[0]), subtract(points[2], points[1]), subtract(points[0], points[2])]
    axes = [(1,0,0), (0,1,0), (0,0,1)]
    axes += [cross(edges[0], edges[1])]
    axes += [cross(edge, basis) for edge in edges for basis in ((1,0,0), (0,1,0), (0,0,1))]
    for axis in axes:
        if dot(axis, axis) < 1e-18:
            continue
        projection = [dot(point, axis) for point in points]
        radius = sum(half[i]*abs(axis[i]) for i in range(3))
        if min(projection) > radius + 1e-9 or max(projection) < -radius - 1e-9:
            return False
    return True


def read_array(section, declaration):
    line = next(line.strip() for line in section.splitlines() if line.strip().startswith(declaration + " = "))
    value = line.split(" = ", 1)[1]
    return ast.literal_eval(value[:value.rfind("]") + 1])


class CabinCalibrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec = json.loads(SPEC.read_text())
        cls.usd = SCENE.read_text()
        module_spec = importlib.util.spec_from_file_location("neutral_rig_test", RIG_TEST)
        module = importlib.util.module_from_spec(module_spec)
        module_spec.loader.exec_module(module)
        cls.rig = module.NeutralRigStudyTests()
        cls.rig.setUpClass()
        animation = cls.usd.split('def SkelAnimation "DriverPose"', 1)[1].split('def Camera "Side"', 1)[0]
        cls.rig.animated = read_array(animation, "uniform token[] joints")
        cls.rig.translations[999] = read_array(animation, "float3[] translations")
        cls.rig.rotations[999] = read_array(animation, "quatf[] rotations")
        rig_joints, rig_points = cls.rig.posed(999)
        origin = cls.spec["driverOrigin"]
        cls.joints = [tuple(p[i]+origin[i] for i in range(3)) for p in rig_joints]
        cls.points = [tuple(p[i]+origin[i] for i in range(3)) for p in rig_points]

    def group(self, short_name):
        matches = [i for i, name in enumerate(self.rig.joints) if name.rsplit("/", 1)[-1] == short_name]
        self.assertEqual(len(matches), 1)
        joint = matches[0]
        selected = {i for i in range(len(self.points))
                    if any(self.rig.indices[2*i+k] == joint and self.rig.weights[2*i+k] > 0 for k in (0, 1))}
        self.assertTrue(selected)
        # Include every corner of every triangle touching a selected vertex. Its
        # AABB then encloses those triangles, including their zero-weight ends.
        expanded = set(selected)
        for i in range(0, len(self.rig.triangles), 3):
            triangle = self.rig.triangles[i:i+3]
            if selected.intersection(triangle):
                expanded.update(triangle)
        return [self.points[i] for i in sorted(expanded)]

    def test_generated_scene_and_driver_anchor(self):
        result = subprocess.run(["python3", str(ROOT/"Scripts/build-cabin-calibration.py"), "--check"],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.rig.animated, self.rig.joints)
        self.assertIn('rel skel:animationSource = </Cabin/DriverPose>', self.usd)
        pelvis = self.joints[self.rig.joints.index("Root/Pelvis")]
        expected = [self.spec["driverOrigin"][i] + self.spec["driverPelvisLocal"][i] for i in range(3)]
        self.assertTrue(all(abs(pelvis[i] - expected[i]) < 1e-6 for i in range(3)))
        anchor = re.search(r'def Xform "DriverAnchor" \{\s*double3 xformOp:translate = (\([^\n]+\))', self.usd)
        self.assertIsNotNone(anchor)
        self.assertEqual(tuple(expected), ast.literal_eval(anchor.group(1)))

    def test_exported_geometry_matches_the_authored_dimensions(self):
        for name, key in [("FootwellFloor", "floor"), ("SeatPan", "seatPan"), ("SeatBack", "seatBack")]:
            section = self.usd.split(f'def Cube "{name}"', 1)[1].split("\n    }", 1)[0]
            translation = re.search(r'double3 xformOp:translate = (\([^\n]+\))', section)
            scale = re.search(r'float3 xformOp:scale = (\([^\n]+\))', section)
            rotation = re.search(r'float xformOp:rotateX = ([^\n]+)', section)
            self.assertIsNotNone(translation)
            self.assertIsNotNone(scale)
            self.assertIsNotNone(rotation)
            spec = self.spec[key]
            self.assertEqual(tuple(spec["center"]), ast.literal_eval(translation.group(1)))
            self.assertEqual(tuple(spec["size"]), tuple(2*x for x in ast.literal_eval(scale.group(1))))
            self.assertAlmostEqual(float(rotation.group(1)), spec.get("rotationXDegrees", 0))
        driver = self.usd.split('def SkelRoot "Driver"', 1)[1].split('over "Skeleton"', 1)[0]
        origin = re.search(r'double3 xformOp:translate = (\([^\n]+\))', driver)
        self.assertIsNotNone(origin)
        self.assertEqual(tuple(self.spec["driverOrigin"]), ast.literal_eval(origin.group(1)))
        wheel_section = self.usd.split('def BasisCurves "SteeringWheel"', 1)[1].split("\n    }", 1)[0]
        points = read_array(wheel_section, "point3f[] points")
        self.assertEqual(len(points), self.spec["steering"]["segments"])
        wheel = self.spec["steering"]
        self.assertEqual(read_array(wheel_section, "float[] widths"), [wheel["diameter"]])
        for point in points:
            self.assertAlmostEqual(point[2], wheel["center"][2], places=6)
            self.assertAlmostEqual(math.hypot(point[0]-wheel["center"][0], point[1]-wheel["center"][1]),
                                   wheel["radius"], delta=1e-6)

    def test_floor_seat_roof_and_steering_clearance(self):
        floor, seat, back = box(self.spec["floor"]), box(self.spec["seatPan"]), rotated_box_bounds(self.spec["seatBack"])
        roof, outer = box(self.spec["exteriorRoof"]), box(self.spec["exteriorBody"])
        wheel = self.spec["steering"]
        radius = wheel["radius"] + wheel["diameter"]/2
        wheel_bounds = ([wheel["center"][0]-radius, wheel["center"][1]-radius, wheel["center"][2]-wheel["diameter"]/2],
                        [wheel["center"][0]+radius, wheel["center"][1]+radius, wheel["center"][2]+wheel["diameter"]/2])
        groups = {name: bounds(self.group(name)) for name in ("Pelvis", "Head", "LeftFoot", "RightFoot")}
        for name, group in groups.items():
            for part, obstacle in [("floor", floor), ("seat pan", seat),
                                   ("steering envelope", wheel_bounds), ("roof", roof)]:
                with self.subTest(group=name, part=part):
                    self.assertTrue(separated(group, obstacle), f"{name} conservative bounds overlap {part}")
        for name in ("LeftFoot", "RightFoot"):
            lower, upper = groups[name]
            self.assertGreaterEqual(lower[1], floor[1][1] - 1e-5)
            self.assertLessEqual(lower[1] - floor[1][1], .003)
            for axis in (0, 2):
                self.assertGreaterEqual(lower[axis], floor[0][axis])
                self.assertLessEqual(upper[axis], floor[1][axis])
        pelvis = self.joints[self.rig.joints.index("Root/Pelvis")]
        self.assertGreater(pelvis[1], seat[1][1])
        for axis in (0, 2):
            self.assertGreater(pelvis[axis], seat[0][axis])
            self.assertLess(pelvis[axis], seat[1][axis])
        # One actual bottom-back corner of the reclined backrest lies inside the pan;
        # AABB overlap alone would not prove the two authored pieces connect.
        back_spec = self.spec["seatBack"]
        theta = math.radians(back_spec["rotationXDegrees"])
        half_y, half_z = back_spec["size"][1]/2, back_spec["size"][2]/2
        corner = (back_spec["center"][0],
                  back_spec["center"][1] - half_y*math.cos(theta) - half_z*math.sin(theta),
                  back_spec["center"][2] - half_y*math.sin(theta) + half_z*math.cos(theta))
        self.assertTrue(all(seat[0][i] < corner[i] < seat[1][i] for i in range(3)))
        for hand in ("LeftHand", "RightHand"):
            distance = min(math.hypot(math.hypot(p[0]-wheel["center"][0], p[1]-wheel["center"][1]) -
                                      wheel["radius"], p[2]-wheel["center"][2]) - wheel["diameter"]/2
                           for p in self.group(hand))
            self.assertGreaterEqual(distance, 0)
            self.assertLess(distance, .04)  # A sampled proximity check, not a grip or full collision proof.
        head_gap = roof[0][1] - groups["Head"][1][1]
        self.assertGreaterEqual(head_gap, .02)
        self.assertLessEqual(head_gap, .05)
        self.assertGreater(groups["Pelvis"][0][1] - seat[1][1], .002)
        # This only proves containment by the footprint and below the roof, not
        # clearance against the live game's opaque body/cabin boxes.
        for point in self.points:
            # Whole-mesh vertex sampling is additional evidence, not a triangle collision proof.
            for name, solid in (("floor", floor), ("seat pan", seat)):
                self.assertFalse(all(solid[0][i] < point[i] < solid[1][i] for i in range(3)),
                                 f"driver vertex penetrates {name}")
            offset = [point[i] - back_spec["center"][i] for i in range(3)]
            local = (offset[0], math.cos(theta)*offset[1] + math.sin(theta)*offset[2],
                     -math.sin(theta)*offset[1] + math.cos(theta)*offset[2])
            self.assertFalse(all(abs(local[i]) < back_spec["size"][i]/2 for i in range(3)),
                             "driver vertex penetrates seat back")
            rim_distance = math.hypot(math.hypot(point[0]-wheel["center"][0], point[1]-wheel["center"][1]) -
                                      wheel["radius"], point[2]-wheel["center"][2]) - wheel["diameter"]/2
            self.assertGreaterEqual(rim_distance, 0, "driver vertex penetrates steering rim")
            self.assertTrue(outer[0][0] <= point[0] <= outer[1][0])
            self.assertTrue(outer[0][2] <= point[2] <= outer[1][2])
            self.assertGreaterEqual(point[1], outer[0][1])
            self.assertLess(point[1], roof[0][1])
        print(f"\nCabin clearance: pelvis-to-pan {pelvis[1]-seat[1][1]:.4f} m; "
              f"pelvis skin-to-pan {groups['Pelvis'][0][1]-seat[1][1]:.4f} m; "
              f"head-to-roof {head_gap:.4f} m; sole-to-floor "
              f"{groups['LeftFoot'][0][1]-floor[1][1]:.4f}/{groups['RightFoot'][0][1]-floor[1][1]:.4f} m.")

    def test_full_static_mesh_has_no_triangle_intersection_with_cabin_solids(self):
        for index in range(0, len(self.rig.triangles), 3):
            triangle = [self.points[i] for i in self.rig.triangles[index:index+3]]
            for name in ("floor", "seatPan", "seatBack"):
                self.assertFalse(triangle_intersects_box(triangle, self.spec[name]),
                                 f"driver triangle {index//3} intersects {name}")

    def test_triangle_box_check_detects_crossing_without_inside_vertices(self):
        solid = {"center": [0, 0, 0], "size": [2, 2, 2]}
        self.assertTrue(triangle_intersects_box([(-2, 0, 0), (2, 0, 0), (0, 2, 0)], solid))
        self.assertTrue(triangle_intersects_box([(0, 0, 0), (.5, 0, 0), (0, .5, 0)], solid))
        self.assertFalse(triangle_intersects_box([(2, 0, 0), (3, 0, 0), (2, 1, 0)], solid))
        rotated = {"center": [0, 0, 0], "size": [2, 2, 2], "rotationXDegrees": 45}
        self.assertTrue(triangle_intersects_box([(0, 0, 0), (.5, 0, 0), (0, .5, 0)], rotated))
        self.assertFalse(triangle_intersects_box([(3, 0, 0), (4, 0, 0), (3, 1, 0)], rotated))

    def test_authored_parts_within_original_footprint(self):
        exterior = box(self.spec["exteriorBody"])
        roof = box(self.spec["exteriorRoof"])
        for name in ("floor", "seatPan", "seatBack"):
            item = rotated_box_bounds(self.spec[name]) if name == "seatBack" else box(self.spec[name])
            with self.subTest(part=name):
                for axis in (0, 2):
                    self.assertGreaterEqual(item[0][axis], exterior[0][axis])
                    self.assertLessEqual(item[1][axis], exterior[1][axis])
                self.assertGreaterEqual(item[0][1], exterior[0][1] - 1e-6)
                self.assertLess(item[1][1], roof[0][1])
        wheel = self.spec["steering"]
        radius = wheel["radius"] + wheel["diameter"]/2
        self.assertGreaterEqual(wheel["center"][0] - radius, exterior[0][0])
        self.assertLessEqual(wheel["center"][0] + radius, exterior[1][0])
        self.assertGreaterEqual(wheel["center"][2] - wheel["diameter"]/2, exterior[0][2])
        self.assertLessEqual(wheel["center"][2] + wheel["diameter"]/2, exterior[1][2])
        self.assertGreaterEqual(wheel["center"][1] - radius, exterior[0][1])
        self.assertLess(wheel["center"][1] + radius, roof[0][1])
        pin = json.loads((ROOT/"Package.resolved").read_text())["pins"][0]["state"]["revision"]
        self.assertEqual(pin, self.spec["referenceEngineRevision"], "Recheck real car geometry when changing the pin")

    @unittest.skipUnless(os.environ.get("MONSOON_AEGIS_CHECKOUT"), "set MONSOON_AEGIS_CHECKOUT to verify source car dimensions")
    def test_reference_matches_exact_pinned_engine(self):
        engine = Path(os.environ["MONSOON_AEGIS_CHECKOUT"])
        revision = subprocess.check_output(["git", "-C", str(engine), "rev-parse", "HEAD"], text=True).strip()
        self.assertEqual(revision, self.spec["referenceEngineRevision"])
        status = subprocess.check_output(["git", "-C", str(engine), "status", "--porcelain", "--",
                                          "Sources/Render/StreetRenderer.swift"], text=True)
        self.assertEqual(status, "", "Engine renderer must match its recorded revision")
        source = (engine/"Sources/Render/StreetRenderer.swift").read_text()
        actors = source.split("private static func actors(", 1)[1].split("for x: Float", 1)[0]
        matches = re.findall(r'add\(\s*(\[[^\]]+\])\s*,\s*(\[[^\]]+\])', actors)
        self.assertEqual(len(matches), 3)
        for (center, size), name in zip(matches, ("exteriorBody", "exteriorCabin", "exteriorRoof")):
            self.assertEqual(ast.literal_eval(center), self.spec[name]["center"])
            self.assertEqual(ast.literal_eval(size), self.spec[name]["size"])

    @unittest.skipUnless(shutil.which("usdchecker"), "USD checker unavailable")
    def test_usd_schema_validation(self):
        result = subprocess.run(["usdchecker", "--strict", str(SCENE)], text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
