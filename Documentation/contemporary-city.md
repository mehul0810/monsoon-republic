# Contemporary city authoring brief

**Playable build.** Varsha Quarter is a 500 × 500 m district in the 6 × 4 km
coastal region. Playable Kavya and eleven other V14 adults appear across the city
and region. For the current native entry point, controls and residents, see the
[game README](../README.md). The sections below preserve the earlier planning brief
and its engine constraints at the time of writing.

## Earlier 500 m study

This is a game-owned authoring brief, not a playable map or a claim of finished art. The target is a
contemporary fictional city covering 500 × 500 metres. Preserve the existing storefront-to-car route as
an early acceptance route while the world and engine support are built in stages.

## Spatial starting point

Use metres in the existing district's X/Z plane, with the provisional site spanning −250…250 on both
axes. The current road runs along X=0, and the existing player, car, doorway and marker retain their
current positions as the first block. Current terrain is flat; terrain, plot boundaries and detailed
street geometry still need to be authored and validated.

A provisional structure for the full area is a mixed-use central corridor, residential and civic blocks
to the west, and shops and workplaces to the east. Leave space for a small public square toward negative
Z and a transit interchange toward positive Z. Work out connected side streets, crossings, plots, service
access and sightlines before committing a street network. These are design directions, not geometry
already present in the game.

The visual target is a lived-in place with consistent real-world scale: plausible ground-floor entrances,
curbs, accessible crossings, varied building ages, weathering, signs and everyday street furniture. Use
original or properly licensed assets with recorded provenance. A material or silhouette must be reviewed
from both the player's eye line and movement along the route; a still image alone is not acceptance.

## Player

The first digital human should be an original contemporary adult with believable body proportions,
clothing and face, and consistent scale with doors and cars. The exact appearance is an art decision,
not something encoded by the current prototype boxes. The first usable version needs an actual rig and
at least idle, walk, reverse, turn, enter-car and exit-car transitions, with camera clearance and collision
matching the moving body. Author or obtain assets with rights suitable for the private game and record
provenance. Do not use a static decorative person as a substitute for a playable character.
The [neutral rig study](../Art/Characters/neutral-rig-study/README.md) is an untextured source
calibration for proportions and poses; it is not the playable human.

## Engine handoff and milestones

The current AEGIS pin rejects a 500 m × 500 m `StreetPack`: a 256 m × 256 m version of the existing
fixture decodes, while the same fixture with 500 m bounds returns `invalidGeometry`. The decoder also
limits a pack to 64 buildings and eight interiors. The renderer currently builds one procedural straight
road, exposes one static decoration mesh and constructs the player from boxes; game code has no public
animated-player replacement interface. Public AEGIS `5c387cd` retains the 256 m street-pack limit and
box-player path. These are integration constraints, not evidence of a 500 m performance limit.

Coordinate reusable engine work around two small proofs:

1. A bounded world representation that can load connected authored streets and sectors across 500 m,
   with collision and camera continuity at sector boundaries. Keep the existing scene and limits working;
   establish memory, loading and culling budgets with representative authored content rather than simply
   raising a number.
2. A game-supplied animated player mesh with a clear transform, rig/animation and material contract,
   preserving the existing simulation, vehicle transitions and camera visibility. Begin with one
   controllable character and test the full walk-to-car route before adding crowds.

Build the world outward from the existing block after those seams exist. Keep generated assets private
until their rights and destination are established. On the M1 Max, retain the 4K/60 FPS goal as a target,
not a measured result: measure actual drawable resolution, presentation intervals, GPU time, memory and
thermal behavior on a repeatable walking and driving route. Verify player-facing changes in the native
window when the owner is ready for an interactive test.
