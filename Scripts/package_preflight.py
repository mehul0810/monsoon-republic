"""Build and check a standard local package. Run from a trusted checkout."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ENGINE = "https://github.com/mehul0810/aegis-engine.git"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def locked_revision(root):
    pins = json.loads((root / "Package.resolved").read_bytes())["pins"]
    engine, = [p for p in pins if p["identity"] == "aegis-engine"]
    revision = engine["state"]["revision"]
    require(engine["location"] == ENGINE and re.fullmatch("[0-9a-f]{40}", revision),
            "Invalid AEGIS dependency")
    return revision


def run(*args, timeout=30, output=False, env=None):
    result = subprocess.run(args, cwd=ROOT, check=True, timeout=timeout, env=env,
                            text=True, stdout=subprocess.PIPE if output else sys.stderr)
    return result.stdout.strip() if output else None


def package_digest(app):
    require(app.is_dir() and not app.is_symlink(), "Invalid package directory")
    files = {}
    remaining = 2 * 1024**3
    for count, path in enumerate(app.rglob("*"), 1):
        require(count <= 8192 and not path.is_symlink(), "Unexpected entry count or link")
        if path.is_dir():
            continue
        require(path.is_file(), "Unexpected package entry")
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                remaining -= len(block)
                require(remaining >= 0, "Package exceeds 2 GiB")
                digest.update(block)
        files[path.relative_to(app).as_posix()] = digest.hexdigest()
    require(files, "Empty package directory")
    return hashlib.sha256(json.dumps(files, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def check_pins(expected, checkout, runtime, metadata):
    require(expected == checkout == runtime == metadata, "AEGIS revision mismatch")


def preflight(destination):
    require(not destination.exists() and not destination.is_symlink(), "Use a new directory")
    revision = locked_revision(ROOT)
    base = run("git", "rev-parse", "HEAD", output=True)
    status = run("git", "status", "--porcelain", output=True)
    # Xcode can remount the Metal compiler at a new path after restart.
    # Re-plan the package build without deleting compiled products or dependencies.
    build = ["swift", "build", "-c", "release", "--force-resolved-versions",
             "--disable-build-manifest-caching", "-j", "2"]
    run(*build, timeout=1200)
    products = Path(run(*build, "--show-bin-path", output=True))
    dependency = ROOT / ".build/checkouts/aegis-engine"
    checkout = run("git", "-C", dependency, "rev-parse", "HEAD", output=True)
    require(not run("git", "-C", dependency, "status", "--porcelain", output=True),
            "Modified engine checkout")
    clean = {"PATH": os.defpath}
    runtime = run(products / "monsoon-republic", "--engine-revision", output=True, env=clean)
    check_pins(revision, checkout, runtime, locked_revision(ROOT))
    product_hash = run("/usr/bin/shasum", "-a", "256", products / "monsoon-republic", output=True).split()[0]
    run("/bin/bash", ROOT / "Scripts/package-macos.sh", products, destination,
        timeout=180, env=dict(clean, MONSOON_CHECKED_PRODUCT=revision + ":" + product_hash))
    app = destination / "Monsoon Republic.app"
    contents = app / "Contents"
    executable = contents / "MacOS/monsoon-republic"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    check_pins(revision, checkout, run(executable, "--engine-revision", output=True, env=clean),
               info["AEGISEngineRevision"])
    launcher = contents / "MacOS/MonsoonRepublicLauncher"
    require(info["CFBundleExecutable"] == launcher.name and launcher.is_file(),
            "Standard package must launch the regional world")
    require(run(launcher, "--engine-revision", output=True, env=clean) == runtime,
            "Launcher must forward explicit arguments")
    require(info["CFBundleIdentifier"] == "com.monsoonrepublic.varsha.arrival"
            and not info["MonsoonPhotoCast"] and not info["MonsoonExperimentalPhysics"],
            "Expected standard package")
    architectures = run("/usr/bin/lipo", "-archs", executable, output=True).split()
    macho = run("/usr/bin/xcrun", "vtool", "-show-build", executable, output=True)
    require(architectures == ["arm64"] and info["LSMinimumSystemVersion"] == "14.0"
            and re.findall(r"^\s*minos\s+(\S+)", macho, re.M) == ["14.0"],
            "Unexpected architecture or deployment target")
    resources = contents / "Resources"
    bundles = {"MonsoonRepublic_MonsoonAssets.bundle", "MonsoonRepublic_MonsoonWorld.bundle",
               "AegisEngine_AegisAssets.bundle", "AegisEngine_AegisMetal.bundle"}
    require({p.name for p in resources.iterdir()} == bundles | {"MonsoonRepublic.icns"},
            "Unexpected standard resources")
    for name in bundles:
        require(package_digest(products / name) == package_digest(resources / name),
                "Packaged resources differ from build")
    run(launcher, "--smoke", env=clean, timeout=120)
    require(base == run("git", "rev-parse", "HEAD", output=True) and
            status == run("git", "status", "--porcelain", output=True) and
            revision == locked_revision(ROOT), "Checkout changed during preflight")
    return dict(schemaVersion=1, gameBaseRevision=base, modifiedCheckout=bool(status),
                engineRevision=revision, version=info["CFBundleShortVersionString"],
                build=info["CFBundleVersion"], variant="standard", architectures=architectures,
                minimumOS=info["LSMinimumSystemVersion"], headlessSmoke=True,
                packageManifestSHA256=package_digest(app))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--pin", action="store_true")
    mode.add_argument("--standard", type=Path)
    args = parser.parse_args()
    if args.pin:
        print(locked_revision(ROOT))
    else:
        print(json.dumps(preflight(args.standard.absolute()), sort_keys=True))
