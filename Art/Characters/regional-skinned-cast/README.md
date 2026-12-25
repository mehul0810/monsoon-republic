# Regional fitted skeletal cast

The regional gameplay cast is built from the twelve original fitted body rigs
in the owner's private Blender archive. The editable source, images, BVH
captures and temporary export files remain outside Git. Only the owner-approved
compiled game-ready mesh packs, motion library and wardrobe material maps are bundled. The bounded runtime
chunks preserve distinct bodies, scalp and eyes and use a common semantic
22-joint skeleton, skinning weights, and separate fitted garments and shoes.
The outfit builder creates independent outer cloth shells, protected seams, cuffs,
waist details and footwear rather than assigning clothing color to naked
body polygons. Build 86 closes the garment return surfaces against the actual
skin mask, protects the exposed boundary, regularizes the fitted collar, and
removes coplanar trim and the uncalibrated projected apron. Kavya has a
contrasting teal shirt. The scalp and groom tessellation is repaired and
simplified; cloth and leather use distinct material shading. Ordinary
locomotion uses the engine's two-bone wrist clearance fitting where captured
retarget poses enter the torso envelope. Neutral shared fabric and sole PBR maps tile in the game
shader. Clothing deformation uses the same skeletal palette as the body.

## Motion provenance

The data used in this project was obtained from mocap.cs.cmu.edu. The
database was created with funding from NSF EIA-0196217.

The [CMU Graphics Lab collection](https://mocap.cs.cmu.edu/) permits inclusion
in games; see the [CMU FAQ](https://mocap.cs.cmu.edu/faqs.php). The exact
[subject 35 catalogue](https://mocap.cs.cmu.edu/search.php?subjectnumber=35)
contains the walk (35_02) and run/jog trials (35_17 and 35_19). We used the
[converted BVH mirror pinned at 09a07f54](https://github.com/una-dinosauria/cmu-mocap/tree/09a07f54f3bbb58797325f009282d0b2048a2871).
The generated RegionalMotion.json records exact trial identifiers, file
hashes, sample ranges and per-clip provenance. The faster run is used as the
gameplay sprint, not represented as a separate captured sprint. Crouch,
jump, pivot, idle, seated and gesture clips are original supplemental or
captured-walk-derived, not directly recorded motions.

## Reproduce the bounded runtime assets

Using the authorized original Blender source in a fresh private staging
directory, with auto-execution disabled:

```sh
blender --background --factory-startup --disable-autoexec "$SOURCE_BLEND" \
  --python-exit-code 1 --python Scripts/export-regional-skinned-cast.py -- "$STAGE/RegionalCast"
blender --background --factory-startup --disable-autoexec "$SOURCE_BLEND" \
  --python-exit-code 1 --python Scripts/cook-regional-motion.py -- "$BVH_DIRECTORY" "$STAGE/RegionalMotion.json"
```

The exporter verifies the exact original source digest before reading geometry.
Review the complete manifest and PBR maps, then copy only its verified
runtime packs, maps and compiled motion library into Assets/District. Keep
source files and private reference media out of the repository. Map keys are
the existing game character identities; the source fitting donor is documented
in the exporter.

AEGIS SkeletalClip.retargeted retargeting is applied once to each fitted rig;
joint-local blending and Skeleton.fitting drive runtime palettes. Each actor's
palette is evaluated once per rendered frame and shared by color/depth/
reflection passes. The game simulation retains authority over collision and
root movement; distance drives the calibrated clip phase. Terrain ankle
targets are fitted with AEGIS two-bone IK. The renderer preserves the previously
calibrated special-action topology while vehicle, tea-grip and phone socket
retargeting remains to be independently qualified. Legacy photo and per-action
reference paths are deliberately selectable; bungalow-specific content is
unchanged. A rigid body with a believable captured stride is not a claim of
photorealistic animation or full-body motion capture for every action.

Run `swift test -c release --filter RegionalSkeletalCastTests` on Apple Silicon
for the actual twelve asset admissions, active joint palettes, bone-length
checks and renderer use. Use `MR_REGIONAL_SKELETAL=0` for matched legacy
comparisons; the ordinary full-world route uses the fitted skeletal cast using the complete
bundled runtime pack. A source-only checkout without a manifest
uses the existing shipped cast; a present but invalid manifest is rejected.
