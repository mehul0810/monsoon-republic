# West Station city bus

An original two-axle, low-entry single-decker for West Bus Station in Mill Exchange. Its jade lower panels, cream roof, two left-side glazed double doors, sliding transoms and amber “07 WEST STN” destination blind draw on the approved service lineup. The glass is opaque tinted material. Doors stay closed and the bus has no passenger or driving logic.

The local mesh points toward −Z. The parked catalog faces it east on the station forecourt at X/Z (−150, −20), with both doors facing the station. Overall dimensions are 10.648 m long, 2.966 m across the mirrors, and 3.271 m high. Wheelbase is 5.51 m. The path planner, walker, camera and hatchback use the rotated chassis footprint.

To regenerate the shipped packs and run the fit and collision checks from the repository root:

```sh
output=$(mktemp -d)
python3 -B Art/Vehicles/west-station-bus/author.py "$output"
diff -rq "$output" World/Districts/WestStationBus
swift test --force-resolved-versions --filter WestStationBusTests
```

The regional survey writes `west-bus-front-*`, `west-bus-doors-*` and `west-bus-drive-*` at the actual station. The day and wet-dusk pairs use matching poses. The door-side walker and the hatchback each advance to the bus and retreat through the play input mapper.
