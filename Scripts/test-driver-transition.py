#!/usr/bin/env python3
"""Regression tests for the offline proxy study, not an interactive car test."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("driver_transition", ROOT / "Scripts/build-driver-transition.py")
study = importlib.util.module_from_spec(spec)
spec.loader.exec_module(study)


class DriverTransitionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base = study.build_profile()
        cls.cabin = json.loads(study.CABIN.read_text())

    def setUp(self):
        self.profile = copy.deepcopy(self.base)

    def has_error(self, prefix):
        errors = study.validate(self.profile, self.cabin)
        self.assertTrue(any(e.startswith(prefix) for e in errors), (prefix, errors[:10]))

    def test_reversible_supported_path_and_derived_opening(self):
        p, c = self.profile, self.cabin
        self.assertEqual(study.validate(p, c), [])
        self.assertEqual(len(list(study.sampled(p["keyframes"]))), 161)
        self.assertEqual(p["opening"]["planeX"], c["exteriorBody"]["center"][0] - c["exteriorBody"]["size"][0]/2)
        self.assertEqual(p["opening"]["top"], c["exteriorRoof"]["center"][1] - c["exteriorRoof"]["size"][1]/2)
        self.assertEqual(p["landmarks"]["seated"], study.add(c["driverOrigin"], c["driverPelvisLocal"]))
        self.assertEqual(p["keyframes"][0]["pelvis"], p["keyframes"][-1]["pelvis"])

    @unittest.skipUnless(os.environ.get("MONSOON_AEGIS_CHECKOUT"), "no pinned engine checkout supplied")
    def test_road_height_matches_pinned_renderer(self):
        source = Path(os.environ["MONSOON_AEGIS_CHECKOUT"]) / "Sources/Render/StreetRenderer.swift"
        self.assertIn("Instance([0,0,center.y],[15.8,0.07,extent.y]", source.read_text())
        self.assertEqual(self.profile["approachGroundTop"], .035)

    def test_low_or_narrow_opening_is_rejected(self):
        self.profile["opening"]["top"] = 1.0
        self.has_error("opening:head:")
        self.profile = copy.deepcopy(self.base)
        self.profile["opening"]["front"] = -.4
        self.has_error("opening:rightFoot:")

    def test_floor_roof_and_support_failures_are_detected(self):
        self.profile["keyframes"][4]["rightFoot"][1] = 0
        self.has_error("floor:rightFoot:")
        self.profile = copy.deepcopy(self.base)
        self.profile["keyframes"][4]["head"] = [-.6, 1.34, .15]
        self.has_error("roof:head:")
        self.profile = copy.deepcopy(self.base)
        for foot in ("leftFoot", "rightFoot"):
            self.profile["keyframes"][2][foot][1] = .15
        self.has_error("unsupported:20")

    def test_invalid_start_seat_and_return_are_detected(self):
        self.profile["keyframes"][0]["pelvis"][0] = -.8
        self.has_error("approach_inside_footprint")
        self.profile = copy.deepcopy(self.base)
        self.profile["keyframes"][8]["pelvis"][0] += .1
        self.has_error("seat_anchor_mismatch")
        self.profile = copy.deepcopy(self.base)
        self.profile["keyframes"][-1]["leftFoot"][0] -= .1
        self.has_error("not_reversible")

    def test_malformed_opening_and_nonfinite_anchor_are_rejected(self):
        self.profile["opening"]["planeX"] += .1
        self.has_error("invalid_opening")
        self.profile = copy.deepcopy(self.base)
        self.profile["keyframes"][3]["head"][0] = float("nan")
        self.has_error("nonfinite_anchor")


if __name__ == "__main__":
    unittest.main()
