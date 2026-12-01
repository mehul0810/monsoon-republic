# Performance

Primary target: sustained 4K output at 60 FPS on an M1 Max with 32 GB unified memory, subject to physical-hardware measurement. The presentation budget is 1000/60 ms (approximately 16.67 ms). The native game requests 60 FPS; that request does not establish achieved cadence or 4K resolution. A small offscreen draw and a short background probe are only integration checks. Measure presentation intervals, actual drawable dimensions, memory pressure and a reproducible warm route before expanding the map.

## Varsha render stage baseline

The serial 219-command shop and driving route on the reference M1 Max reported the following 4K GPU p95 on 2026-12-01. The table uses one instrumented run for stage values and the adjacent uninstrumented runs for the whole-command range.

| Measurement | p95 |
| --- | ---: |
| Whole command without counters | 4.06–4.10 ms |
| Whole command with counters | 4.10 ms |
| Sun shadow vertex / fragment | 0.117 / 0.025 ms |
| HDR scene fragment | 3.69 ms |
| SDR resolve fragment | 0.117 ms |

The release built against the exact engine pin repeated the full route with all six stage readings present on every command. It measured 4.49 ms whole-command p95 and 4.08 ms HDR fragment p95. The previously published game binary also returned 4.45 ms p95 on a repeat. Earlier runs of that binary measured 34.3–36.6 ms p95. The cause of that variation is still unknown. HDR fragment work was the largest measured cost in both profiles. Stage windows can overlap. These captures exclude display pacing, sustained thermal load and unvisited gameplay paths.
