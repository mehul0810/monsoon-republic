#!/usr/bin/env python3
"""Build an offline, reversible anchor-path study; this is not gameplay animation."""
import argparse
import copy
import importlib.util
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CABIN = ROOT / "Art/Vehicles/cabin-calibration/cabin.json"
OUTPUT_DIR = ROOT / "Art/Vehicles/transition-calibration"
PROFILE = OUTPUT_DIR / "anchor-path.json"
SCENE = OUTPUT_DIR / "anchor-path.usda"


def cabin_reference():
    # Reuse the existing source-rig evaluator so the proxies follow the actual
    # authored seated pose, including triangles incident to each joint group.
    path = ROOT / "Scripts/test-cabin-calibration.py"
    module_spec = importlib.util.spec_from_file_location("cabin_calibration", path)
    module = importlib.util.module_from_spec(module_spec)
    module_spec.loader.exec_module(module)
    case = module.CabinCalibrationTests()
    case.setUpClass()
    body = json.loads(CABIN.read_text())
    pelvis = case.joints[case.rig.joints.index("Root/Pelvis")]
    head = case.joints[case.rig.joints.index("Root/Pelvis/Spine/Chest/Neck/Head")]
    result = {"pelvis": pelvis, "head": head}
    for side in ("Left", "Right"):
        joint = case.joints[next(i for i, name in enumerate(case.rig.joints) if name.endswith(side + "Foot"))]
        low, high = module.bounds(case.group(side + "Foot"))
        foot = (joint[0], low[1], joint[2])
        result[side.lower()] = foot
        result[side.lower() + "Bounds"] = ([low[i]-foot[i] for i in range(3)],
                                          [high[i]-foot[i] for i in range(3)])
    for name in ("Pelvis", "Head"):
        low, high = module.bounds(case.group(name))
        anchor = result[name.lower()]
        result[name.lower() + "Bounds"] = ([low[i]-anchor[i] for i in range(3)],
                                          [high[i]-anchor[i] for i in range(3)])
    return body, result


def add(a, b):
    return [a[i] + b[i] for i in range(3)]


def build_profile():
    body, rig = cabin_reference()
    outer = body["exteriorBody"]
    cabin = body["exteriorCabin"]
    roof = body["exteriorRoof"]
    side = outer["center"][0] - outer["size"][0]/2
    roof_bottom = roof["center"][1] - roof["size"][1]/2
    sill = outer["center"][1] - outer["size"][1]/2
    # This proposed opening is derived from the recorded outer boxes. It is not
    # present in the opaque live car and requires a future authored door.
    door = {"planeX": side, "bottom": sill, "top": roof_bottom,
            "front": cabin["center"][2] - cabin["size"][2]/2,
            "rear": roof["center"][2] + roof["size"][2]/2}
    seat, head, left, right = (list(rig[n]) for n in ("pelvis", "head", "left", "right"))
    head_offset = [head[i]-seat[i] for i in range(3)]
    # The artist-chosen offsets define a simple two-support proxy study. They
    # do not encode a skeleton, door motion, foot roll, or actual gameplay.
    approach = side - .645
    staged = side - .495
    near = side - .175
    doorway = side + .060
    transfer = seat[0] - .270
    outside_l = side - .195
    outside_r = side - .135
    inside_r = body["floor"]["center"][0] - .220
    sole = left[1]
    # The existing road is centred at Y=0 with height 0.07 m.
    # This is a parked-on-road control; sidewalks and slopes are not modeled.
    ground = .035
    z = seat[2]
    def frame(t, hip, left_foot, right_foot, upright=False):
        p = [hip, .93 + ground if upright else seat[1], z]
        h = [hip, 1.64 + ground, z] if upright else add(p, head_offset)
        return {"frame": t, "pelvis": p, "head": h, "leftFoot": left_foot, "rightFoot": right_foot}
    keys = [
        frame(0, approach, [approach-.105, ground, z-.055], [approach+.105, ground, z-.055], True),
        frame(10, staged, [staged-.105, ground, z-.055], [staged+.105, ground, z-.055]),
        frame(20, near, [side-.415, ground, z-.055], [outside_r, ground, z-.055]),
        frame(30, near, [side-.415, ground, z-.055], [outside_r, sole, right[2]]),
        frame(40, doorway, [outside_l, ground, z-.055], [inside_r, sole, right[2]]),
        frame(50, transfer, [outside_l, ground, z-.055], right),
        frame(60, transfer, [outside_l, sole, left[2]], right),
        frame(70, transfer, left, right),
        frame(80, seat[0], left, right),
    ]
    reverse = [dict(copy.deepcopy(key), frame=160-key["frame"]) for key in reversed(keys[:-1])]
    return {"version": 1, "fps": 60, "opening": door, "approachGroundTop": ground,
            "landmarks": {"approach": keys[0]["pelvis"], "doorway": keys[4]["pelvis"], "seated": seat},
            "proxyBounds": {name: rig[name + "Bounds"] for name in ("pelvis", "head", "left", "right")},
            "seatAnchor": seat, "keyframes": keys + reverse}


