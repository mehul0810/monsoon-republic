# Offline driver anchor study

This is a **proxy study**, not a game animation, a doorway in the current car, or a
clearance guarantee for a human. It preserves the current car and controls. The current
vehicle exterior is closed and opaque; the orange rectangle is a *proposed* opening
through it, derived from the recorded exterior box edges. Its plane is x = -0.905 m,
y = 0.29–1.30 m and z = -0.80–1.16 m in vehicle-local coordinates. The proposed
opening has no door swing or surrounding structural details.

The red pelvis, yellow head, green left foot and blue right foot markers follow an
artist-chosen reversible path at 60 samples per second. The pelvis landmarks are:

| Stage | Vehicle-local metres (x, y, z) |
| --- | --- |
| Approach | (-1.550, 0.965, 0.150) |
| Doorway | (-0.845, 0.544, 0.150) |
| Seated | (-0.380, 0.544, 0.150) |

The seated anchors and rigid proxy bounds come from the existing posed calibration
rig, including triangles incident to each selected joint group. The 161 samples cover
entry and its time-reversed exit over 2.667 seconds. The parked-on-road assumption
uses the pinned renderer's 0.035 m road top; the authored footwell top is 0.31 m.
The checker tests those proxies against the proposed opening, roof and floor, the
starting side of the body footprint, the seat anchor, and at least one supported foot
at each sample. Negative tests exercise violations. The checks apply only at 60 Hz.

The markers move independently: they are not an articulated body, the feet slide,
and seated-pose bounds are translated without changing orientation. The study does
not prove joint reach, a planted gait, full-body collision or clearance of the seat,
steering wheel and other cabin parts during movement. It also cannot cross the live
car's opaque sides. A real door/interior, rigged transition with collision and
interpolation checks, and native interactive playtesting are still required.

Rebuild and validate with the tools already used by the cabin study:

```sh
python3 Scripts/build-driver-transition.py
python3 Scripts/build-driver-transition.py --check
python3 Scripts/test-driver-transition.py
usdchecker --strict Art/Vehicles/transition-calibration/anchor-path.usda
```

Set `MONSOON_AEGIS_CHECKOUT` to the already-resolved pinned engine checkout when
running the tests to also check the road-height assumption against its renderer.

To inspect all samples on a Mac with Apple's USD tools, create a fresh private
output directory and run from the repository root:

```sh
usdrecord --camera /Study/Side --imageWidth 512 --frames 0:160x1 \
  Art/Vehicles/transition-calibration/anchor-path.usda \
  '/private/new-directory/frame-###.###.png'
```

`/Study/Front` offers another view. Keep generated images outside the repository.
The pinned native engine switches immediately between walking and driving and does
not expose a driver-transition pose or presentation hook. A future integration
needs an engine-supported game-supplied rig/animation pose and transition handoff
that can coordinate input and the existing driving state; the car's actual opening,
interior and animation remain game-owned. This study adds no engine implementation.
