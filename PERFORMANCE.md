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

## 1440p reconstruction at 4K output

Four paired runs on the M1 Max replayed the same 219 states with eight warmup pairs and alternating encode order. Both paths output 3840 × 2160. The spatial path reconstructs HDR from 2560 × 1440 before the same SDR resolve. The first three runs used a local engine checkout. The fourth used this game's exact engine pin.

| Run | Native GPU p95 | Spatial GPU p95 |
| --- | ---: | ---: |
| 1 | 4.190 ms | 3.233 ms |
| 2 | 4.216 ms | 3.359 ms |
| 3 | 4.591 ms | 3.540 ms |
| Pinned release | 4.330 ms | 3.264 ms |

Across eight fixed image pairs, mean absolute differences were 0.43–0.98 per 8-bit RGB channel. Per-image p99 differences were 6–14. At full pixel size, some rain, lettering and window trim show stronger outlines with spatial reconstruction. The logical color and depth targets plus the spatial HDR output use 110,592,000 bytes for spatial and 99,532,800 bytes for native. These sizes exclude the common output, driver padding and MetalFX scratch. The paired run holds both target sets, so it cannot establish memory residency for either path alone.

The pinned release reproduced all 16 comparison PNGs byte for byte. Its 67 default native route PNGs also matched the previous published game revision byte for byte.

The spatial path stays in the offscreen diagnostic. A playable quality decision requires motion review, separate residency measurements and warm presentation measurements at a matched output size.

## Varsha Tea service counter

Three packaged 219-command native 4K replays on the M1 Max compared the same character asset revision before and after the shop update. GPU p95 ranged from 4.333–4.381 ms before and 4.347–4.377 ms after. The runs completed the same shop, chai, drive, exit and restart sequence. These measurements are serial and offscreen.

The packaged AppKit run confirmed the same sequence through the native controls. The capture recorded 8,048 intervals with observed 2200 × 1360 drawables and two callbacks still pending at close. The sampled thermal state stayed nominal. Peak sampled process footprint was 220,005,360 bytes and peak sampled Metal allocation was 122,175,488 bytes. These peaks can overlap in unified memory.

## Wet-road reflections

On the M1 Max, three alternating packaged runs of the 219-command native 4K route measured GPU p95 of 4.315–4.445 ms before and 4.946–5.102 ms with reflections. Both versions used the same facial animation and apron assets. The profiled run encoded the mirrored scene on 102 of 219 commands. Its reflection vertex p95 was 0.421 ms and fragment p95 was 0.612 ms. Stage intervals can overlap with each other.

For 3840 × 2160 internal rendering, the private reflection color and depth targets are 1920 × 1080 and total 24,883,200 logical bytes before driver padding. The renderer reuses the allocation through the wet and dry phases. The capture only runs when the road is wet and its projected bounds cover the view. The 4K spatial comparison retains a separate capture size for the reconstructed path. These measurements describe serial offscreen work.

## Ambient contact occlusion

On the M1 Max, three alternating packaged runs of the 219-command native 4K route had GPU p95 values of 5.034–5.142 ms before and 5.431–5.563 ms with contact occlusion. The profiled pass reported 0.177 ms vertex p95 for opaque contact depth and 0.287 ms fragment p95 for the visibility mask. The stage windows can overlap.

The 4K path uses 1280 × 720 for the depth and visibility targets. Together they use 7,372,800 logical bytes before driver padding. The game samples the mask with depth guidance and applies it to the main scene’s diffuse ambient light. The offscreen comparison also completed 219 native and reconstructed 4K pairs and all route commands at both 3840 × 200 and 320 × 2160.

## Warm native presentation replay

On 2026-12-01, the packaged app presented one warm-up lap and three recorded laps on an Apple M1 Max with 32 GB unified memory on macOS 27.0.1. The built-in panel reported 3456 × 2234 pixels. The window scaled the fixed 3840 × 2160 drawable to the desktop.

All 6,789 recorded submissions presented at that size. The 6,788 intervals covered 113.12 seconds, with zero missing callbacks, invalid samples, pause boundaries or excluded submissions. Sampled average cadence was 60.00 intervals/s. The median was 16.67 ms, p95 and p99 were 25.00 ms, and the maximum was 33.33 ms. Rounded to 0.1 ms, the interval counts were 459 at 8.3 ms, 5,893 at 16.7 ms, 414 at 25.0 ms and 22 at 33.3 ms. P95 exceeded the 16.67 ms budget.

The highest sampled process footprint was 415,040,544 bytes and the highest sampled Metal allocation was 284,229,632 bytes. These can overlap in unified memory. Thermal state stayed nominal in all 114 samples. The same packaged build measured 5.79 ms GPU p95 in the separate serial 4K offscreen benchmark. The native replay measures renderer and window delivery with prepared route states. Sustained frame pacing during live input on a 4K-capable display remains open.

### Display-link scheduling

On the same Mac and through-route, Metal display-link scheduling brought p95 and p99 from 25.00 ms to 16.67 ms. In the 6,788 captured intervals, 4 rounded to 25.0 ms or longer, compared with 436 in the original run. Average cadence stayed at approximately 60 presentations/s. All 6,789 recorded 3840 × 2160 drawables presented with zero missing callbacks or invalid timestamps. Sampled thermal state stayed nominal. Peak sampled Metal allocation rose from 284,229,632 to 317,931,520 bytes.

Live window resizing switches back to MetalKit scheduling. A packaged zoom and restore run presented at 2200 × 1360 and 3456 × 1960, with three invalid timestamps and one outstanding callback at close. Input-to-display latency, a physical 4K output, and multi-display transitions remain unmeasured.

### Curb contact correction

Before the city expansion, three alternating packaged 219-command offscreen 4K runs on the M1 Max measured GPU p95 of 5.558–5.631 ms in 1.4.2 and 5.611–5.632 ms with the curb fit. The median of the three p95 values was 5.576 ms and 5.624 ms respectively. These serial measurements include the same shop and driving route.

### Scanned asphalt

On the M1 Max, the baseline and pre-integration road candidate completed the same 265-command shop and driving
route at 3840 × 2160. These consecutive offscreen runs give the following GPU times.

| Game build | Median | p95 | Maximum |
| --- | ---: | ---: | ---: |
| 1.4.9 (23) | 5.857 ms | 7.512 ms | 18.223 ms |
| Road candidate `36b969c` | 5.866 ms | 7.088 ms | 17.460 ms |

At the end of the regional survey, reported Metal allocation rose from 579.4 to
590.2 MiB. The new pair of 1024² RGBA8 maps occupies 8 MiB before mipmaps.
The timing comparison consists of one run per build.

The same road candidate's native replay presented one warm-up lap and three recorded laps
with a fixed 3840 × 2160 drawable. All 8,367 submissions produced valid timestamps.
Across 8,366 intervals, the median, p95 and p99 were 16.667 ms and the maximum
was 16.683 ms. Thermal samples stayed nominal. Peak sampled process footprint
was 1,153,090,760 bytes and peak Metal allocation was 869,236,736 bytes.
Those memory figures may overlap. The replay prepares its simulation in advance,
and macOS can scale the drawable to the panel. Input latency, physical 4K output
and longer sessions remain unmeasured. The 1.4.9 native comparison stopped on a
drawable-size change, so only the offscreen results above are paired.

The integrated harbour and road build, 1.4.11 (25) at `abdf353`, completed
the 265-command offscreen route at 6.744 ms median, 8.400 ms p95 and 10.858 ms
maximum. Its three recorded native laps presented all 8,367 fixed 3840 × 2160
drawables. Across 139.43 seconds the average was 60.0003 intervals/s, with a
16.667 ms median and p95. The p99 and maximum both reached 25.000 ms. Of 8,366
intervals, 84 exceeded 20 ms. Thermal samples stayed nominal. This measures
presentation of the prepared route on one M1 Max. The variation matters to
perceived smoothness even with a 60 Hz average.

## Playable neck and head motion, 1.4.12 (26)

Kavya uses the same vertex counts and eight-byte correction weights as 1.4.11.
Adding the animated skull pivot costs 864 bytes across the 144 baked keys.
The renderer composes the two joint rotations once for 1,575 vertices fully
bound to the skull. Blended vertices retain their two weighted rotations.
The seven pose vectors occupy a single 112-byte vertex binding per scene pass.
Matched M1 Max packaged replays measured the following GPU command times.

| Workload | 1.4.11 median / p95 | 1.4.12 median / p95 |
| --- | --- | --- |
| 315 turning poses at 1024 × 576 | 2.817 / 7.077 ms | 3.381 / 8.081 ms |
| 265-command shop and driving route at 3840 × 2160 | 6.434 / 8.439 ms | 6.685 / 8.153 ms |

The turning pass exports PNGs between draws. Its CPU encoding p95 was 0.290 ms
before and 0.238 ms after. Each number comes from one run of the named workload.

The final signed app at `619dafb` presented one warm-up lap and three recorded
laps with its drawable fixed at 3840 × 2160. All 8,367 recorded submissions
produced valid timestamps. Across 8,366 intervals the median, p95 and p99
were 16.667 ms, the maximum was 33.333 ms and the average was 59.9931
intervals/s. The 1.4.11 control on the same Mac had a 16.667 ms p99 and
25.000 ms maximum. Thermal samples stayed nominal. Earlier 1.4.12 candidates
returned two to four invalid timestamps per completed run. The capture rejected
them. The valid run measures this prepared route on one M1 Max.

