import json
from pathlib import Path
import tempfile
import subprocess
import sys
import unittest

from package_preflight import ENGINE, check_pins, locked_revision, package_digest


class PackageChecks(unittest.TestCase):
    def test_pin_disagreement_and_recovery(self):
        good = ["a" * 40] * 4
        for i in range(4):
            bad = good.copy()
            bad[i] = "b" * 40
            with self.assertRaisesRegex(ValueError, "revision mismatch"):
                check_pins(*bad)
        check_pins(*good)

    @unittest.skipUnless(sys.platform == "darwin", "Native macOS launcher")
    def test_standard_launcher_defaults_to_region_and_preserves_explicit_arguments(self):
        source = Path(__file__).resolve().with_name("macos-regional-launcher.c")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            launcher = root / "MonsoonRepublicLauncher"
            subprocess.run(["/usr/bin/xcrun", "clang", "-std=c11", "-D_DARWIN_C_SOURCE",
                            "-Wall", "-Wextra", "-Werror", "-O2", str(source),
                            "-o", str(launcher)], check=True)
            game = root / "monsoon-republic"
            game.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\n")
            game.chmod(0o755)
            cases = [
                ([], ["--full-world"]),
                (["-psn_0_123"], ["--full-world"]),
                (["--engine-revision"], ["--engine-revision"]),
                (["--benchmark-offscreen", "1920", "1080"], ["--benchmark-offscreen", "1920", "1080"]),
                (["--record-presentation", "file with spaces"], ["--record-presentation", "file with spaces"]),
            ]
            for passed, expected in cases:
                with self.subTest(passed=passed):
                    result = subprocess.run([str(launcher), *passed], cwd="/tmp",
                                            check=True, capture_output=True, text=True)
                    self.assertEqual(result.stdout.splitlines(), expected)

    def test_lock_and_resource_change(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            lock = root / "Package.resolved"
            pin = dict(identity="aegis-engine", location=ENGINE, state=dict(revision="a"*40))
            lock.write_text(json.dumps(dict(pins=[pin])))
            self.assertEqual(locked_revision(root), "a"*40)
            before = package_digest(root)
            lock.write_text(json.dumps(dict(pins=[pin, pin])))
            self.assertNotEqual(package_digest(root), before)
            with self.assertRaises(ValueError):
                locked_revision(root)
            (root / "link").symlink_to(lock)
            with self.assertRaises(ValueError):
                package_digest(root)


if __name__ == "__main__":
    unittest.main()
