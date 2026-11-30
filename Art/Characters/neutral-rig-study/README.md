# Neutral rig and proportion study

This is an original, procedurally generated **source study** for the future player, not a finished
digital human or a gameplay asset. It contains no scan, photograph, third-party mesh or likeness.
The untextured form deliberately exposes proportions and joint movement for further authoring. Its
body is made from overlapping component shells: there are visible seams and shoulder gaps in poses,
and no face, fingers, clothing, hair, UVs, material maps or production animation. It must not be
substituted for the player in the game.

`neutral-rig-study.usda` is a self-contained OpenUSD `SkelRoot` with a skinned mesh, 18 named joints,
two influences per vertex, bind/rest transforms and a small calibration animation. Source coordinates
are metres, Y up and −Z forward. The neutral geometry is approximately 1.808 m tall; both soles are
at Y=0. `NeutralAnchors/LeftSole` and `RightSole` mark the neutral foot references, while
`NeutralAnchors/SeatReference` marks the neutral pelvis at Y=0.93 m. These markers are static neutral
references, not animation-driven nodes.

`NeutralAnchors/SeatPlaneTarget` marks a **hypothetical** Y=0.52 m seat plane. The calibration pose at
time code 45 lowers the pelvis to that plane and bends the hips and knees while keeping the sole vertices
at the hypothetical floor. The current car does not provide an authored seat transform: this does not
prove the person fits in it or that entering or exiting works.
The separate [cabin calibration](../../Vehicles/cabin-calibration/README.md) explores an authored
interior within the current exterior envelope; it does not alter the car or this original pose.

The 30 Hz calibration clip has neutral poses at 0, 30 and 60, an arm-raise at 15 and the hypothetical
seated pose at 45. It is for testing deformation and alignment, not a walk, turn or driving animation.
The stable hierarchical joint paths are checked by `Scripts/test-neutral-rig-study.py`; do not change
them without an explicit asset/engine migration. A later artist-authored character can replace the form
and refine skin weights without assuming the eventual engine format or final joint contract.

Rebuild and check from the repository root:

```sh
python3 Scripts/build-neutral-rig-study.py
python3 Scripts/build-neutral-rig-study.py --check
python3 Scripts/test-neutral-rig-study.py
usdchecker --strict Art/Characters/neutral-rig-study/neutral-rig-study.usda
usdchecker --strict Art/Characters/neutral-rig-study/preview.usda
```

The Python tests inspect the exported file: hierarchy and bind/rest agreement, topology and normals,
weight sums and ranges, size and reference anchors, plus CPU-evaluated neutral, raised and seated poses.
They run `usdchecker` when it is available. `preview.usda` supplies an isolated light and front/side cameras;
it references the source and is not part of gameplay. On a Mac with Apple USD tools, create a **new private
directory** and render selected poses without a desktop window, for example:

```sh
usdrecord --camera /Scene/Preview --imageWidth 720 --frames 0,15,30,45,60 \
  Art/Characters/neutral-rig-study/preview.usda /private/new-directory/front-###.png
usdrecord --camera /Scene/Side --imageWidth 720 --frames 0,45 \
  Art/Characters/neutral-rig-study/preview.usda /private/new-directory/side-###.png
```

The current pinned AEGIS renderer has no public skinned-player input and does not load this source. A
real character still needs authored appearance, usable deformation, gameplay clips, vehicle seating,
engine import and a live player/camera review. Keep all previews private and outside the repository.