## Kesar Pass terrain, 1.4.13 (27)

The signed game completed the 53,006-step Sagar Harbour to Kesar drive and
the on-foot exit. The table gives offscreen Metal command times on the same
M1 Max. Each cell is the median / p95 from 24 warmed commands at one fixed
3840 × 2160 pose. The 1.4.12 control used the same measurement code and
produced the same 34 survey PNGs, byte for byte, as the packaged 1.4.12.

| Pose | 1.4.12 GPU | 1.4.13 GPU | 1.4.12 CPU encode | 1.4.13 CPU encode |
| --- | ---: | ---: | ---: | ---: |
| Kesar, in the car | 3.994 / 6.152 ms | 3.967 / 4.213 ms | 0.217 / 0.257 ms | 0.168 / 0.188 ms |
| Kesar, on foot | 4.329 / 5.642 ms | 4.304 / 4.358 ms | 0.202 / 0.260 ms | 0.173 / 0.217 ms |

At those poses the 25 active sectors and distant ridge occupied 7,673,088
bytes of geometry, up from 7,103,616. The two 1024² rock maps add 8 MiB
before mipmaps. At the end of the survey Metal reported 633.8 MiB allocated
in the new build and 622.5 MiB in the instrumented control. Each timing
distribution comes from a single run.

A separate Release-mode CPU comparison constructed the same 25 Kesar sectors
twice to warm up, then ten times per revision. Median construction time for
all 25 rose from 5.992 to 6.270 ms. Peak time rose from 6.593 to 6.985 ms.
Emitted vertex counts were 108,120 and 108,636 respectively. The harness
consumed the generated meshes and excluded Metal upload and presentation.

The signed game at `de122d1` also completed the 265-command 4K shop and driving
route through the normal input mapper. GPU median was 6.056 ms, p95 was
7.677 ms and maximum was 40.793 ms. The maximum exceeded a 16.67 ms frame
budget. A separate 315-pose turning capture at 1024 × 576 measured 3.815 ms
median and 4.726 ms p95 on the GPU, with CPU encoding at 0.219 / 0.266 ms.

The windowed replay at the preceding gameplay commit `271ef06` presented all
8,367 recorded 3840 × 2160 drawables on the same Mac. Across 8,366 intervals,
the median, p95 and p99 were 16.667 ms and the maximum was 25.000 ms.
The final `de122d1` window replay lost focus and the recorder rejected it.
Window pacing for that exact revision remains unverified.

## Kesar outcrop, 1.4.14 (28)

The signed 1.4.13 and 1.4.14 apps each drove 53,006 simulation steps from Sagar
Harbour to Kesar Pass. Both followed the same line within 2.730 m of the road
centre. In 1.4.14 Kavya also exited the car, walked up to a boulder, stopped
against it and backed away. A separate geometry check found triangles crossing
the terrain on all 14 placements. Some mid-slope cast shadows still appear
detached in the parked-car view.

Each row summarizes 24 warm, offscreen Metal commands from the same camera
and lighting on an M1 Max at 3840 × 2160. The runs exclude initial streaming,
PNG export and display presentation. All timings are milliseconds.

| Kesar pose | 1.4.13 GPU median / p95 | 1.4.14 GPU median / p95 | 1.4.14 CPU encode median / p95 |
| --- | ---: | ---: | ---: |
| Parked car | 4.038 / 5.157 | 4.907 / 5.453 | 0.306 / 0.723 |
| On foot | 4.313 / 5.059 | 5.218 / 5.741 | 0.269 / 0.392 |

With 25 sectors resident at Kesar, geometry increased from 7,673,088 to
7,967,296 bytes. The new scan and bedrock textures occupied 33,914,880 Metal
bytes. The renderer test returned to town, observed zero resident outcrop
textures and instances, and verified that both reloaded on returning to Kesar.

The separate 265-command shop and driving route measured 6.325 ms median,
8.051 ms p95 and 20.957 ms maximum GPU time at 4K. The maximum exceeded the
16.67 ms budget for 60 Hz. The 315 turning poses at 1024 × 576 measured
3.771 ms median and 5.593 ms p95 on the GPU. All 705 locomotion PNGs matched
the signed 1.4.13 captures byte for byte. The head-turn, reversal and gait
tests passed, and the hand-clearance diagnostic found zero crossing triangle
pairs in the sampled body and garment geometry. The nearest queried hand
vertex across the 190 controller poses was 21.75 mm from a tested surface.

## Neck and shoulder follow-through, 1.4.15 (29)

After a stationary 90° side-look input at 60 simulation steps per second, the
head, lower neck and rib cage first reached half their own settled turn at steps
5, 8 and 22 (83, 133 and 367 ms). The same test covered both sides and reversed
the input while the shoulders still faced the previous direction. At neutral
pitch the three rotations together give a sustained side glance of about 60°,
up from 45° in 1.4.14. The extra response uses the existing 112-byte player
joint uniform and the same animated meshes and maps.

The offline clearance diagnostic found zero hand-triangle crossings against
the tested body and clothing surfaces, including 250 controller poses covering
turns, gaze reversals, curbs and road grades. The nearest queried hand vertex
in those poses was 21.75 mm from a tested surface. Intermediate frames and
other outfits are outside that measurement.

| Signed M1 Max workload | 1.4.14 GPU median / p95 | 1.4.15 GPU median / p95 |
| --- | ---: | ---: |
| 315 walk, run and sprint turning poses at 1024 × 576 | 3.771 / 5.593 ms | 3.821 / 5.079 ms |
| 265-command shop and driving route at 3840 × 2160 | 6.325 / 8.051 ms | 6.769 / 8.207 ms |

These are individual offscreen replays. The 1.4.15 shop route peaked at
24.690 ms on the GPU, above a 16.67 ms frame budget. The signed build also
completed the full 53,006-step Harbour-to-Kesar drive and the boulder approach
and retreat. The comparison video uses the original 30 fps capture timing.

## Hand movement through the stride, 1.4.16 (30)

The V14 export bakes finger motion into the existing 5,225,488-byte player
pose stream. It uses the same number of vertices, keys and GPU draws as
1.4.15. The seated, pouring, squatting, airborne, door-latch and landing clips
match their earlier pose bytes. The garment, foot weights and look pivots
also match. The playable character still uses one wrist bone per hand.

The regression measures three fingertip-to-palm distances per hand at the 12
keys of each gait. Rigid wrist and arm movement preserves those distances. In
1.4.15 all 18 peak-to-peak spans were between 1.07 and 1.76 mm. In 1.4.16
at least two of the three measured digits per hand exceed 2.5 mm in each of
the walk, run and sprint. Across the six sampled fingertips, the spans were
1.04–4.54 mm walking, 1.13–4.80 mm running and 1.48–6.56 mm sprinting. The
pose format quantizes positions to 1 mm.

The clearance check tested 960 combinations of stride, pace and upper-body
pose, followed by 610 controller poses, including all 360 simulation ticks
in the close-up study. Both versions recorded zero crossings from the sampled
hand faces into the garment, non-adjacent skin faces or the hand itself.
The smallest queried vertex distance to the garment or selected body surfaces
in those controller poses was 21.75 mm. The test samples triangle surfaces
and excludes faces attached at a bind-space corner.

On the M1 Max, the first signed 4K shop-and-driving replay measured 5.702 ms
median / 7.509 ms p95 in 1.4.15 and 5.951 / 9.770 ms in 1.4.16. Maximum GPU
command times were 17.613 and 30.158 ms respectively. Three additional pairs
on the same 265-command route produced these ranges across runs:

| Signed build at 3840 × 2160 | GPU median | GPU p95 | GPU maximum |
| --- | ---: | ---: | ---: |
| 1.4.15 | 5.617–7.824 ms | 7.361–10.772 ms | 12.386–17.714 ms |
| 1.4.16 | 6.931–8.036 ms | 10.890–11.624 ms | 12.643–21.449 ms |

To isolate the pose change, another three pairs used the 1.4.16 executable in
both cases. One local app copy carried the original 1.4.15 poses. All 360 of
its hand-camera PNGs matched the 1.4.15 control images byte for byte. With old
poses the 4K GPU median ranged from 5.917 to 6.112 ms and p95 from 7.613 to
8.057 ms. With new poses the corresponding ranges were 5.930–5.979 ms and
7.564–7.890 ms. The overlapping ranges in this comparison leave the cause of
the higher tails in the earlier signed-build comparison unresolved.

The separate 315-pose turning replay in 1.4.16 measured 3.687 ms median and
4.429 ms p95 at 1024 × 576. These serial offscreen measurements exclude
display presentation. Some 4K commands exceeded the 16.67 ms frame budget.

## Varsha Tea greetings and service walls, 1.4.17 (31)

An accepted greeting gives Kavya a brief look at the speaker. Tests exercise
both sides at Dev’s doorway, the short delivery reply on the pavement, a
shorter regional speaker, and mouse or movement taking control during the
reply. A fixed-camera native replay captures the same doorway interaction at
30 fps. The player camera starts 1.574 radians away from the speaker. The
camera and player position stay under player control throughout the greeting.

