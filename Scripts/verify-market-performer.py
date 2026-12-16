"""Local two-cook verification through the release game's regional survey."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("scene", type=Path)
parser.add_argument("prefix")
parser.add_argument("output", type=Path)
parser.add_argument("--blender", type=Path, default=Path("/Applications/Blender.app/Contents/MacOS/Blender"))
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
game = root / ".build/release/monsoon-republic"
cook = root / "Scripts/bake-market-performer.py"
out = args.output.resolve()
if out.is_relative_to(root) or not game.is_file() or not args.scene.is_file():
    parser.error("Use a fresh directory outside the checkout, an existing scene and a built release.")
out.mkdir(mode=0o700, exist_ok=False)

def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def run(command, log, env):
    with (out/log).open("xb") as stream:
        subprocess.run(command, env=env, stdout=stream, stderr=subprocess.STDOUT,
                       check=True, timeout=600, cwd=root)

env = {k:v for k,v in os.environ.items() if not k.startswith(("MR_", "MONSOON_"))}
recipe = digest(cook)
source = digest(args.scene)
binary = digest(game)
packs = [out/"candidate.avp", out/"repeat.avp"]
for pack in packs:
    run([args.blender, "--background", "--factory-startup", "--disable-autoexec",
         args.scene.resolve(), "--python-exit-code", "1", "--python", cook, "--", pack, args.prefix],
        pack.stem+".log", env)
candidate = digest(packs[0])
with packs[0].open("rb") as stream:
    if stream.read(4) != b"AVP2":
        raise SystemExit("Expected a layered AVP2 export")
if candidate != digest(packs[1]) or source != digest(args.scene) or recipe != digest(cook):
    raise SystemExit("Nonrepeatable cook or changed input")
env.update(MR_LANDSCAPE="1", MR_REGIONAL_VIEWS="1", MR_MARKET_PERFORMER=str(packs[0]),
           MR_PERFORMER_STUDY="1", MR_TEA_REALISM="1")
run([game, "--regional-survey", "--output-dir", out/"frames"], "survey.log", env)
log = (out/"survey.log").read_text()
detail = digest(out/"frames"/"market-performer-detail.png")
frames = [digest(out/"frames"/f"market-performer-{i}.png") for i in range(3)]
if ("Performer market exit and re-entry passed" not in log or len(set(frames + [detail])) != 4
        or binary != digest(game) or recipe != digest(cook) or source != digest(args.scene)
        or any(digest(pack) != candidate for pack in packs)):
    raise SystemExit("Survey incomplete or executable changed")
receipt = dict(source=source, cook=recipe, game=binary, pack=candidate,
               views=frames, detail=detail)
receipt["blender"] = next(line for line in (out/"candidate.log").read_text().splitlines()
                          if line.startswith("Blender ") and "hash" in line)
with (out/"verified.json").open("x") as file:
    json.dump(receipt,file,indent=2)
print(out/"verified.json")
