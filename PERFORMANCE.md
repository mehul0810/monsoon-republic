# Performance

Primary target: sustained 4K output at 60 FPS on an M1 Max with 32 GB unified memory, subject to physical-hardware measurement. The presentation budget is 1000/60 ms (approximately 16.67 ms). The native game requests 60 FPS; that request does not establish achieved cadence or 4K resolution. A small offscreen draw and a short background probe are only integration checks. Measure presentation intervals, actual drawable dimensions, memory pressure and a reproducible warm route before expanding the map.