The offline hand diagnostic found zero triangle crossings against clothing or
non-adjacent skin, or within the selected hands, across 960 synthetic poses
and 710 controller samples. These include 100 samples of the greeting and
departure. The smallest measured distance from a queried hand vertex to the
tested torso or garment surfaces in the controller samples was 12.57 mm.
Intersections between sampled instants remain unmeasured.

The tile and menu add 820 triangles to two existing district material batches.
Three alternating runs of each signed build completed the same playable
shop, tea, car and marker route on an Apple M1 Max. Each run sampled 265 GPU
commands at 3840 × 2160 offscreen.

| Game build | GPU p50 range | GPU p95 range | Slowest sampled command |
| --- | --- | --- | --- |
| 1.4.16 (30) | 7.505–11.551 ms | 11.908–18.031 ms | 26.996 ms |
| 1.4.17 (31) | 6.085–9.789 ms | 7.742–13.499 ms | 23.792 ms |

Both builds exceeded the 16.67 ms frame budget on individual commands.
Run-to-run variation limits attribution. Display presentation was excluded.

## Varsha Tea daylight, 1.4.18 (32)

The shop loads a 34,620-byte baked field for the doorway, two glazed bays and
their awning. Loading and uploading the field took 0.33–1.12 ms across three
signed launches on an M1 Max. The shader uses two trilinear samples for diffuse
lighting inside the room. Glossy frontage reflections can use a third.
Across 75 position and normal pairs, the mean absolute difference from rays
cast against the awning mesh was 0.00153 in normalized diffuse visibility.
The largest difference was 0.00837. Furniture and dynamic characters use
the existing contact and shadow passes.

Three alternating runs per signed build followed the same shop and driving
route. Each sampled 265 GPU commands at 3840 × 2160 offscreen on the M1 Max.

| Game build | GPU p50 range | GPU p95 range | Slowest sampled command |
| --- | --- | --- | --- |
| 1.4.17 (31) | 8.399–10.467 ms | 11.747–18.254 ms | 20.914 ms |
| 1.4.18 (32) | 6.776–11.690 ms | 8.267–13.667 ms | 16.800 ms |

The sample ranges overlap. These timings exclude presentation.

## Side glances during play, 1.4.19 (33)

When Kavya settles into a full side look, her lower neck tips about 5° toward
the look and her skull counter-tilts about 2°. The pose uses the existing
joint uniform. Small glances have less tilt. The signed motion replay covers
both directions, looking up and down, and turns at walk, run and sprint speeds.
In the matched look and walking-turn video the difference was subtle even in
the close crop. Review at the ordinary third-person distance was inconclusive.
During the 315 turning frames at 1024 × 576, GPU p95 measured 5.154 ms in
1.4.18 and 4.883 ms in 1.4.19 on an M1 Max.

The hand diagnostic exercised the wider roll limits at 24 points in each of
eight gait and transition scenarios, plus 710 controller poses. It found zero
hand triangle crossings against the tested clothing and non-adjacent skin.
The nearest queried hand vertex in the controller poses was 12.57 mm away.

Three alternating signed runs per build completed the same 265-command
shop and driving route at 3840 × 2160 on the M1 Max. GPU p95 ranged from
7.838–8.062 ms in 1.4.18 and 7.767–8.280 ms in 1.4.19. The slowest sampled
commands were 23.827 ms and 19.748 ms respectively. These are offscreen
measurements. Window presentation cadence was outside this comparison.

## Looking into movement turns, 1.4.20 (34)

In a 90° right turn with the camera held steady, the face led the torso by
21.6° after five 60 Hz simulation steps at walking, running and sprinting
speeds. In 1.4.19 the lead was 0.5–0.8°. After another 62 steps the previous
build still faced about 60° away from the new path. The new build was within
0.24° of it. These angles use the composed skull orientation and rib rotation.
The matched third-person captures show the difference during direction changes.
All 240 frames of the straight gait sequence matched the previous build.

Across 710 matched controller poses the body positions, stride phases and
foot-fit transforms agreed. The outfit check found zero sampled hand triangle
crossings against the tested clothing and non-adjacent skin. The nearest
queried hand vertex was 12.57 mm away. The signed game also completed the
53,006-step Harbour-to-Kesar drive.

Three alternating runs of each signed build completed the same shop and
driving route on an M1 Max at 3840 × 2160. Each sampled 265 GPU commands.

| Build | GPU p50 range | GPU p95 range | Slowest command |
| --- | --- | --- | --- |
| 1.4.19 (33) | 6.684–6.736 ms | 8.188–16.247 ms | 21.406 ms |
| 1.4.20 (34) | 6.664–6.778 ms | 7.976–8.271 ms | 19.356 ms |

These offscreen timings exclude display presentation.

## Residential windows, 1.4.21 (35)

Varsha's residential facades contain 343 projected panes. Of these, 316
are in the outer residential blocks and 27 are in the original gallery
buildings. Each closed pane uses six vertices in one shared material batch.
The previous glass boxes used 36 vertices per pane. This removes 10,290
vertices from those surfaces. The walls, frames, balcony rails and blinds
still have geometry.

Two photographed rooms share one sRGB cube array. The packaged base faces
occupy 3,145,728 bytes. The nine mip levels occupy 4,194,288 logical texture
bytes before driver padding. Parallax comes from intersecting the view ray
with a room-sized box. Furniture stays in the photographs, and the balcony
reflection approximates the local rail, parapet and soffit. Residential
collision remains at the facade.

Three alternating runs per signed build completed the 265-command shop and
driving route at 3840 × 2160 offscreen on an M1 Max.

| Build | GPU p50 range | GPU p95 range | Slowest sampled command |
| --- | --- | --- | --- |
| 1.4.20 (34) | 6.540–6.618 ms | 7.809–7.964 ms | 20.435 ms |
| 1.4.21 (35) | 6.577–6.638 ms | 7.907–7.962 ms | 19.326 ms |

The p95 ranges overlap. Both builds had individual commands over 16.67 ms.
The runs exclude display presentation.

At Tamarind Court, a separate test used the regional play renderer and the
same three camera states in both builds. Each pose had eight warm-up draws
followed by 24 serial draws at 3840 × 2160. All 24 wet-dusk draws included
the road reflection. The two daylight poses used the dry path.

| View | 1.4.20 GPU p50 / p95 | 1.4.21 GPU p50 / p95 |
| --- | --- | --- |
| Oblique daylight | 5.226 / 5.520 ms | 5.373 / 5.611 ms |
| Front daylight | 5.154 / 5.566 ms | 5.416 / 5.695 ms |
| Front wet dusk | 6.534 / 6.795 ms | 6.770 / 7.146 ms |

The largest observed p95 increase was 0.351 ms at wet dusk. Each fixed pose
was measured once per build. These samples exclude walking, streaming and
display pacing.

## Seated driver gaze, 1.4.22 (36)

During a left or right bend at 3.62 m/s, Kavya turned her face 13.2° into
the bend with the chase camera centered. The same steering input while
stationary left her facing forward. Panning independently of the steering
kept the same car position, heading and speed at every sampled step.

In a large parked glance, Metal readback measured 117 mm of movement at a
facial vertex, 32 mm at the lower neck and 45 mm at the shirt collar.
Both sampled palms held their authored position. All 1,360 body vertices
and 2,816 outfit vertices outside the neck and skull influences had zero
measured displacement. These figures measure the gaze correction against
the seated pose. The original open-finger pose still leaves a visible
gap at the wheel.

Three alternating runs of each signed build on an M1 Max replayed the
265-command shop and driving route at 3840 × 2160 offscreen.

| Build | GPU p95 range | Slowest sampled command |
| --- | --- | --- |
| 1.4.21 (35) | 7.979–7.994 ms | 19.572 ms |
| 1.4.22 (36) | 8.005–8.073 ms | 20.579 ms |

These route timings include individual commands above 16.67 ms. They
exclude display presentation.

## Driver grip, 1.4.23 (37)

The seated pose uses the existing vertex stream. The rounded steering rim,
hub and spokes add two material batches to the hatchback. Across the hull
and steering meshes combined, the net change is 400 vertices and 684 triangles.
The arm and finger fitting runs during the private art bake.

A Metal regression measures four finger pads and the opposing palm pad on
each hand against the rounded rim in car space. With the previous pose on
the same rim, the ten distances ranged from 82 to 135 mm. The fitted pose
brings all ten within 5 mm. A separate check measured the nearest
point on each of eight finger flanks at 1.82 to 4.06 mm from the rim. No hand triangles
crossed the rim in the seated pose. The body and outfit streams for the other
eleven clips reproduced byte-for-byte.

Five samples of the blend into the seat showed zero hand crossings with
another part of the hand, the body or the outfit. A separate forearm check
found 12 arm–sleeve triangle pairs at the original standing endpoint in both
builds. In the fitted build it found zero at 25%, 50%, 75% and fully seated.
These samples do not measure continuous contact or pressure.

Three alternating runs of each signed build replayed the 265-command shop
and driving route at 3840 × 2160 offscreen on an M1 Max.

| Build | GPU p95 range | Slowest sampled command |
| --- | --- | --- |
| 1.4.22 (36) | 8.101–15.065 ms | 26.057 ms |
| 1.4.23 (37) | 8.257–12.738 ms | 58.540 ms |

