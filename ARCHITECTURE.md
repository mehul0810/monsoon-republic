# Architecture

`MonsoonApplication` in Game/Application selects the route, owns the play window,
game state and renderer, and uses AEGIS for simulation, physics, platform and
Metal primitives. The default route starts at the bungalow. The regional route
uses `--full-world`. The headless `--smoke` route uses the bootstrap district.

`MonsoonWorld` provides district loading, layouts and regional geometry.
`MonsoonAssets` loads game decoration and packaged resources.
`MonsoonMissions` supplies objective logic. The executable owns player saves.
The social save tests inject temporary storage and check preview isolation.

The [standard package check](README.md) reads the revision used by regional
graphics through `--engine-revision` before scene or save initialization.
Its package digest is SHA-256 of a compact, sorted JSON object mapping relative
file paths to SHA-256 hex digests. It excludes permissions and timestamps.
The check permits up to 8,192 entries and 2 GiB per tree. Window presentation,
optional playtest packs and installation require separate verification.