def box_at(point, relative):
    return ([point[i]+relative[0][i] for i in range(3)], [point[i]+relative[1][i] for i in range(3)])


def sampled(keys):
    for a, b in zip(keys, keys[1:]):
        distance = b["frame"]-a["frame"]
        if distance <= 0:
            raise ValueError("keyframe order")
        for frame in range(a["frame"], b["frame"]):
            t = (frame-a["frame"])/distance
            yield frame, {name: [a[name][i]*(1-t)+b[name][i]*t for i in range(3)]
                          for name in ("pelvis", "head", "leftFoot", "rightFoot")}
    yield keys[-1]["frame"], {name: keys[-1][name] for name in ("pelvis", "head", "leftFoot", "rightFoot")}


def validate(profile, cabin):
    """Validate selected anchor proxies, not a full rig or the opaque live car."""
    errors = []
    opening = profile["opening"]
    outer, floor, roof = (cabin[n] for n in ("exteriorBody", "floor", "exteriorRoof"))
    side = outer["center"][0] - outer["size"][0]/2
    floor_low = [floor["center"][i]-floor["size"][i]/2 for i in range(3)]
    floor_high = [floor["center"][i]+floor["size"][i]/2 for i in range(3)]
    roof_low = [roof["center"][i]-roof["size"][i]/2 for i in range(3)]
    roof_high = [roof["center"][i]+roof["size"][i]/2 for i in range(3)]
    def overlaps(a, b):
        return all(a[0][i] < b[1][i] and b[0][i] < a[1][i] for i in range(3))
    def support(point, b):
        grounded = abs(point[1]-profile["approachGroundTop"]) <= .002 and b[1][0] <= side
        on_floor = (abs(point[1]-floor_high[1]) <= .002 and
                    all(b[0][i] >= floor_low[i] and b[1][i] <= floor_high[i] for i in (0, 2)))
        return grounded or on_floor
    keys = profile["keyframes"]
    if opening["planeX"] != side or not (opening["bottom"] < opening["top"] and opening["front"] < opening["rear"]):
        errors.append("invalid_opening")
    if any(not math.isfinite(value) for key in keys for name in ("pelvis", "head", "leftFoot", "rightFoot") for value in key[name]):
        return errors + ["nonfinite_anchor"]
    if (profile["landmarks"]["approach"] != keys[0]["pelvis"] or
            profile["landmarks"]["doorway"] != keys[4]["pelvis"] or
            profile["landmarks"]["seated"] != profile["seatAnchor"]):
        errors.append("landmark_mismatch")
    first = keys[0]
    if any(box_at(first[name], profile["proxyBounds"][proxy])[1][0] >= side
           for name, proxy in (("pelvis", "pelvis"), ("head", "head"), ("leftFoot", "left"), ("rightFoot", "right"))):
        errors.append("approach_inside_footprint")
    middle = next((key for key in keys if key["frame"] == 80), None)
    if middle is None or any(abs(middle["pelvis"][i]-profile["seatAnchor"][i]) > 1e-6 for i in range(3)):
        errors.append("seat_anchor_mismatch")
    else:
        for name, proxy in (("leftFoot", "left"), ("rightFoot", "right")):
            b = box_at(middle[name], profile["proxyBounds"][proxy])
            if not (abs(middle[name][1]-floor_high[1]) <= .002 and
                    all(b[0][i] >= floor_low[i] and b[1][i] <= floor_high[i] for i in (0, 2))):
                errors.append(f"seat_foot_not_on_floor:{name}")
    for left, right in zip(keys, reversed(keys)):
        if left["frame"] + right["frame"] != 160 or any(
            abs(left[name][i]-right[name][i]) > 1e-6
            for name in ("pelvis", "head", "leftFoot", "rightFoot") for i in range(3)):
            errors.append("not_reversible")
            break
    for frame, pose in sampled(keys):
        boxes = {name: box_at(pose[name], profile["proxyBounds"][proxy])
                 for name, proxy in (("pelvis", "pelvis"), ("head", "head"), ("leftFoot", "left"), ("rightFoot", "right"))}
        if not (support(pose["leftFoot"], boxes["leftFoot"]) or support(pose["rightFoot"], boxes["rightFoot"])):
            errors.append(f"unsupported:{frame}")
        for name, b in boxes.items():
            if b[0][0] <= opening["planeX"] <= b[1][0]:
                if b[0][1] < opening["bottom"] or b[1][1] > opening["top"] or b[0][2] < opening["front"] or b[1][2] > opening["rear"]:
                    errors.append(f"opening:{name}:{frame}")
        for name, b in boxes.items():
            if overlaps(b, (roof_low, roof_high)):
                errors.append(f"roof:{name}:{frame}")
            if overlaps(b, (floor_low, floor_high)):
                errors.append(f"floor:{name}:{frame}")
    return errors