Run-to-run variation was substantial in both builds. The slowest command in
1.4.23 exceeded the 16.67 ms frame budget. These offscreen samples exclude
display presentation.

## Driver steering in 1.4.24 (38)

The road-wheel angle drives the cabin rim, hands, elbows and sleeves up to 45°
from center in each direction. The seated clip uses its existing twelve frames.
Neither pose stream grew. The wheel keeps its existing material batches and
triangle count. A fresh export reproduced the shipped body and outfit streams.

The packaged Metal probe samples both locks, all keys and their midpoints.
Eight finger points and two adjacent points on each palm stay close to the rim.
The two proximal palm points sit on the opposite side of the rim plane from
the fingers. The steering sweep left 1,639 strongly weighted neck and skull
vertices and 179 outfit vertices in place. In the independent mesh check,
37 seated angles and 12 transition poses had zero sampled hand crossings
against the full wheel, clothing or body. The upper hand still looks slightly
extended in the inspection view at full lock.

Three alternating runs per signed build replayed the same 265-command shop and
driving route on the M1 Max at 3840 × 2160 offscreen. Display presentation was
outside the measurement.

| Build | GPU p95 range | Slowest command |
| --- | --- | --- |
| 1.4.23 (37) | 8.567–12.614 ms | 21.241 ms |
| 1.4.24 (38) | 10.066–11.736 ms | 22.026 ms |

## Varsha and regional footways in 1.4.25 (39)

The city map covers 57 addresses, including all 52 outer lots. Walking from
Tamarind Court to the Municipal School follows a 90.1 m route. The route from
the school to the dispensary is 109.7 m. The game shares its city pedestrian
graph between map queries and scenery. Moving pedestrians and cars can still
obstruct a route. The six regional footpath replays use ordinary walking
controls from their individual starting points.

Three alternating signed-app replays of the 265-command route at 3840 × 2160
offscreen on the M1 Max measured GPU p95 of 8.326–8.491 ms in build 38 and
8.640–9.379 ms in build 39. The slowest commands were 14.989 ms and 19.363 ms
respectively. The separate 1024 × 576 regional survey recorded 38 timed GPU
samples with a 4.274 ms p95. Footpath inspection captures run outside those
38 samples. These measurements exclude display presentation.

## Households and walk-in ground floors in 1.4.26 (40)

Three alternating runs of the same signed, 265-command shop-and-driving
route on the M1 Max at 3840 × 2160 offscreen produced these GPU timings.

| Build | GPU p95 across three runs | Slowest command |
| --- | --- | --- |
| 1.4.25 (39) | 13.399–13.782 ms | 38.919 ms |
| 1.4.26 (40) | 13.764–14.120 ms | 18.559 ms |

The separate regional session loads the 33-household roster, the expanded
footways and the enterable homes. Its 38 timed 1024 × 576 captures recorded a
7.128 ms GPU p95, a 16.180 ms maximum and 640.2 MiB of Metal allocations
at the reporting point. The 26 footway studies run outside this timing set.

A 4K study of Aarti’s route used the regional session. Each view had one
warm-up command and 24 measured commands at the same pose.

| View | Nearby household residents | GPU p50 | GPU p95 | Maximum |
| --- | ---: | ---: | ---: | ---: |
| Patil family at home | 3 | 7.571 ms | 11.234 ms | 11.386 ms |
| Aarti on the street | 2 | 6.343 ms | 9.588 ms | 11.649 ms |
| North iron market counter | 1 | 6.904 ms | 12.928 ms | 13.039 ms |

These measurements cover GPU commands on one M1 Max. Display presentation,
end-to-end frame pacing and base M1 performance were outside this study.

## Patil home window in 1.4.27 (41)

Three alternating signed-app runs of the same 265-command shop-and-driving
route on the M1 Max used 3840 × 2160 offscreen output.

| Build | GPU p95 across three runs | Slowest command |
| --- | --- | --- |
| 1.4.26 (40) | 8.125–9.773 ms | 15.831 ms |
| 1.4.27 (41) | 8.103–9.724 ms | 26.145 ms |

The route above does not visit the Patil home. The separate populated
household study measured 6.502 ms GPU p95 and 6.716 ms maximum over 24
warmed 4K commands from inside the home. Matched captures with the same
camera and daylight confirmed the lighting change in two regions away from
the moving blind. The average 8-bit grayscale value of a sampled wall patch
fell from 150 to 96 and a floor patch from 132 to 92 when the blind closed.
These are display-encoded readbacks. The timing study excludes presentation
and does not establish sustained frame rate.

## Kavya’s fitted shoulders and groom in 1.4.28 (42)

The outfit went from 3,087 to 2,950 vertices and from 3,917 to 3,770
triangles. The pose and weight streams together dropped by 237,832 bytes.

Three alternating runs of the signed 265-command shop-and-driving replay
at 3840 × 2160 offscreen on M1 Max produced these GPU timings.

| Build | GPU p95 across three runs | Slowest command |
| --- | --- | --- |
| 1.4.27 (41) | 8.395–8.843 ms | 48.393 ms |
| 1.4.28 (42) | 8.806–12.610 ms | 38.731 ms |

A separate diagnostic alternated the build 42 executable and outfit with
the previous and current Metal shader resource. The respective GPU p95
ranges were 10.423–11.020 ms and 10.370–11.093 ms. This diagnostic holds the
pose and geometry fixed. The previous shader uses its generic fallback for
the new groom material IDs. Background CPU load varied during these runs.
The ranges do not isolate a cause for the slower tails in the signed-app
comparison. Presentation and sustained frame pacing are outside these
offscreen samples.

## Reused reflected sky and shadow samples in 1.4.29 (43)

Monsoon Republic updates a 512 × 128 RGBA16F sky texture once per render
command. The opaque scene and the mirrored street use the same sky lighting.
The sky visible above the street still uses the analytic cloud shader.
Four bilinear shadow comparisons cover the original nine-tap footprint.

The 4K profile below used the same 265-command shop-and-driving replay on
the M1 Max. The middle row changed only the shadow shader in a signed
study copy. The GPU command includes the sky texture update. The HDR
column measures the fragment stage, and stages can overlap.

| Variant | HDR fragment p50 / p95 | GPU command p50 / p95 | Maximum GPU command |
| --- | --- | --- | --- |
| Build 42 | 5.015 / 5.443 ms | 6.837 / 8.589 ms | 20.149 ms |
| Four shadow comparisons | 4.789 / 5.156 ms | 6.416 / 8.233 ms | 25.670 ms |
| Build 43 | 2.722 / 2.953 ms | 4.321 / 5.760 ms | 11.682 ms |

Unprofiled signed-app runs were more variable. Across all six runs per
build, GPU command p95 ranged from 8.120–59.966 ms in build 42 and
5.679–63.168 ms in build 43. A Blender workload and desktop activity were
present during parts of testing. These measurements do not isolate the
cause of the slow commands. The windowed replay reached setup for the
2,789-step lap, but its window closed before the recording completed.
Sustained presentation cadence remains unverified.

The GPU tests compare 5,063 shadow queries and 9,040 sky directions for
each of three weather states. In ten matched 1024 × 576 game views, the
mean per-channel RGB difference was at most 0.010 on an 8-bit scale.
The separate signed regional survey completed its drive, on-foot visits
and 38 timed captures. At Kesar Pass it measured 5.855 ms GPU p95 driving
and 4.709 ms on foot, each from 24 warm 4K commands at a fixed view.

## Queued engine lighting lookup in 1.4.30 (44)

The game now uses AegisMetal's `HDRLightingLookupPass` for the same 512 × 128
RGBA16Float reflection field. The pass budgets 524,288 logical texture bytes
and scopes each update and subsequent reads to one command on its queue.
The sky kernel takes cloud cover, dusk and weather time as packed floats.

All 257 district replay PNGs and five Patil window replay PNGs matched
build 43 byte for byte. Three alternating runs of the 265-command shop and
driving replay at 3840 × 2160 on the M1 Max measured GPU command p95 of
5.824–5.950 ms in build 43 and 5.693–5.831 ms in build 44. The slowest
command was 14.307 ms in build 43 and 12.864 ms in build 44. These serial
offscreen timings do not measure presentation.

## Opaque HDR material pipeline variants, 2026-12-18

A single offscreen M1 Max market survey compared the committed two-variant path with eight compile-time material variants. Both packages used the same engine pin, render settings, output sizes and route. The eight-key source specialized the same finishes already admitted by `isSolidFinish`; it did not add new shaders or alter the default path.

| Variants | Market GPU p50 | p95 | Maximum |
| --- | ---: | ---: | ---: |
| 2 | 69.370 ms | 76.691 ms | 81.867 ms |
| 8 | 68.892 ms | 81.068 ms | 85.122 ms |

The eight-variant run compiled all pipelines and matched all 111 survey images byte for byte. Its median changed by -0.478 ms while p95 increased by 4.377 ms. This single run does not show a reliable benefit, so the game keeps the two-variant set. The candidate passed the focused 24-test release suite and release build. Package startup cost and memory were not isolated. The app was run offscreen, so these values do not establish displayed frame rate or issue #5 qualification.

