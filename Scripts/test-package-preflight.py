import json
from pathlib import Path
import tempfile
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
