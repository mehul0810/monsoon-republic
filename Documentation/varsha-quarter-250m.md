# Varsha Quarter 250 m world setup

The game has an opt-in play entry for the existing 250 m by 250 m Varsha Quarter layout:

    swift run -- --varsha-quarter-250m

It loads World/Districts/varsha-quarter.json with world coordinates in metres. Its
footprint is exactly 250 m east to west and 250 m north to south, from (-125, -125)
to (125, 125). The layout contains 43 building footprints, three enterable interiors,
a player start, a parked vehicle start, and a goal marker.

The entry uses the existing Monsoon movement, collision, camera, vehicle, lighting,
and renderer paths. It is a separate preview entry; the regular no-argument game
continues to start at Kavya's bungalow, and the full-world entry remains available
with --full-world.

This is a playable setup built on the repository's small StreetPack fixture. Its
footprints define a bounded blockout rather than production architecture, landscape,
or authored 250 m map art. Treat it as a correctly sized first world slice and map
foundation, not as evidence that the art or whole-world content is complete.