The compared engine revision was `886122ea78449ddb47c6f5d8c1b344eff8e0a054`. The two-variant renderer baseline came from game commit `9a0652d6266755314b4fb4a67242fd3231670ee2`, with its package pin updated to the engine revision above for this matched build. Its renderer source SHA-256 was `7014ba2a3c66a5727206dd70bc3ee62eb178734f1b51e876e7446e998bc00648`. The eight-variant candidate renderer source SHA-256 was `9f9c4aef3abc6884fced0ef434752a7fc7ccd1a7386e650a72a3c4a5e1e54c4f`. Each sorted 111-image manifest had SHA-256 `6bbad90c342c72f234789daeae29890f29fc44012fabf8d314b133c053ef88c4`. Host was MacBook Pro, Apple M1 Max, 32 GB, macOS 27.0.1.

## Adaptive spatial-resolution diagnostic, 2026-12-18

The packaged regional survey exercised `RegionalResolution` with the 30 FPS GPU budget, fixed 3840 × 2160 output, and the existing two opaque material variants. On the M1 Max, five native samples were 263.778–309.350 ms. Four samples at 2880 × 1620 were 172.925–195.084 ms. Four at 1920 × 1080 were 112.905–120.532 ms before optional detail reduction, followed by ten samples at the same resolution with balanced or constrained optional detail. A simulated scaler rejection returned to native, and the next sample recovered at 1024 × 576. The regular 111 route images matched the native survey byte for byte.

This was one offscreen policy diagnostic, not a 4K presentation run. The 1920 × 1080 tower view remained above the 33.34 ms budget, the adaptive-only views have no frozen quality floor comparison, and the repeated physical session gate has not passed. It is useful integration evidence for issue #130, while issues #5, #70 and #130 remain open.

The consumer was `3a786fd0f5eea112e3d95e34f212edcfbe05ec2e`, pinned to AEGIS `886122ea78449ddb47c6f5d8c1b344eff8e0a054`. Host was MacBook Pro, Apple M1 Max, 32 GB, macOS 27.0.1.

## District fixed material pipeline specialization, 2026-12-25

At game base `7660f7a3e4b476b5c1c8980a768ec6d90d07c4c6`, a separate
release built with the committed AEGIS pin `886122ea78449ddb47c6f5d8c1b344eff8e0a054`
reproduced the same 265-command offscreen route as the updated pin
`f246764fb934b94c64cfc964a4ca89044eeb449b`. On the Apple M1 Max (32 GB),
the earlier pin measured GPU p95 79.061 ms at 1080p and 229.906 ms at 4K;
the updated pin's original render path measured 79.098 and 230.020 ms.
These matched measurements do not implicate the AEGIS pin change.

The game now specializes 16 common opaque draw material tags in two bounded
AEGIS `MaterialPipelineVariants` sets for the non-landscape regional renderer.
The fixed tag allows the Metal compiler to eliminate unrelated shader paths;
cutout semantics, resolution, lighting, reflections, geometry, draw ordering,
market and transparent pipelines remain unchanged. Unsupported or unavailable
variants fall back to the existing unified pipeline. `MR_DISTRICT_VARIANTS=0`
restores the original path, and `MR_DISTRICT_EXTRA_VARIANTS=0` uses the first
set only. Conservative frustum culling was tested separately but did not improve
1080p p95, so its normal behavior is unchanged.

| Route | Original GPU p95 | Final GPU p95 (3 runs) | Final maximum |
| --- | ---: | ---: | ---: |
| 1920 × 1080 native | 79.098 ms | 41.816–42.314 ms | 65.112–67.516 ms |
| 3840 × 2160 native | 230.020 ms | 61.741–62.279 ms | 68.555–68.664 ms |

The instrumented native 4K run measured HDR scene fragment p95 28.687 ms
(previously 205.483), road reflection fragment 9.809 ms (previously 28.120),
HDR vertex 13.195 ms, contact-depth vertex 9.064 ms and shadow vertex 7.084 ms.
Stage intervals may overlap and are not additive. The final command p95 of
61.639 ms still misses the 33.33 ms budget. 1080p also misses the p95 budget.

The 257 matched 1024 × 576 district PNGs from the final default build and
its earlier 16-variant candidate were byte-identical. Compared with the
original unified route, decoded RGB averaged 0.0002494 per 8-bit channel;
no frame changed more than 0.0972% of pixels, and no frame had more than
0.0063% of pixels change by over 3 levels (isolated maximum 33). Selected
street, doorway, rain and shop images were also inspected. These are not
exact original pixel parity or proof of every game scene. All six final
benchmark runs completed the script's shop, chai, car, marker, exit and reset.

Final release executable SHA-256:
`02686da411de7b9c1e285be6477eb29de580a0a205f107a2fa2726e1469aed58`.
Renderer source SHA-256:
`7b279061ebd1d1e120c4c84738471cafd9b568fbcff419d8fc9fdd9ad766ff1b`.
The local source and pin diff are uncommitted; no engine repository change,
app installation, release, presentation or actual physical controller input
was performed. There were no active displays. The next priority is to isolate
shadow/contact/reflection geometry cost and HDR fragment tail on the same route
before changing the resolution or visual-quality floor.

## Ordinary regional rigid geometry and pass specialization, 2026-12-25

Starting from the exact 16-material-variant candidate above (`f246764`
AEGIS), the ordinary regional scene now uses a position-only vertex shader
for known rigid world draws in the sun-shadow and contact-depth passes, and
an equivalent rigid vertex shader with the existing fragment variants in
opaque district, horizon and reflected views. Explicit draw-list admission,
zero refinement and a bounded finish allowlist retain the full vertex path
for animated, uncertain and unsupported materials. The specialized sky
experiment was inconclusive and removed; eight extra architecture-only
fragment variants likewise did not reliably improve p95 and were removed.
The non-landscape, non-study, non-rebuilt ordinary scene also supplies a
function constant to remove proven-inactive optional study and landscape
branches. `MR_RIGID_DEPTH=0`, `MR_RIGID_COLOR=0` and `MR_ORDINARY_SHADER=0`
remain diagnostic controls, not reduced-quality settings.

| Native GPU p95 | 16-variant previous candidate | Final ordinary renderer (3 runs) |
| --- | ---: | ---: |
| 1920 × 1080 | 41.816–42.314 ms | 15.199–16.212 ms |
| 3840 × 2160 | 61.741–62.279 ms | 35.577–35.801 ms |

The rigid-only 4K profile measured shadow vertex p95 1.702 ms (was 7.084),
contact depth vertex 2.624 ms (was 9.064), reflection vertex 3.083 ms
(was 11.345), HDR scene vertex 4.945 ms (was 13.195), and HDR scene fragment
28.796 ms. These stage windows can overlap. The ordinary scene specialization
further reduced median fragment work; 4K native still misses the 33.33 ms p95
budget (highest native p95 35.801 ms in three warm runs), while the native
1080p serial GPU p95 is below 16.67 ms.

Using the existing AEGIS HDR spatial upscaler, the paired 265-command replay
at 3840 × 2160 output with 2560 × 1440 internal rendering measured:

| Path | GPU p50 | GPU p95 | GPU p99 | GPU max |
| --- | ---: | ---: | ---: | ---: |
| Native 4K | 26.190 | 36.169 | 41.007 | 51.506 ms |
| MetalFX spatial 4K output | 18.262 | 23.867 | 27.432 | 30.642 ms |

All commands on the spatial path were within 33.33 ms for this replay; 195 of
265 remained above 16.67 ms. This qualifies the GPU budget for a 4K output
30 FPS mode on the tested route, not native 4K or presented 30/60 FPS.
Both paired target sets are resident; the benchmark is not a peak-memory
measurement. The interactive window still requires separate verified cadence,
actual display and physical input; do not cap the existing 60 FPS replay
without preserving simulation timeline and watchdog semantics.

Both rigid depth and color changes matched all 257 previous 1024 × 576 PNGs
byte for byte. The optional-study specialization compared with the rigid-only
reference had 42 exact images; average RGB error 0.0000508 per 8-bit channel,
maximum changed pixel fraction 0.01984%, maximum fraction over 3 levels
0.00204%, isolated maximum channel difference 34. The renderer keeps the
original full behavior for configurations that may activate those branches.
No resolution or effect quality was lowered on the native comparison. The
MetalFX comparison uses a lower internal resolution explicitly, and captures
were exported separately; it is not a native pixel-parity claim.

Renderer source SHA-256 `cdce85408579815ddb5a2af73956595b19ab483ad39a7b58b371d532336074c7`;
shader source SHA-256 `75e308588438f1635b2b52961a342d2645868855214547488fe63576cdc9271a`.
Local Monsoon changes only. Engine checkout clean and still pinned to latest
`f246764`; no engine push, installed app, save, deployment or release change.

After removing the experimental variants, the release was rebuilt from the
same source hashes. Final executable SHA-256
`2b9c9e6365e2ff79c182f35cc605d4f435b71106405ddc41530952ed9827a51f`.
A fresh 265-command native replay measured 16.142 ms p95 at 1080p and
36.698 ms p95 at 4K. The final paired MetalFX replay measured 23.572 ms p95,
26.450 ms p99 and 30.289 ms maximum at 4K output; all 265 commands were
within the 30 FPS GPU budget. The rebuilt 257-image export matched 254 PNGs
exactly against the prior same-source candidate, and the other three
changed at most 0.00085% of pixels per frame and at most 3 RGB levels.
Eight paired 4K spatial/native stills measured RGB SSIM 0.9317–0.9855;
the spatial path is a quality/performance tradeoff, not native parity.

