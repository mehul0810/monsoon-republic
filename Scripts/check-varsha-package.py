"""Run a trusted standard package through the offscreen Varsha route and restart controls."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys

sys.dont_write_bytecode = True
from package_preflight import package_digest, preflight, require, run

VIEWS = ("shop-oblique", "threshold", "pour", "chai-ready", "seated", "drive", "exit", "restart")


def images(folder, names):
    require({p.stem for p in folder.glob("*.png")} == set(names), "Unexpected capture set")
    result = {}
    for name in names:
        path = folder / (name + ".png")
        require(not path.is_symlink() and path.is_file() and path.stat().st_size <= 8 << 20,
                "Invalid capture file")
        data = path.read_bytes()
        require(data[:24] == bytes.fromhex("89504e470d0a1a0a0000000d494844520000040000000240"),
                "Expected 1024 by 576 PNG")
        result[name] = hashlib.sha256(data).hexdigest()
    return result


def capture(executable, folder, source=None):
    mode = ["--save-replay"] if source is None else ["--resume-replay", source]
    output = run(executable, "--varsha-quarter-250m", "--output-dir", folder, *mode,
                 env={"PATH": os.defpath}, timeout=120, output=True)
    operation = "saved" if source is None else "resumed"
    return re.findall(rf"^{operation} (chai-ready|exit) ([0-9]+) ([0-9]+) ([23])$", output, re.M)


def verify_route(app, folder):
    executable = app / "Contents/MacOS/monsoon-republic"
    folder.mkdir(mode=0o700)
    original = folder / "original"
    states = capture(executable, original)
    require([(s[0], s[3]) for s in states] == [("chai-ready", "2"), ("exit", "3")],
            "Expected both objective bookmarks")
    reference = images(original, VIEWS)
    require(len(set(reference.values())) == len(VIEWS), "Duplicated viewpoint")
    repeat = folder / "repeat"
    require(capture(executable, repeat) == states and images(repeat, VIEWS) == reference,
            "Repeated state or image mismatch")

    # The second generation occupies slot zero. Damage only a private copy.
    damaged = folder / "damaged"
    damaged.mkdir(mode=0o700)
    shutil.copyfile(original / "checkpoint-1", damaged / "checkpoint-1")
    (damaged / "checkpoint-0").write_bytes(b"truncated")
    for label, source, index in (("fallback", damaged, 0), ("resume", original, 1)):
        target = folder / label
        require(capture(executable, target, source) == [states[index]], "Wrong restored state")
        suffix = VIEWS[VIEWS.index(states[index][0]):]
        require(images(target, suffix) == {name: reference[name] for name in suffix},
                "Restored images differ")
    return dict(workload="varsha-250m-v1", outputMode="offscreen", width=1024, height=576,
                pngSHA256=reference, exactRepeat=True, resumed="exit", fallback="chai-ready",
                physicalPresentation="unverified", performance="unverified")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    destination = parser.parse_args().destination.absolute()
    receipt = preflight(destination)
    require(not receipt["modifiedCheckout"], "Use a clean checkout and an external destination")
    app = destination / "Monsoon Republic.app"
    receipt["route"] = verify_route(app, destination / "route")
    require(package_digest(app) == receipt["packageManifestSHA256"], "Package changed")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
