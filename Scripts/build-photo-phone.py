#!/usr/bin/env python3
"""Pack the verified Kavya idle arm weights and joint positions for phone use.

The idle joints are source-rig joints transformed by the idle sample-zero
palette from bake-kavya-motion.py. Input paths are an export staging directory
containing kavya-photo-bind.json, kavya-photo.mesh.json and kavya-photo.poses.
"""
import hashlib
import json
import math
import struct
import sys
from pathlib import Path

BINDING = "783736e085b15c88d8bf913bb9d273f5eaec1da9e32cc9467fbd9c6b5acfd4fe"
POSES = "fade94b9f9a6135d07c1446a1531711d23567c9ab265c7094f3fdbda18af9c9e"
# Output of the exact original rig's idle palette, in game local coordinates.
IDLE_JOINTS = (
    (-0.15935999155044556, 1.314143180847168, 0.006463043857365847),
    (-0.2263898104429245, 1.0815942287445068, -0.0023781107738614082),
    (-0.26734769344329834, 0.9122368097305298, 0.06309451162815094),
)


def build(source, output):
    binding_bytes = (source / "kavya-photo-bind.json").read_bytes()
    mesh = (source / "kavya-photo.mesh.json").read_bytes()
    poses = (source / "kavya-photo.poses").read_bytes()
    if hashlib.sha256(binding_bytes).hexdigest() != BINDING:
        raise ValueError("Unexpected original skin binding")
    if hashlib.sha256(poses).hexdigest() != POSES:
        raise ValueError("Unexpected idle pose bank")
    binding = json.loads(binding_bytes)
    if binding.get("actor") != "Kavya" or binding.get("meshSHA256") != hashlib.sha256(mesh).hexdigest():
        raise ValueError("Mismatched actor mesh and binding")
    vertices = json.loads(mesh)["vertices"]
    weights = binding["vertices"]
    if len(vertices) != len(weights) or not 0 < len(weights) <= 4096:
        raise ValueError("Unexpected vertex count")
    payload = bytearray(struct.pack("<4sI", b"PHN1", len(weights)))
    for joint in IDLE_JOINTS:
        payload += struct.pack("<4f", *joint, 0)
    for row in weights:
        if any(not math.isfinite(weight) or weight < 0 or weight > 1 for _, weight in row):
            raise ValueError("Invalid weights")
        named = dict(row)
        hand = named.get("hand.R", 0.0)
        elbow = min(1.0, hand + named.get("forearm.R", 0.0))
        shoulder = min(1.0, elbow + named.get("upper_arm.R", 0.0))
        payload += bytes(round(255 * value) for value in (shoulder, elbow, hand))
    output.write_bytes(payload)


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
