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

## Comparing market rendering paths

Use the packaged release product and the same command as above. For
offscreen comparisons omit MR_MARKET_PRESENTATION and both benchmark
and in-flight variables. Keep the four landscape, regional, walk and
control flags. Each survey must have its own fresh output directory.

| Additional setting | Scope |
| --- | --- |
| None | Reference at 1024 × 576 |
| MR_REGION_CULLING=1 | Prior CPU interval test |
| MR_REGION_CULLING=planes | AEGIS conservative plane support using the actual pass matrix |
| MR_SEAM_PROFILE=1 | Offscreen per-stage counters for the crossing, requires stage boundary support |
| MR_OCCLUDE_HORIZON=1 | Experimental late background before glass, equal depth may change pixel ownership |
| MR_REGION_CULLING=lod | Existing GPU indirect path with reduced distant geometry |
| MR_METAL4_SCENE=1 and MR_FRAME_OVERLAP=1 | Scheduled Metal 4 passes and the two-camera comparison |
| MR_SEAM_ADAPTIVE=1 | Offscreen MetalFX spatial study with GPU-time feedback and native fallback |
| MR_MARKET_INFLIGHT=2 | Presented benchmark only, allow a second submission before joining the oldest display callback |

Use one culling value per process. Stage profiling and adaptive scaling
are separate from the Metal 4 route. A negative stage time denotes an
unavailable sample. Stages can overlap. CPU encoding is measured for the
command as a whole. Clip counters describe tested direct draws and their
index or vertex counts across passes, not unique vertices or pixels.
The second in-flight slot overlaps presentation only. Reuse still waits
for GPU completion, including upstream Metal 4 work. Keep every callback
in submission order and drain each lap. Use the ordinary depth of one
as a control. Never compare final-command GPU time with whole-frame
time across queues.

### Offscreen measurements

Game f96ab02 with AEGIS c799503, Apple M1 Max, macOS 27.0.1.
The first survey measured the following medians across 11 samples per leg.
Reference, plane and Metal 4 runs matched all 111 exported PNGs. The market
subset contains 22 crossing views and four walking views.

| Configuration | East ms | West ms | Exact market views |
| --- | ---: | ---: | ---: |
| Reference | 51.10 | 113.17 | 26 |
| Planes | 49.56 | 110.31 | 26 |
| Planes and late horizon | 46.24 | 87.61 | 26 |
| GPU LOD | 46.25 | 115.04 | 20 |
| Planes and adaptive | 40.11 | 79.07 | 8 |
| Planes and Metal 4 | 47.35 | 117.95 | 26 |

Metal 4 uses wall time through completion. Other rows use command GPU time.
Four scheduled pairs matched both camera references. Plane tests excluded
5,158 of 10,446 eligible batch submissions. A separate profiled run measured
median HDR fragment times of 33.09 ms east and 98.93 ms west. The seam did
not trigger the road reflection pass. Late horizon changed 21 images
elsewhere. Adaptive and LOD results do not meet exact image parity. Keep
these paths opt-in. These measurements do not establish display cadence
or sustained performance.

A reverse-order repeat of planes, prior interval clipping and reference
matched all 111 images per run. On the separate 60-command walk the
plane path measured 63.68 and 64.01 ms median GPU time versus 68.94
and 68.53 ms unculled. Prior interval clipping measured 64.98 ms in
the same candidate. Most of the observed difference is associated with
turning clipping on. The small difference between the two clipping tests
does not establish a general performance advantage.