## AEGIS shared native-first policy — physical M1 Max retest (2026-12-25)

AEGIS [PR #289](https://github.com/mehul0810/aegis-engine/pull/289) was merged
by the owner at `4cacd45a5dad09611c8b0e1c5057066ae3868bce`. The exact merge
tree matches reviewed head `72ed685bd35f1686b3e86b1db8015beafbcb871f`.
The resolved AEGIS checkout and built executable both report the merged SHA.
The shared serial adapter queries actual MetalFX support; the regional owner
opts in with `MR_ADAPTIVE_RENDERING=1`, begins native and uses a 30 FPS target
with a 28.33 ms GPU controller budget. The owner retains simulation, target
allocation, detail mapping and presentation. Unsupported or refused scaling
falls back to native. Existing replay presentation cadence remains unchanged.

Physical Apple M1 Max, release executable SHA-256
`7771bc7528a736157d0951b1c80754cf676bcc320830af00450dd9f2c4533de8`.
Same ordinary shop-to-car route, 265 measured completed commands per run;
adaptive runs use 8 separately logged initial warm commands.

| Mode and output | GPU p50 | GPU p95 | GPU max | Samples over 33.33 ms |
| --- | ---: | ---: | ---: | ---: |
| Adaptive 3840 × 2160 run 1 | 16.656 | 25.223 | 30.608 | 0 / 265 |
| Adaptive 3840 × 2160 run 2 | 16.652 | 25.115 | 32.188 | 0 / 265 |
| Adaptive 3840 × 2160 run 3 | 16.627 | 25.067 | 32.233 | 0 / 265 |
| Adaptive 1920 × 1080 | 11.776 | 13.530 | 16.485 | 0 / 265 |
| Explicit native 3840 × 2160 | 22.637 | 31.485 | 43.752 | tail exceeds budget |

All adaptive 4K runs began native and switched once to spatial MetalFX
(2560 × 1440 input, 3840 × 2160 output). Native/spatial counts were
75/190, 76/189 and 76/189 respectively. All 795 measured 4K samples were
within 33.33 ms, and all 265 1080p samples stayed native and below 16.67 ms.
Full optional detail was retained in each run. The 4K route is a measured
30 FPS GPU budget, not native 4K or verified presented FPS. The 1080p run
does not establish a physical 60 FPS display cadence. Startup commands are
excluded from the measured replay but logged; the policy intentionally
requires repeated misses before reducing resolution. No asset, shader,
simulation, installed app, saved game, or remote Monsoon changes in this
integration. Actual physical display/input, additional hardware tiers and
temporal history qualification remain independent work.

Final validation: the AEGIS hosted Swift, Release and Address Sanitizer jobs
all succeeded on the reviewed head (workflow run 51768142671). Final local
AEGIS suite: 1,621 tests, 17 skipped, no failures. The focused physical-device
Monsoon `RegionalResolutionTests` pressure/refusal/resize test also passed.

## Regional visual upgrade — 1.4.68 / build 82 (2026-12-25)

Engine stays pinned to latest AEGIS main `4cacd45a5dad09611c8b0e1c5057066ae3868bce`.
The regional player and Idris now use the original bundled photo cast and
its authored pose/PBR maps; other NPCs retain their legacy meshes. Matched
images show richer daylight and material response, articulated facades,
drainage and road shoulder markings, more varied broadleaf and palm geometry,
textured turf, and more defined distant terrain. The goal is photorealism;
close NPC faces, vehicle silhouettes, terrain, interiors and architecture
still show simplified art and are not photorealistic sign-off.

The first upgraded version increased 1080p GPU p95 from ~13.5 ms to 27.1 ms;
stage timing identified world vertex work (contact depth 6.861 ms p95,
reflection vertex 10.075 ms p95). We retained the authored foliage and
introduced a shared, bounded foliage transform in the lightweight depth
and color paths, plus conservative static sector/horizon culling on the
ordinary regional route. We retained weather, collisions, rooted crowns,
and the same GPU resources and original view composition. Culling on/off
matched 256 of 257 captured PNGs byte for byte. Decoded idle differed
by one pixel, one RGB level, consistent with tiny numerical variation.
No dropped visible geometry was observed in that matched route.

Physical M1 Max release executable before signing SHA-256
`c148315520713cd186eff5d217f95699dd8c5787eb93339a8d8ea148be96c118`.

| Same 265-command replay | p50 GPU | p95 GPU | max GPU |
| --- | ---: | ---: | ---: |
| 4K adaptive 1 | 18.464 ms | 24.646 ms | 30.014 ms |
| 4K adaptive 2 | 17.323 ms | 24.263 ms | 29.139 ms |
| 1080p native 1 | 11.868 ms | 13.812 ms | 16.634 ms |
| 1080p native 2 | 12.307 ms | 14.685 ms | 16.375 ms |

All 530 measured 4K-output commands were within 33.33 ms. Both runs
started native and selected 2560 × 1440 spatial reconstruction after
77/76 native commands respectively. All 530 1080p commands stayed native
and within 16.67 ms. Full optional detail was retained across all four
runs. Initial warm commands are logged separately; these are serial GPU
duration measurements, not presented FPS or universal device qualification.

Full local Release suite: 609 tests, 35 skipped, zero failures. The
previously unspecialized atmosphere probe is now specialized explicitly
without changing the reference assertions. Standard local versioned
bundle 1.4.68/build 82 verified arm64/macOS 14 minimum, matching engine
metadata and four resource-bundle digests, strict ad hoc signature and
headless smoke. Signed executable SHA-256
`f389fb06c6f2d780c14731e1383509909e960edf5d98c445b1978ff8630df7e9`.

Actual native foreground playtest of the exact installed bundle
(`--full-world`): walked from spawn across the road into Varsha Tea,
confirmed the objective advanced; walked further inside, opened the city
map, closed the map and reset the route. Observed rendered scenes and HUD
response. The packaged app was left ready at spawn; earlier installation
and bungalow save remain unchanged. Driving and full route exercised by
the scripted input mapper, not manually driven in this interactive check.
Actual display pacing remains unmeasured. No public release.

## Regional locomotion upgrade — 1.4.69 / build 83 (2026-12-25)

Pinned reviewed AEGIS main `350e13f4162b8802ce4ccdb3a3b70c35362826cc`.
Player acceleration, braking, gait weights, short-stride travel and foot plants
are evaluated at the fixed simulation step. Local regional actor presentation
uses per-identity travel phase, bounded heading response and asynchronous idle
phases powered by AEGIS's damped response. The existing optional market
performer retains its calibrated linear shoe-contact lane. Existing bungalow
and quarter fixture mechanics remain intact.

Full native Release regression suite: 614 tests, 35 skipped, zero failures.
On the bundled photorig, over 198 consecutive support-foot intervals through
starts, stops and turns, the AEGIS two-bone correction reduced accumulated
world-space sole travel from 3.802 m raw to 3.168 m fitted (16.7%). This compares
corrected versus uncorrected samples of the same candidate, not build 82
versus 83. The complete regional input route, market both directions, and
anticipatory reversal gaze all passed.

Physical M1 Max, exact unsigned release executable SHA-256
`0eaeb930a9d6849748c029a39628bf4cb05f2436d9fa0ad68040ed7d387e756e`:

| Regional replay (303 measured commands each) | p50 GPU | p95 GPU | max GPU |
| --- | ---: | ---: | ---: |
| 4K output, native-first adaptive | 17.125 ms | 24.172 ms | 28.881 ms |
| 1080p output, native | 11.614 ms | 13.690 ms | 15.396 ms |

All measured commands met the respective 30/60 FPS GPU budget. The longer
route allows the reduced walking pace but retains the same objective and
collision checks; it is not an identical frame-position benchmark against
build 82. Neither test represents actual presented FPS.

The same deterministic locomotion inputs produced 705 offscreen frames
each in build 82 and build 83. Inspected matching walk and reversal
observations. An actual foreground session of the signed build started at
Sagar Harbour, observed Idris, walked/turned, reset to Varsha, observed two
legacy pavement pedestrians moving, entered the tea shop and saw the objective
advance, then reset to spawn. Standard local bundle version/build and strict
signature verified; packaged smoke passed. Signed executable SHA-256
`92841cb82d93411f2f93e77b9b8e5e777bb8a9d7d1c3997f58f253b8463ed95a`.

The existing photo and legacy vertex clips remain the art ceiling: close
movement still exhibits stylized limb poses. A complete calibrated skeletal
motion library, retargeted onto all character rigs with full-body transitions
and per-NPC contact IK, is not shipped by this controller pass.

## Regional skeletal cast and wardrobe, 1.4.70 (84)

Verified locally on the M1 Max against AEGIS
`350e13f4162b8802ce4ccdb3a3b70c35362826cc`. All twelve fitted actors
were admitted (48 chunks, 135,206 vertices), with a 22-joint skin palette
per actor. Captured locomotion is retargeted at load; rendering shares
each sampled palette across scene, shadow and reflection passes. Corrected
the donor's distal fingers being bound to thighs and the captured wrist
direction being inverted. The shirt/trouser mask now excludes distal hands.
The wardrobe has fitted separate shells, seams, shoes and cloth PBR maps.
These are the cooked runtime assets now approved for publication. An asset-free
checkout intentionally falls back to the last bundled cast until they are installed.

| Serial offscreen output | Build 83 GPU p95 | Build 84 fitted-cast GPU median / p95 / max |
| --- | ---: | ---: |
| 3840 × 2160 adaptive, 303 measured commands | 24.172 ms | 20.534 / 24.785 / 34.964 ms |
| 1920 × 1080 native, 303 measured commands | 13.690 ms | 16.256 / 18.872 / 20.350 ms |

The 4K route achieved its 33.33 ms GPU p95 budget with two individual
commands over that budget. The 1080p GPU p95 misses a 60 FPS frame budget;
129 commands took longer than 16.67 ms. Both routes finished the same
shop, chai, car, marker, exit and reset input sequence. No physical 4K
display cadence or sustained thermal claim follows from these serial tests.

The final full release suite executed 619 tests, 35 skipped and zero
failures, including five new fitted-cast checks. Visual renders of idle,
walk, run, crouch, pedestrian and seated Dev were inspected. Shoe-contact
sample maximum supporting sole height was 45.5 mm; persistent world-space
foot locking is not yet qualified. The signed separate local app passed
strict code signature validation and packaged smoke. A native foreground
playtest observed the regional cast at Sagar Harbour and in Varsha Quarter,
walking pedestrians, player walk/run and successful entry into Varsha Tea
with the objective advancing. A separate 640 × 360 replay with the fitted
manifest temporarily absent completed the same route on the fallback cast.

The sample close-ups are not photorealistic at this stage: neckline/hem
topology, garment drape and fine skin/hair/finger detail still require
authored refinement. Special vehicle, handset and tea hand contacts retain
their previous calibrated topology. The actual physical app remained at its
start for user review. No VoiceOver or narration assessment was performed,
per owner direction.

## Adaptive cinematic and regional character repair, 1.4.71–1.4.72 (85–86)

The local candidate pins AEGIS
`54cdec4657260f5ffe05cc6ef0ad763c63780772`. AgX tone mapping replaces
the default regional color transform; the reference lanes can retain
the prior transform. Scene-estimated exposure responds gradually to
interior, cloud and dusk anchors (not measured image luminance). Half-
resolution bloom is bounded by memory, thermal/detail policy and measured
GPU headroom, so it is not a compulsory cost of the 4K output. The
adaptive target is 60 FPS for HD output and 30 FPS for larger output.

All 12 fitted actors retain their skeletal retarget and existing gameplay
contacts. Build 85 had 134,902 vertices across 48 cooked chunks. The live player
inspection revealed jagged openings, body/cloth gaps, trim and hair
triangles, a floating bib and wrist/torso intersection. Build 86
recooks all 48 chunks (109,903 vertices, 140,262 triangles), closes the
cloth return at the body boundary, removes coplanar trim and the
projected bib, simplifies scalp/groom triangles and uses contrasting
cloth. AEGIS wrist IK constrains ordinary locomotion only, not authored
contacts. Existing PBR maps remain unchanged.

Regional weather now uses the engine's `WeatherConsequenceState` to
couple the authored wetness curve to tire grip, longitudinal acceleration,
braking and lateral steering limits. Rain audio includes residual surface
wetness; reference replay and bungalow audio retain their prior behavior.
The existing fixed weather clock, atmospheric color, planar reflections
and world contacts remain authoritative. The new regression checks dry,
storm, post-rain and recovered conditions and compares wet/dry braking.

The new AEGIS ProductionForwardV2, screen-space effects, and dedicated
2x temporal path are not interchangeable with the custom district
renderer: full adoption needs compatible material/velocity/normal targets,
motion for the fitted cast, cascades, terrain and water, and physical
performance/visual comparisons. The game retains its validated native/
adaptive path rather than silently applying reflections or fog twice.

The exact corrected release candidate on 54cdec4 completed **624
tests, 35 skipped, zero failures**, including the new weather, dusk exposure
and bounded bloom tests. The physical M1 Max serial adaptive offscreen tests
both completed shop, cutting chai, car, marker, exit and reset via the
playable input mapper.

| Output / usual spatial input | Commands | GPU p50 / p95 / maximum |
| --- | ---: | ---: |
| 3840 × 2160 / 2560 × 1440 | 306 | 22.762 / 27.260 / 41.867 ms |
| 1920 × 1080 / 1280 × 720 | 306 | 15.159 / 17.217 / 19.220 ms |

The 4K GPU p95 meets 30 FPS budget; occasional samples still exceed it.
HD GPU p95 narrowly misses the 60 FPS target. Neither establishes physical
display cadence. The adaptive controller rejected optional bloom throughout
both routes; the separate physical GPU emitter test verified bloom spreads
highlights and fallback preserves HDR. The signed separate Build 85 app
passed the packaged renderer smoke and strict code signature verification.
Build 85 foreground playback was observed at Varsha Tea; actual WASD
movement reached Dev and the HUD changed. The defects observed there drove
the Build 86 repair. The first repaired full-cast resource-only suite again executed 624 tests,
35 skipped, zero failures. Final Build 86 (including the wrist correction)
executed **625 tests, 35 skipped, zero failures**. The regression compares
24 run phases on four fitted rigs to the uncorrected retargeted wrist
positions, asserts improved lateral clearance near the torso, and confirms
bone lengths are unchanged. Matching rendered run frames show the wrists
farther away from the torso; this is not a full mesh collision guarantee.

| Build 86 output | Commands | GPU p50 / p95 / maximum |
| --- | ---: | ---: |
| 3840 × 2160 adaptive | 306 | 22.320 / 26.404 / 41.548 ms |
| 1920 × 1080 adaptive | 306 | 14.906 / 17.156 / 20.039 ms |

Both route inputs passed on the physical M1 Max. The separate signed
1.4.72 (86) package contains all 48 byte-matched fitted meshes and the
unchanged manifest, passed strict signature and renderer smoke, and
has executable SHA-256
`ea36c2ff57e9e6e0d288d5d4a4d865b997e7df61eaa68083415907de8e830c4d`.
The signed 86 window rendered the regional spawn with all character
corrections and NPCs present. The user interacted with the window during
the final check; hands-on input was not continued over their session.
The full scripted route using the same compiled game did complete. No Mac
user work or original assets were removed. No VoiceOver or narration assessment is included, per owner
direction.

Close-up wardrobe and scene renders look more coherent, but skin detail,
hair, garment drape, architecture and vegetation still need authored
high-fidelity assets and physical calibration. This is not a claim of
AAA-grade photorealism or production qualification.

### Build 87: fitted hands, retained skin geometry and relaxed clothing

All twelve actor rigs retain the original 22 body joint indices and add
30 individually fitted digit joints (52 total). The exporter derives the
five digit chains per hand from connected source geometry, bounds influences
to four normalized lanes, retains more exposed face/hand topology, and
produces textured iris disks and 1024-pixel head/body PBR map families.
The garment fit relaxes adjacent cross-sections, reduces repetitive folds,
and retains the protected collar/cuff borders. The physical Metal renderer
admitted all twelve actors (131,912 vertices). The underlying source remains
artist-fitted and stylized: facial topology, individual skin detail, hair,
garment tailoring and realistic cloth motion require further authoring.
Finger motion is procedural, not captured, and calibrated seat/gesture
contacts are intentionally retained.

Physical Apple M1 Max verification: 627 tests, zero failures, 36 optional
checks skipped in the final full run; the separately enabled bounded
character suite passed all 8 tests including six rendered views. The
package is 1.4.73 (87), signed, and all 71 changed/new mesh, manifest and
texture files were byte-matched with source. Executable SHA-256:
`d7c8435d2dcf2e18ffad9751ed7115ac3d1c8de0ee7ddad6f798383309453a05`.

| Revision (same evening, other workloads running) | Adaptive output | GPU p50 / p95 / max |
| --- | --- | ---: |
| 86 (repeat baseline) | 3840 × 2160 | 29.717 / 52.174 / 72.848 ms |
| 87 | 3840 × 2160 | 46.764 / 66.485 / 82.026 ms |
| 86 (repeat baseline) | 1920 × 1080 | 20.204 / 33.121 / 45.890 ms |
| 87 | 1920 × 1080 | 23.031 / 35.213 / 61.623 ms |

Each measurement covers 306 command samples and completed the scripted
shop, chai, car, marker, exit and reset route. The repeat baseline also
misses the earlier recorded budget. These non-isolated offscreen samples
do not establish the cost of the upgrade alone; both revisions miss the
target 4K 30 FPS p95 threshold under this load, and build 87 needs a
controlled performance comparison before any production claim. A live
display playthrough is not represented by these offscreen route results.
VoiceOver and narration checks excluded per owner direction.

### Build 88: standard app launch correction

The 1.4.73 package opened the CLI's default bungalow when launched from
Finder, bypassing the regional adaptive rendering path. Build 88 adds a
native arm64 package launcher that supplies `--full-world` only on an
argument-free standard-app launch (explicit diagnostic arguments and
local home/character preview packages remain unchanged). The game product
and all 237 resource files are unchanged; the wrapper is tested for
argument-free, Finder legacy argument, engine revision, benchmark and
path-with-spaces forwarding. The signed standard app forwarded the
physical Metal smoke command, and both staging and installed launches
opened a window titled “Monsoon Republic · Varsha Quarter.” Remote
background capture did not show an actual displayed game frame; this is
not an on-display frame-rate qualification.

With other Monsoon windows closed, the installed build 87 regional
renderer (same game product and assets as 88) returned the following on
the M1 Max:

| Adaptive output | Commands | GPU p50 / p95 / max |
| --- | ---: | ---: |
| 1920 × 1080 | 306 | 15.755 / 18.135 / 21.947 ms |
| 3840 × 2160 | 306 | 23.434 / 27.243 / 41.634 ms |

Both completed the scripted tea shop, car, marker, exit and reset route.
4K p95 is within its 33.33 ms GPU budget; HD p95 is modestly above its
16.67 ms target. These timings do not establish end-to-end display FPS.

### Build 89: authored groom and anatomical complexion refinement

The previous importer sampled very few fine brow strands, and many fell
below the runtime 5 mm² triangle area constraint. The new source-groom
fit admits tapered, matte, surface-fitted eyebrows separately from the
scalp; more of the original tapered locks and scalp tessellation retain
directional variation. The cooked donor head UVs now carry deliberately
restrained, anatomically positioned lip/cheek/orbit/nose pigment and
roughness variation. No raw source material is published. This is a
procedural refinement of the existing two texture families, not a scan
or a qualification of photorealistic facial anatomy. Matched actual
game renders show the eyebrows, lip detail and hair silhouette more
clearly, while the underlying face geometry remains stylized.

All 12 actors, 60 mesh chunks, 152,277 vertices and 182,860 triangles
were admitted, preserving 52-joint skinning, garment coverage and
captured gait. All 627 final tests passed (36 optional checks skipped,
zero failures); separately enabled eight-test character QA rendered
all six views and passed with zero failures. Signed 1.4.75 build 89
byte-matches all 74 runtime cast and texture resources, with the
standard regional launcher and successful packaged Metal smoke.

Physical M1 Max repeated comparison, 306 commands per route:

| Adaptive output | Build 88 GPU p50 / p95 | Build 89 repeat p50 / p95 |
| --- | ---: | ---: |
| 1920 × 1080 | 15.670 / 17.320 ms | 15.735 / 17.677 ms |
| 3840 × 2160 | 22.673 / 26.104 ms | 22.934 / 26.664 ms |

Each route completed tea shop, chai, car, marker, exit and reset. An
initial 89 run under other concurrent workloads had p95 of 42.753 ms
at HD and 37.234 ms at 4K; following the 88 baseline the repeat was
stable. Repeated 4K is within its 33.33 ms GPU budget, while HD remains
slightly over the 16.67 ms p95 target. Offscreen GPU timings are not
on-display FPS. Owner-excluded VoiceOver and narration checks were not
run. The next visual gates remain individualized high-fidelity facial
anatomy/eyes/hair, architecture and street density, calibrated materials
and environmental lighting, foliage LOD and motion under the same
representative performance budget.

#### Enhanced-world qualification (build 89, 2026-12-25)

Do not turn on every existing landscape study flag merely to improve
appearance. On the M1 Max, the same 306-command playable route completed
under each setting, but none of the experimental world modes currently
meets the 4K adaptive p95 target:

| Mode | 4K adaptive p50 | p95 |
| --- | ---: | ---: |
| Normal region, build 89 repeat | 22.934 ms | 26.664 ms |
| `MR_REGIONAL_RELIEF=1 MR_REGION_CULLING=lod` | 28.986 ms | 37.929 ms |
| Relief + `MR_REGIONAL_DETAIL=1` | 33.934 ms | 41.043 ms |
| `MR_LANDSCAPE=1 MR_REGION_CULLING=lod` | 165.530 ms | 218.250 ms |

The matched native 960×540 offscreen render-pass profile, deliberately
without adaptive scaling, puts the slowdown in the enhanced path rather
than output pixel count alone:

| Pass and counter | Ordinary p95 | Landscape p95 |
| --- | ---: | ---: |
| Full GPU command | 16.610 ms | 161.612 ms |
| Sun shadow vertex | 2.929 ms | 10.820 ms |
| Contact depth vertex | 5.041 ms | 16.598 ms |
| Contact occlusion fragment | 2.879 ms | 47.914 ms |
| Road reflection fragment (130 wet commands) | 3.035 ms | 48.570 ms |
| HDR scene fragment | 8.105 ms | 81.428 ms |

Counter maxima/p95 values are not additive GPU budgets. Both run
sequentially on the actual M1 Max while other owner work remains active.
Both completed the same route. These values do not qualify native
display pacing.

Next implementation gate: evaluate the existing ordinary rigid world
color/depth pipelines and fixed-finish material specialization in the
landscape path behind an independent diagnostic flag. The current
initializer explicitly excludes landscape from those proven fast paths.
Preserve the existing rigid-finish allowlist, regional foliage warp,
market-specific pipeline and fallback; do not force the ordinary shader
constant on the landscape path or alter terrain/collision to gain speed.
Compare matched images with individual variant, rigid-color and
rigid-depth switches; repeat the pass profile. Then bound screen-space
contact and reflection sampling by rendered coverage, and qualify all
seven-region route views, wet/dry scenes, 1080p and 4K adaptive play.
Do not change the default until the matched visual and performance
criteria pass. No heavy Swift rebuild was started during this measurement
because of the user's storage reserve.

#### World detailing candidate (2026-12-26; not release-qualified)

The isolated world pass pins AEGIS `36cb28ca822400e106679a5cf9677368a8db17da`
with Jolt unchanged. The resolved package, checked-out engine and runtime
`--engine-revision` agree. The 12 shipped actors are unchanged; the separate
unapproved fitted hero is not part of this candidate.

The ordinary route now carries grade-matched road-edge paint and road-verge
scrub placed by AEGIS `ProgressiveScatter2D`. Root positions remain outside
the shoulder, waterways, mapped footways and building footprints, without
adding solid collision geometry. Upper residential return windows now have
solid drip hoods, sills, mullions and selected blinds; sealed side panes use
the existing apartment interior data. Ordinary exposed masonry has filtered
rain deposits, with the detail removed under constrained adaptive quality.
The return-pane marker avoids reflecting the wrong central avenue on outer
lanes, and distant/subpixel panes blend towards a cheap Fresnel finish.

Matched actual 960×540 game renders of the first and second iterations show
room and curtain detail instead of uniform sky-colored side glazing, and
small rooted plants beside the highway. They still show stylized architecture
and sparse distant terrain. These are art refinements, not evidence of
photorealism or a production-grade world. The third (reflection optimization)
shader passed syntax checks for ordinary and landscape configurations, but
requires the same camera and physical performance retest.

On the M1 Max the preceding visual iteration completed all 306 samples of
the same offscreen adaptive shop, tea, car, marker, exit and reset route:

| Output | GPU p50 | GPU p95 | GPU max |
| --- | ---: | ---: | ---: |
| 1920 × 1080 | 16.040 ms | 19.158 ms | 21.906 ms |
| 3840 × 2160 | 24.339 ms | 29.612 ms | 44.414 ms |

The 4K adaptive route (including spatial reconstruction) stays within the
33.33 ms GPU p95 budget; HD exceeds the 16.67 ms stretch target. These are
not on-display frame pacing results. The final optimized candidate completed
12 targeted tests with zero failures and a separate 42-test CPU-only regional
regression selection (37 passed, 5 optional skips, no failures). The latter
selection does not cover a physical 4K run or publication readiness. The final
optimization is awaiting a free GPU window while an unrelated local model
training task uses the device; do not deploy or install before comparison.

#### Integrated interim hero and world witness (2026-12-26)

The current candidate advances the earlier world-only revision to AEGIS
`8daac24ff81f8f5d67a0d2fa2da02358b4005397`, preserving the Jolt pin.
The resolved dependency, engine checkout and executable revision agree.
The owner-approved interim higher-detail Kavya pack remains independently
opt-in with `MR_KAVYA_HIGH_FIDELITY=1`; the other 11 actors remain unchanged.
This is cooked game data only, not the latest private Blender wardrobe study.

The exact candidate built successfully and executed 19 selected regression
tests: 18 passed, one explicit visual-only check skipped, zero failures.
Running the visual-only cast and world checks with the hero enabled then
passed both and produced nine real in-engine views (idle, walk, run, crouch,
pedestrian, seated NPC, dry/wet exterior windows and wet roadside). The
renderer admitted all 12 actors and 179,991 vertices, with no rejection.
Inspection confirms the hero and facade details are present; clothing fit,
skin, hair and the sparse region remain below photorealistic quality.

The same enabled candidate completed 306 offscreen route commands at both
output sizes on an actual M1 Max:

| Adaptive output | GPU p50 | GPU p95 | GPU max |
| --- | ---: | ---: | ---: |
| 1920 × 1080 | 16.357 ms | 19.201 ms | 22.115 ms |
| 3840 × 2160 | 23.510 ms | 27.657 ms | 39.895 ms |

Both routes completed shop, chai, car, marker, exit and reset. The 4K GPU
p95 meets 33.33 ms, while HD falls short of the 60 FPS stretch target.
These are offscreen measurements with adaptive resolution, not physical
display pacing or a release qualification. Keep the current installed
application and default hero unchanged until the standard launcher,
full regression suite, and presentation/package tests qualify promotion.
