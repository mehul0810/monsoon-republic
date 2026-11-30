# Driver cabin calibration study

This original, game-owned **offline source study** lays out one driver seat, a footwell floor, a steering
reference and a posed version of the existing neutral rig. It is not a game-ready vehicle or a playable
interior. It adds no gameplay assets, engine changes or dependencies; the current car remains unchanged.

`cabin.json` is the source of the calibration. `cabin-calibration.usda` is generated from it and
references `../../Characters/neutral-rig-study/neutral-rig-study.usda` for the private character.
Coordinates are car-local metres, +Y up, −Z forward and −X left. The driver anchor is at
`(-0.38, 0.544, 0.15)`; the authored floor top is at Y=0.31 m, the seat-pan top at Y=0.425 m, and
the steering reference is centred at `(-0.38, 0.91, -0.28)`. The drawn cyan box outlines are guides
to the current exterior body, cabin box and roof bounds; they are not the actual exterior rendering.

The reference dimensions were taken from the car at AEGIS pin
`6e96a1b1a6e224283094fe14ccb9e518cd60a4eb` and revalidated unchanged at
`8d216048853ccdd297a8070e0a325c8c10375a82`, then rechecked at
`84b63a63d98665c72b82a415a666f6e8148b9549` and
`a9dc82802b89e5e7755787c25b64666c18fe1132`. Its car has closed opaque body/cabin boxes, **no hollow
interior or seat**, and the player is hidden while driving. This study replaces those volumes with a
proposed calibration interior inside their overall footprint for measurement. It does not fit into, or
change, the live opaque boxes. There are no authored pedals, doors, glass, collision shapes or transition
animations. The rig is a coarse mannequin with visibly separated shells; its reclined pose and hands near
the wheel are a spatial test, not an ergonomic or realistic driving claim.

The source uses the neutral rig's fixed named joints. The generated static USD pose lowers the pelvis,
reclines the spine, restores the head toward upright, bends both legs, levels the feet and brings the
hands near the steering reference. `DriverAnchor` marks the resulting pelvis and `SteeringPosition`
marks the wheel centre. Neither marker exists in the current playable car.

From the repository root, reproduce the CPU and schema checks:

```sh
python3 Scripts/build-cabin-calibration.py --check
MONSOON_AEGIS_CHECKOUT=/absolute/path/to/already-resolved/aegis-engine \
  python3 Scripts/test-cabin-calibration.py
usdchecker --strict Art/Vehicles/cabin-calibration/cabin-calibration.usda
```

The optional environment variable makes the test verify that the three reference box dimensions are
read from the exact clean pinned engine checkout; without it that one test is skipped. The other tests
check the exported USD geometry and pose against the JSON source, recompute the rig's skin deformation,
and use conservative bounds for pelvis, head and both foot groups, including every triangle touching
those groups, against the floor, seat pan, steering envelope and roof. A triangle-versus-box test checks
the entire static mesh against the floor, pan and rotated seat back. They also check the soles over the
footwell and the pelvis above the pan. On the authored static pose the measured gaps are about 119 mm
from pelvis joint to pan, 69 mm from pelvis-influenced skin bounds to pan, 27.9 mm from head bounds to
the roof underside, and 0.7 mm
from each sole bound to the floor. These are small calibration clearances, not motion tolerances.

Additional whole-mesh **vertex samples** check the floor, pan, back and steering rim; the rim is not
covered by the triangle-versus-box test. These checks do not prove that the moving body avoids objects.
The wheel test checks sampled hand proximity rather than a grip. This is one static body and pose; head motion, hair, different body sizes, seat adjustment, pedals,
steering, doors, entry/exit and real-time performance remain unverified.

On a Mac with Apple USD tools, make a new private directory and inspect both views without a desktop window:

```sh
usdrecord --camera /Cabin/Side --imageWidth 1024 \
  Art/Vehicles/cabin-calibration/cabin-calibration.usda /private/new-directory/side.png
usdrecord --camera /Cabin/Front --imageWidth 1024 \
  Art/Vehicles/cabin-calibration/cabin-calibration.usda /private/new-directory/front.png
```

Keep captures private and outside the repository. A future real car needs authored, visible interior
geometry and a driver interface, then vehicle-specific seat/footwell and animation checks and an
interactive native playtest before this can inform gameplay.

The separate [driver anchor study](../transition-calibration/README.md) explores a
proposed opening and reversible proxy path; it does not change this static pose or
prove a usable entry animation.
