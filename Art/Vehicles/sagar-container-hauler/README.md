# Sagar container semi

An original parked cab-over tractor with a skeletal trailer and a 6.058 m corrugated dry container, inspired by the approved Monsoon heavy-vehicle lineup. Tractor and trailer are coupled and stationary. The game has one driveable hatchback and no articulated-trailer handling.

The rig spans 10.996 m nose to tail, 2.946 m across the mirrors, and 3.913 m from pavement to container roof. The chassis contact box is 2.438 m wide. The two tractor axles and two trailer axles share a wheel mesh with a 0.513 m rolling radius. The closed cab glass, inactive lamps and steel fittings have separate material parameters. Corrugations, container door locking bars, landing legs and the rear underrun bar are geometry.

From the repository root, reproduce the shipped resource packs with:

```sh
output=$(mktemp -d)
python3 -B Art/Vehicles/sagar-container-hauler/author.py "$output"
diff -rq "$output" World/Districts/SagarContainerHauler
swift test --force-resolved-versions --filter SagarFreightTests
```

The `--regional-survey --output-dir NEW_DIRECTORY` release command covers the actual parked rig on foot and in the hatchback. Look at the default chase arrival and the paired `freight-*` views for the cab and container silhouette, tyre contact, lane visibility, and daylight versus wet-dusk response.