def num(value):
    value = round(value, 6)
    return "0" if value == 0 else f"{value:.6f}".rstrip("0").rstrip(".")


def vec(values):
    return "(" + ", ".join(num(value) for value in values) + ")"


def build_scene(profile):
    lines = ['#usda 1.0', '(', '    defaultPrim = "Study"', '    metersPerUnit = 1', '    upAxis = "Y"',
             '    startTimeCode = 0', '    endTimeCode = 160', '    timeCodesPerSecond = 60', ')',
             'def Xform "Study" {', '    def Xform "Cabin" (',
             '        prepend references = @../cabin-calibration/cabin-calibration.usda@', '    ) {',
             '        over "Driver" {', '            token visibility = "invisible"', '        }', '    }']
    opening = profile["opening"]
    corners = [(opening["planeX"], opening["bottom"], opening["front"]),
               (opening["planeX"], opening["bottom"], opening["rear"]),
               (opening["planeX"], opening["top"], opening["rear"]),
               (opening["planeX"], opening["top"], opening["front"])]
    lines += ['    def BasisCurves "ProposedOpening" {', '        uniform token type = "linear"',
              '        uniform token wrap = "periodic"', '        int[] curveVertexCounts = [4]',
              '        point3f[] points = [' + ", ".join(vec(p) for p in corners) + ']',
              '        float[] widths = [0.012] ( interpolation = "constant" )',
              '        color3f[] primvars:displayColor = [(0.95, 0.55, 0.12)] ( interpolation = "constant" )', '    }']
    colors = {"pelvis": (0.95, .22, .12), "head": (.95, .80, .15),
              "leftFoot": (.2, .85, .35), "rightFoot": (.25, .55, 1)}
    for name, color in colors.items():
        lines += [f'    def Sphere "{name}" {{', '        double radius = 0.045',
                  f'        color3f[] primvars:displayColor = [{vec(color)}] ( interpolation = "constant" )',
                  '        double3 xformOp:translate.timeSamples = {']
        for key in profile["keyframes"]:
            lines.append(f'            {key["frame"]}: {vec(key[name])},')
        lines += ['        }', '        uniform token[] xformOpOrder = ["xformOp:translate"]', '    }']
    lines += ['    def Camera "Front" {', '        float focalLength = 28',
              '        double3 xformOp:translate = (-0.85, 1.1, -4.8)', '        float xformOp:rotateY = 180',
              '        uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateY"]', '    }',
              '    def Camera "Side" {', '        float focalLength = 28',
              '        double3 xformOp:translate = (4.8, 1.1, 0.15)', '        float xformOp:rotateY = 90',
              '        uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateY"]', '    }',
              '    def DistantLight "Key" {', '        float inputs:intensity = 2000',
              '        color3f inputs:color = (1, 1, 1)', '    }', '}']
    return ("\n".join(lines)+"\n").encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="validate and compare generated files")
    args = parser.parse_args()
    profile = build_profile()
    errors = validate(profile, json.loads(CABIN.read_text()))
    if errors:
        parser.exit(1, "Anchor path failed: " + ", ".join(errors[:12]) + "\n")
    outputs = {PROFILE: (json.dumps(profile, indent=2)+"\n").encode(), SCENE: build_scene(profile)}
    if args.check:
        for path, data in outputs.items():
            if not path.is_file() or path.read_bytes() != data:
                parser.exit(1, f"{path.name} does not match the generated output.\n")
        print("Driver anchor study matches its source and passes proxy checks.")
    else:
        OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
        for path, data in outputs.items():
            path.write_bytes(data)
        print("Wrote the driver anchor study.")


if __name__ == "__main__":
    main()
