#!/usr/bin/env python3
"""Build the private, non-gameplay cabin/driver calibration USD scene."""
import argparse
import ast
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIRECTORY = ROOT / "Art/Vehicles/cabin-calibration"
SOURCE = DIRECTORY / "cabin.json"
OUTPUT = DIRECTORY / "cabin-calibration.usda"
RIG = ROOT / "Art/Characters/neutral-rig-study/neutral-rig-study.usda"


def read_array(section, declaration):
    line = next(line.strip() for line in section.splitlines() if line.strip().startswith(declaration + " = "))
    value = line.split(" = ", 1)[1]
    return ast.literal_eval(value[:value.rfind("]") + 1])


def number(value):
    text = f"{value:.6f}".rstrip("0").rstrip(".")
    return text if text and text != "-0" else "0"


def vec(values):
    return "(" + ", ".join(number(value) for value in values) + ")"


def quat(euler):
    # XYZ joint rotation, applied X then Y then Z.
    def multiply(a, b):
        aw, ax, ay, az = a
        bw, bx, by, bz = b
        return (aw*bw-ax*bx-ay*by-az*bz, aw*bx+ax*bw+ay*bz-az*by,
                aw*by-ax*bz+ay*bw+az*bx, aw*bz+ax*by-ay*bx+az*bw)
    x, y, z = (math.radians(value) / 2 for value in euler)
    qx = (math.cos(x), math.sin(x), 0, 0)
    qy = (math.cos(y), 0, math.sin(y), 0)
    qz = (math.cos(z), 0, 0, math.sin(z))
    return multiply(multiply(qz, qy), qx)


def cube(name, spec, color):
    center, size = spec["center"], spec["size"]
    rotation = spec.get("rotationXDegrees", 0)
    return [f'    def Cube "{name}" {{', '        double size = 2',
            f'        color3f[] primvars:displayColor = [{vec(color)}] ( interpolation = "constant" )',
            f'        double3 xformOp:translate = {vec(center)}', f'        float xformOp:rotateX = {number(rotation)}',
            f'        float3 xformOp:scale = {vec([x / 2 for x in size])}',
            '        uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateX", "xformOp:scale"]', '    }']


