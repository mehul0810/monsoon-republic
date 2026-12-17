# Coastal market session

Build the exact locked release product and package it with
`Scripts/package-macos.sh RELEASE_PRODUCTS NEW_DELIVERY_DIRECTORY`.
The benchmark needs an unlocked graphical session, an unobstructed lower
corner and an active display. Run only when the machine is available.
The window ignores clicks and cannot become key. Keep the app bundle
unchanged. Use a new output directory for every run.

```sh
MR_LANDSCAPE=1 MR_REGIONAL_VIEWS=1 MR_MARKET_WALK=1 MR_MARKET_CONTROLS=1 \
MR_MARKET_PRESENTATION=1 MR_MARKET_BENCHMARK_SECONDS=15 \
/usr/bin/time -l "$APP/Contents/MacOS/monsoon-republic" --regional-survey --output-dir "$NEW_DIR"
```

The survey also performs offscreen work. Only the interval between first
and last measured on-screen callbacks counts toward duration. Each lap
recreates both 40-tick crossing legs and records 22 frames at 1024 × 576.
The initial clear is logged separately. The recorder validates every
sample and writes drained lap measurements to `market-sessions.jsonl`.
It never saves player progress. This scripted camera path is not a
foreground interaction test or a 4K claim.

Require successful exit, final lap count and matching elapsed time.
Compare all intervals, including lap transitions, with the frozen limits.
Only after the 15-second pilot passes, use 1800 twice then 7200 seconds
on the same build and device. A failed run stays failed. Unset the
benchmark variable for the ordinary single crossing pair.
