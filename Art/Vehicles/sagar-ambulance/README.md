# Sagar Harbour ambulance

An original parked service vehicle based on the top-left high-roof ambulance in the approved Monsoon service and heavy-vehicle concept sheet. The Sagar Medical wordmark and service livery are fictional. The generator authors the body, roof fittings, glazing, light assemblies, wheel openings and utility wheels without external assets or packages.

The catalog uses metres, +Y up and −Z forward. It supplies one body, one wheel and four wheel centres. Rotate the two left wheels 180° around Y. Wheelbase is 3.25 m, track is 1.80 m, and tyre radius is 0.375 m. The chassis contact box spans 2.066 m across. Reserve 2.440 m across the mirrors, 5.566 m nose to rear step, and 2.660 m from ground to roof lights. The stationary position is (2165, 416) in regional X/Z on the Sagar loading apron, facing −Z.

The playable harbour draws the body and four wheels while the bay’s sector is active. The chassis contact box stops walkers and cars. The mirror envelope reserves space beside the loading lane. Glass and lamps are opaque material surfaces. The cabin, patient compartment, opening doors, emergency lighting and driving behaviour are outside this study.

## Reproduce the review

From the repository root on a Mac with Metal and the pinned Swift package available, run:

```sh
review=$(mktemp -d)
python3 Art/Vehicles/sagar-ambulance/author.py "$review/Model"
diff -rq World/Districts/SagarAmbulance "$review/Model"
MR_AMBULANCE_REVIEW="$review/scale" swift test --force-resolved-versions --filter SagarAmbulanceTests
```

The CPU checks decode the exported AEGIS packs, measure tyre contact and arch clearance, and sample the parking envelope against the existing harbour deck. The opt-in test writes four 1280 × 720 PNGs to a fresh directory. Both vehicles use unit scale and the same ground, perspective and light. Use `front-scale.png` for width and roof height beside the production hatchback, `arrival.png` for the bonnet and front wheel openings, `patient-side.png` for livery and axle spacing, and `rear-step.png` for access height and door seams.