def outline(name, spec, color):
    center, size = spec["center"], spec["size"]
    corners = [(center[0]+x*size[0]/2, center[1]+y*size[1]/2, center[2]+z*size[2]/2)
               for x, y, z in [(-1,-1,-1), (1,-1,-1), (1,1,-1), (-1,1,-1),
                               (-1,-1,1), (1,-1,1), (1,1,1), (-1,1,1)]]
    edges = [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
    points = [corners[index] for edge in edges for index in edge]
    return [f'    def BasisCurves "{name}" {{', '        uniform token type = "linear"',
            '        uniform token wrap = "nonperiodic"',
            '        int[] curveVertexCounts = [' + ", ".join(["2"] * len(edges)) + ']',
            '        point3f[] points = [' + ", ".join(vec(p) for p in points) + ']',
            '        float[] widths = [0.006] ( interpolation = "constant" )',
            f'        color3f[] primvars:displayColor = [{vec(color)}] ( interpolation = "constant" )', '    }']


def build():
    spec = json.loads(SOURCE.read_text())
    if spec["version"] != 1 or spec["units"] != "metres":
        raise ValueError("Unsupported cabin calibration source")
    skeleton = RIG.read_text().split('def Skeleton "Skeleton"', 1)[1].split('def SkelAnimation', 1)[0]
    joints = read_array(skeleton, "uniform token[] joints")
    rest = read_array(skeleton, "uniform matrix4d[] restTransforms")
    if len(joints) != len(rest) or len(set(joints)) != len(joints):
        raise ValueError("Invalid source rig")
    by_short_name = {name.rsplit("/", 1)[-1]: i for i, name in enumerate(joints)}
    if len(by_short_name) != len(joints) or any(name not in by_short_name for name in spec["jointRotationDegrees"]):
        raise ValueError("Calibration joints no longer match the rig")
    translations = [list(matrix[3][:3]) for matrix in rest]
    translations[by_short_name["Pelvis"]] = spec["driverPelvisLocal"]
    rotations = [(1, 0, 0, 0)] * len(joints)
    for name, angles in spec["jointRotationDegrees"].items():
        rotations[by_short_name[name]] = quat(angles)
    wheel = spec["steering"]
    if not 8 <= wheel["segments"] <= 64:
        raise ValueError("Invalid steering reference resolution")
    wheel_points = [(wheel["center"][0] + wheel["radius"] * math.cos(i*2*math.pi/wheel["segments"]),
                     wheel["center"][1] + wheel["radius"] * math.sin(i*2*math.pi/wheel["segments"]),
                     wheel["center"][2]) for i in range(wheel["segments"])]
    quote = lambda value: '"' + value + '"'
    lines = ['#usda 1.0', '(', '    defaultPrim = "Cabin"', '    metersPerUnit = 1', '    upAxis = "Y"', ')',
             'def Xform "Cabin" {']
    lines += cube("FootwellFloor", spec["floor"], (.22, .23, .24))
    lines += cube("SeatPan", spec["seatPan"], (.22, .17, .14))
    lines += cube("SeatBack", spec["seatBack"], (.22, .17, .14))
    # Wireframes give spatial context; the live game still renders closed, opaque boxes.
    lines += outline("BodyEnvelope", spec["exteriorBody"], (.20, .44, .55))
    lines += outline("CabinEnvelope", spec["exteriorCabin"], (.20, .44, .55))
    lines += outline("RoofEnvelope", spec["exteriorRoof"], (.20, .44, .55))
    lines += ['    def BasisCurves "SteeringWheel" {', '        uniform token type = "linear"',
              '        uniform token wrap = "periodic"', f'        int[] curveVertexCounts = [{wheel["segments"]}]',
              '        point3f[] points = [' + ", ".join(vec(p) for p in wheel_points) + ']',
              f'        float[] widths = [{number(wheel["diameter"])}] ( interpolation = "constant" )',
              '        color3f[] primvars:displayColor = [(0.09, 0.09, 0.09)] ( interpolation = "constant" )', '    }',
              '    def Xform "DriverAnchor" {',
              f'        double3 xformOp:translate = {vec([spec["driverOrigin"][i] + spec["driverPelvisLocal"][i] for i in range(3)])}',
              '        uniform token[] xformOpOrder = ["xformOp:translate"]', '    }',
              '    def Xform "SteeringPosition" {', f'        double3 xformOp:translate = {vec(wheel["center"])}',
              '        uniform token[] xformOpOrder = ["xformOp:translate"]', '    }',
              '    def SkelRoot "Driver" (',
              '        prepend references = @../../Characters/neutral-rig-study/neutral-rig-study.usda@',
              '    ) {', f'        double3 xformOp:translate = {vec(spec["driverOrigin"])}',
              '        uniform token[] xformOpOrder = ["xformOp:translate"]',
              '        over "Skeleton" {', '            rel skel:animationSource = </Cabin/DriverPose>', '        }', '    }',
              '    def SkelAnimation "DriverPose" {',
              '        uniform token[] joints = [' + ", ".join(quote(name) for name in joints) + ']',
              '        float3[] translations = [' + ", ".join(vec(value) for value in translations) + ']',
              '        quatf[] rotations = [' + ", ".join(vec(value) for value in rotations) + ']',
              '        half3[] scales = [' + ", ".join(["(1, 1, 1)"] * len(joints)) + ']', '    }',
              '    def Camera "Side" {', '        float focalLength = 28',
              '        double3 xformOp:translate = (5.8, 0.8, 0.15)', '        float xformOp:rotateY = 90',
              '        uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateY"]', '    }',
              '    def Camera "Front" {', '        float focalLength = 28',
              '        double3 xformOp:translate = (-0.38, 0.8, -4.8)', '        float xformOp:rotateY = 180',
              '        uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateY"]', '    }',
              '    def DistantLight "Key" {', '        float inputs:intensity = 2000',
              '        color3f inputs:color = (1, 1, 1)', '    }', '}']
    return ("\n".join(lines) + "\n").encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the generated calibration scene")
    args = parser.parse_args()
    output = build()
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != output:
            parser.exit(1, "Cabin scene does not match its source.\n")
        print("Cabin calibration scene matches its source.")
    else:
        OUTPUT.write_bytes(output)
        print(f"Wrote {OUTPUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
