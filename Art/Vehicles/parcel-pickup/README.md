# Parcel Exchange utility pickup

An original extended-cab pickup carrying a short, open dropside bed. Teal paint, pressed rims, separate tailgate latches and a ribbed load floor follow the fictional utility category on the approved everyday lineup. The four tyres have a 0.369 m rolling radius and a 3.11 m wheelbase. The finished rig measures 5.357 × 2.217 × 1.955 m including the bumpers and mirrors.

The pickup is a parked vehicle on the existing Parcel Exchange forecourt. The pinned simulation holds one active car pose and speed. The playable hatchback uses a 2.52 m wheelbase, a 4.36 × 1.80 m collision rectangle, and its own driver-side door, hinge, seat and exit poses. A driveable pickup alongside it would need a vehicle selector, independent poses and per-chassis contact and transfer geometry.

Reproduce the bundled mesh and contact tests from the repository root:

```sh
out=$(mktemp -d)
python3 -B Art/Vehicles/parcel-pickup/author.py "$out"
diff -rq "$out" World/Districts/ParcelPickup
swift test --force-resolved-versions --filter ParcelPickupTests
```

The release executable's `--regional-survey --output-dir NEW_DIRECTORY` writes the normal chase approach and walking inspection in daylight and rain. The scripted parking maneuver uses the existing hatchback.
