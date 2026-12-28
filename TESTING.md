# Testing

For the Varsha Motion app, use the [playable route and capture checks](#varsha-quarter-acceptance).
The bootstrap smoke, doorway camera matrix and material fixtures below exercise the historical AEGIS street renderer.

Run `swift test` for the bundled district, walk-to-drive route, doorway collisions, and objective order and replay. Run `swift run -c release monsoon-republic --smoke` to render it offscreen on physical Apple Silicon. Run `swift run -c release monsoon-republic` to exercise the visible native window, movement, vehicle entry and exit, goal feedback, and restart.

To save the same three offscreen smoke views for review, run
`swift run -c release monsoon-republic --smoke --output-dir /absolute/path/to/new-directory`.
The final directory must not already exist and its parent must exist. The command creates it and writes
`street.png`, `doorway.png`, and `room.png` at 256 × 144; it refuses existing directories and files.
A failed run can leave the newly created directory or partial output behind. Normal `--smoke` writes no files.
These views are not a substitute for the native route acceptance check.

For the AEGIS `8d216048853ccdd297a8070e0a325c8c10375a82` pin review, the existing
street, doorway and room PNGs matched the `6e96a1b1a6e224283094fe14ccb9e518cd60a4eb`
baseline byte for byte on the same M1 Max at 256 × 144. The candidate also passed the
existing doorway and camera-matrix diagnostics; the deeper objective route reported
213 blocked-but-visible samples and no hidden or missing frames. These are fixed
scripted views and proxy samples, not proof of native control, camera feel, complete
silhouette visibility, or driver animation.

For the `84b63a63d98665c72b82a415a666f6e8148b9549` importer review, an isolated
synthetic two-material panel temporarily replaced the decorative mesh in the existing
fixed district renderer. At 1024 × 576, changing its embedded base-color, green
roughness, or tangent-space normal map separately changed 9,144 pixels on the targeted
panel and none elsewhere; maximum encoded-channel changes were 66, 9 and 51 respectively.
The matched normal-mapped glTF and GLB produced byte-identical packs and PNGs, and a
missing authored tangent was rejected. This was a diagnostic fixture, not an authored
game prop. The ordinary street, doorway and room smoke PNGs matched the `8d21604`
baseline byte for byte; the deeper camera route retained 213 blocked-visible samples
and no hidden or missing frames. These checks do not establish native feel or realism.

The original awning mesh and its texture are generated together. Run
`python3 Scripts/build-awning-texture.py --check` to verify both files. Its front rail and wall braces
extend the camera-only bounds down to 2.04 m; they are not walking colliders. Recheck the doorway
and camera matrix after changes. The district remains an art and gameplay prototype.

The original route decoration is built offline with `python3 Scripts/build-route-decoration.py`.
Run it with `--check`, and run `python3 Scripts/test-build-route-decoration.py`, to verify its generated
textured and untextured meshes and its rejection of unsupported source channels. The planter and
doorway trim are decorative, with no walking or driving collider. The jambs and header sit outside
the opening and the thin sill is below foot level. The separate awning remains the camera-only
occluder; inspect the threshold from both sides after changing the trim.

## Doorway camera diagnostic

Run `swift run -c release monsoon-republic --doorway-qa` on the M1 Max to render the existing
entry and exit route offscreen, one frame per fixed 1/60-second simulation step. It reports the maximum
normalized mean absolute RGB difference between adjacent frames for each walking phase. A value above
0.10 is marked `INVESTIGATE`; this is a review heuristic, not a camera-distance measurement or a pass/fail
gate. A no-flag result does not prove the camera is smooth or the player is visible. The script exercises
and excludes a deliberate vehicle transition and reset from the comparisons. It uses the same camera
continuity settings as the native game, reports blocked frames and fails on rejected camera views.

To inspect the worst pairs, append `--output-dir /private/path/to/new-directory`. The parent must exist
and the final directory must not exist; the four PNGs stay local. Compare the entry and exit pairs, and
keep the commit, engine pin and console output with any private review. Scene or lighting changes can also
raise the score. The diagnostic does not replace an interactive camera and player-visibility check.

## Camera movement matrix

Run `swift run -c release monsoon-republic --camera-matrix` for five offscreen routes: off-center
entry at each side, a pause and reversal in the doorway, and two turn-and-exit routes. The original
`turnExit` preserves its shallow pivot as a comparison; `turnExitObjective` walks farther inside and
requires the actual objective to advance before turning. Each scenario continues to car entry, driving
and reset. The new route reports the objective stage at the pivot, vehicle and reset and fails on a
rejected frame or hidden proxy samples; the original four remain non-gating. The report counts blocked
states and gives the largest adjacent-frame RGB difference outside deliberate cuts. A blocked-but-visible
result and a low image-difference score do not establish smooth motion or full silhouette visibility.

Append `--output-dir /private/path/to/new-directory` to save selected and first hidden frames locally;
the parent must exist and the output directory must be new. The original `--doorway-qa` remains the
centered baseline. Both paths drive simulation controls, not native keyboard events. The renderer does
not expose eye positions through its public API; verify camera motion and framing in a hands-on playtest.
The report also groups blocked samples by phase with first/last steps and player positions; those endpoints
are not necessarily a continuous span. AEGIS does not expose which candidate or obstacle caused a hold.

For the ordinary matrix (without `--trace` or `--coverage`), an output directory contains
`route-frames.json` alongside the selected PNGs. The sidecar includes the layout's player start, vehicle
start, doorway center and goal. Each entry names its PNG and records route, phase and step, sequence index,
objective stage, player and vehicle positions and headings, driving state, vehicle speed, goal state,
and whether the sample is a reset or vehicle transition. Coordinates are world x/z in metres and headings
are radians (zero faces −z); use the vehicle pose while driving. The index starts at zero for each route
and counts observed scripted snapshots, including the initial state and reset,
so it is **not** a presentation timestamp. The 1/60-second step value describes the scripted simulation,
not a measured frame interval. Trace and coverage exports retain their existing output without a sidecar.
The sidecar and PNGs are written only into the newly created private output directory and are never overwritten; a failed run may leave
partial output. These markers help compare the scripted route with playtest notes, but do not synchronize
the separate native presentation capture or prove interactive behavior.

At game `5951d8a` / AEGIS `8d21604` on M1 Max, `turnExitObjective` reported 213 blocked-visible samples:
61 at pivot steps 30–90, 96 during exit (first/last steps 1/205), 45 at turnBack steps 1–45 and 11
at approach steps 1–11. In private temporary counterfactuals, replaying the same simulation snapshots
with a renderer layout containing only the original room walls also reported 213, with matching phase
counts and first/last steps; a renderer layout with
no buildings/walls reported zero. The renderer layouts also remove building art, so neither is a valid
visual or gameplay configuration. With all walls retained but the awning camera volume omitted, the count
was 241. These results implicate the room-wall constraint set, but cannot identify a particular wall,
rejected candidate or framing constraint; they do not establish that holding is wrong. Keep the approved
layout and awning volume, and judge the actual held view and movement in the native route playtest.

For the bounded engine rejection trace on the unchanged objective route, choose a new private log path
and a new private output directory, then run from the repository root:

```sh
( set -C; swift run --force-resolved-versions -c release monsoon-republic \
  --camera-matrix --trace --output-dir /private/new-frames > /private/new-trace.log )
```

The parents must already exist; the directory and log must not. `--trace` is opt-in and does not change
the normal game or default matrix settings. The report lists the ordered wall bounds, each held eye and
final target, visible-proxy status, and up to 16 rejections per solve with any omissions. It
saves the last held image as `turnExitObjective-last-held.png`. Rejections belong to attempted candidates;
several can occur in the same held frame, and a reported obstacle is not necessarily the sole cause.
Wall indices are positions in this particular ordered layout, not persistent asset identifiers. Keep
logs and images private.

On game `7f8da03` with this diagnostic and AEGIS `a9dc82802b89e5e7755787c25b64666c18fe1132`, the objective route
reported 213 visible holds and no omitted rejections. All 213 had at least one candidate rejected for
an outside-frustum proxy sample; 70 had an anchor-line rejection, 60 an eye-clearance rejection and 41
a proxy-line rejection. These counts overlap. The first recorded rejection was outside-frustum in 177
holds and eye-clearance in 36; ordering is solver order, not a ranking of root causes. Rejections mentioned
wall 4 (the lower-z street-facing doorway segment) in 33 holds, wall 5 (upper-z segment) in 66, wall 8
(the high-z end wall) in 45, and camera-only awning volume 0 in 51, again with overlaps. The last hold
was approach step 11, with eye approximately `(-4.290, 1.506, 8.320)` and target `(-0.712, 1.436, 0.617)`;
its sampled proxy was visible. A trace-on/off comparison matched all 53 selected PNGs byte for byte.
These scripted checks do not establish full silhouette visibility, camera feel or native input behavior.

### Objective-route proxy coverage

For a small fixed held/tracking sample matrix on the deeper objective route, choose a new private output
directory and run:

```sh
swift run --force-resolved-versions -c release monsoon-republic \
  --camera-matrix --coverage --output-dir /private/new-coverage-frames
```

The parent must exist; the final directory must be new. This opt-in runs only `turnExitObjective` and
uses the renderer's completed, unjittered view-projection matrix from its motion diagnostic. It reports
17 fixed samples, their camera status, the screen-space rectangle of the eight full-body proxy corners,
projected height in pixels, the clipped rectangle as a percentage of the frame, and the minimum border
margin normalized to the corresponding frame dimension. A negative margin means the rectangle crosses
an edge. A corner outside the near/far depth range or invalid coordinates yields an unavailable projection.
It also saves the sampled frames, alongside the existing selected route frames.

The rectangle is a conservative framing proxy: its area includes background and potentially occluded
pixels. It is **not** a silhouette mask, a measurement of visible player pixels, or a contrast test. Inspect
the matching PNGs and verify controls and camera feel in a native playtest. The diagnostic adds a GPU
motion pass, so do not use it for frame-pacing claims. Keep images and output private.

On game `7c14c5c` with this diagnostic and AEGIS `a9dc828` at 512 × 288 on M1 Max, the 17 samples
included tracking and blocked-visible views. The proxy's smallest sampled margin was 0.0276% of width
(about 0.14 pixels) at tracking exit step 150; blocked pivot step 90 was 0.1965% (about 1.01 pixels),
and blocked turnBack step 1 was 0.1187% (about 0.61 pixels). At blocked approach step 11 the bottom
margin was 1.0379% of height (about 2.99 pixels). These are framing risks for the conservative proxy,
not observed pixel clipping. In the inspected pivot 29/90, exit 80/150, turnBack 1 and approach 11
frames the prototype player's head and feet were visible, though the pivot's player blends into the
similarly colored room. The motion diagnostic and ordinary camera control produced byte-identical
pixels for 16 shared selected frames; the ordinary smoke's three PNGs also matched the baseline.

### Renderer comparison views

For a private before/after comparison, run the same matrix command on each exact game/engine revision,
using a different fresh output directory each time. Use these fixed route steps (world coordinates are metres;
eye and target below are the recorded baseline at AEGIS `6e96a1b1a6e224283094fe14ccb9e518cd60a4eb`):

| Image | View | Baseline eye `(x, y, z)` | Baseline target `(x, y, z)` |
| --- | --- | --- | --- |
| `turnExit-reset-0.png` | Exterior street | `(-1, 2.75, 11.7)` | `(-1, 1.53, 1)` |
| `turnExit-entry-200.png` | Doorway and lit room | `(5.299929, 1.50645, 7.026497)` | `(15.999834, 1.53, 7.071474)` |
| `turnExit-pivot-90.png` | Interior pivot | `(6.425035, 1.50645, 8.47141)` | `(7.879345, 1.238809, 6.093426)` |
| `turnExit-vehicle-1.png` | Car and street materials | `(-1, 3.7, 9)` | `(-1, 1.45, -4)` |

All four use 512 × 288 BGRA sRGB, the same district, awning, point light and fixed-step camera route.
The current path renders directly to the sRGB target; it has no user exposure control. Keep dimensions,
lighting and exposure/tone-map settings matched where available, and record any changes. The screenshots
are scripted poses, not a locked camera API: a camera implementation change may alter eye or target even
at the same route step, so verify camera equivalence before attributing differences to materials or lighting.
Compare awning texture, surface detail, highlights, shadows, interior light and color clipping; keep images
and logs private. This small target is a regression reference, not a photorealism or display-cadence test.
For comparable timing context, run `--benchmark-offscreen 512 288` at both revisions using the protocol below.

### Private plaster asset

The original worn-plaster source maps, channel conventions and repeatable tile preview are documented in
`Art/Materials/worn-exterior-plaster/README.md`. Run `python3 Scripts/test-plaster-material.py` and
`python3 Scripts/build-plaster-material.py --check` to verify their channels, PNG metadata and generation.
The bootstrap fixture uses its historical wall. Varsha Quarter uses both packaged maps on building 4’s exterior.

### Close material reference shots

For a closer private comparison, run from the repository root with a new output directory:

```sh
swift run --force-resolved-versions -c release monsoon-republic --material-qa --output-dir /private/path/new-material-shots
```

The parent must exist; the final directory must be new. The two 1024 × 576 sRGB PNGs use the same
existing district, geometry, awning, sun and room light. `car-highlight.png` places a parked car and
player in fixed diagnostic poses to show the legacy sun highlight across the body; `wall-grain.png` looks
closely at a street-facing wall. These are synthetic stationary snapshots, not the playable route. They
use the legacy follow view without continuity, reset separately for each shot. There is no arbitrary locked
camera API: check that geometry, camera framing and exposure/tone mapping match before comparing revisions.
Keep the original 512 × 288 matrix views as additional controls.

Inspect the car body for highlight shape, rolloff and clipped channels, and the wall for retained grain,
contrast and clipping. In the current pinned baseline the car hood has a visible light-to-dark gradient;
its upper-left corner is sky and upper-right contains a building. In the wall shot, the upper-left shows
facade/windows, the upper-right sky, and the lower edge road. Check those corners for framing changes
before interpreting material differences. Keep captures private; these images do not establish realism,
interactive camera behavior or presentation cadence.

### Shadow image comparison

After collecting both captures with the same camera, materials, exposure, lighting and resolution, compare
the unshadowed and shadowed `car-highlight.png` and `turnExit-entry-200.png` images. Run once for the
hard-shadow baseline and again for the filtered candidate, then compare the reports:

```sh
swift Scripts/compare-shadow-qa.swift /private/off/car-highlight.png /private/on/car-highlight.png /private/off/turnExit-entry-200.png /private/on/turnExit-entry-200.png
```

Coordinates use a top-left origin and half-open ranges. The tool requires the existing 1024 × 576 car
and 512 × 288 doorway images. It reports weighted sRGB-encoded brightness (0–255, not physical luminance):

- Tire-adjacent road: `x=300..<360, y=470..<495`; compare darkening to check whether contact-region shadow remains.
- Door wall: lit `x=100..<115, y=125..<160` and shadow `x=155..<175, y=125..<160`;
  contrast is `(lit − shadow) / lit`. Compare both brightness and contrast to catch washout.
- Left cast edge: `x=110..<184, y=85..<190`; for each row, the tool compares against the unshadowed
  reference and requires an inside-to-outside darkening difference of at least 8/255. It reports detected
  rows, mean 10–90% transition width, maximum one-row horizontal step, and longest vertical plateau.

An absent or displaced shadow can yield zero detected rows; it is not a smoothness improvement. Partial
coverage, wall texture, moving geometry, exposure changes or a different camera can also invalidate the
edge proxy. Width and step values are pixel-space heuristics, not pass/fail thresholds or proof of physical
contact. Compare the images and check that the shadow remains visible before calling an edge smoother.
For each lighting or material configuration use its own matching unshadowed reference. Run
`swift Scripts/compare-shadow-qa.swift --self-test` to check the absent, hard and softened synthetic edges.
Keep inputs and results private; this check does not measure motion or presentation cadence.

## Varsha pin comparison

Use the same game revision, route code, local asset configuration and machine for both runs.
Change only the reviewed engine pin, lockfile and required compatibility edits.
Before changing the pin, run the commands below with fresh output directories.
Repeat on the candidate using different directories and compare each pair with
`diff -qr`. Record both revisions, any game changes and the hardware with the results.
If the renderer intentionally changes, inspect and explain differences before accepting a new reference.

```sh
swift test -j 2 --force-resolved-versions
swift build -c release -j 2 --force-resolved-versions
.build/release/monsoon-republic --smoke --output-dir smoke-before
.build/release/monsoon-republic --varsha-quarter-250m --output-dir varsha-before
```

Without an output directory the Varsha command opens the playable neighbourhood.
With one it runs the same fixture offscreen through the input mapper and quarter renderer.
The replay enters the shop, pauses and finishes pouring tea, enters the car,
drives to the marker, exits and restarts. Require the objective sequence
`visitRoom → driveToMarker → complete → visitRoom` and eight 1024 × 576 images
named shop-oblique, threshold, pour, chai-ready, seated, drive, exit and restart.
The three bootstrap smoke images exercise a separate renderer. Existing directories
must be refused without overwriting files. Retry in a new directory.
These checks do not measure window presentation, input latency or frame pacing.

### Resuming a Varsha capture

From a clean, trusted checkout run
`python3 Scripts/check-varsha-package.py NEW_EXTERNAL_DIRECTORY > EXTERNAL_RECEIPT.json`.
Both paths must be outside the checkout. This builds the standard package and
checks its pin and resources. Four separate offscreen processes exercise the
eight named 1024 × 576 views, exact repeat, damaged newest bookmark fallback
to chai-ready, and intact exit resume. Each process has 120 seconds. Each PNG
is capped at 8 MiB. The two complete runs must have the same saved position
bits and objective stages. Every repeated and resumed PNG must match its
corresponding original byte for byte. Keep the output private. No frame is
an approved visual baseline until reviewed.

For a live review use the same package with a disposable profile and record
the actual display and drawable. Check keyboard and controller movement,
camera and doorway collision, legible prompts, the tea interaction, vehicle
entry and exit, goal, focus loss and return, and reset. Check the weather
transition and inspect motion and lighting against reviewed views. Record
input devices and failures separately. The offscreen run cannot verify
those live controls, frame pacing or a physical performance tier.

Append `--save-replay` to the Varsha output command to store bookmarks at
the finished tea and after leaving the vehicle. The capture folder is
created exclusively. Resume with a different, new output folder.

```sh
.build/release/monsoon-republic --varsha-quarter-250m --output-dir original --save-replay
.build/release/monsoon-republic --varsha-quarter-250m --output-dir continued --resume-replay original
MR_REPEAT_VARSHA=1 swift test -j 2 --filter VarshaCaptureTests
```

This is input replay for the fixed capture route. The prefix runs again
without drawing. Capture resumes at the saved point only if the exact
player coordinates and objective agree. A damaged newest generation can
fall back to the older checksum-valid bookmark. A valid checksum with the
wrong schema or a divergent state fails closed. A bookmark is saved before
its frame, so a failed export may be retried starting with that frame.
Only the store generations are transactional. Player saves are untouched.

The default 16 MiB allowance is for the estimated offscreen targets and
readback. It excludes the rest of the renderer. The repeated test uses a
5 MiB injected limit to exercise 640 × 360 before returning to 1024 × 576.
Neither size constitutes display or hardware tier qualification.

### Reviewing fixture lighting

The renderer and material probes use `QuarterShader.makeLibrary` to compile
the shipped Quarter shader with AEGIS `SurfaceShaderLibrary`. Keep fixture
placement, emitter colour, scene masks and art direction here. Keep BRDF
evaluation, angular broadening and sampling of finite emitters in AEGIS.
Update the remote dependency revision and lock together before testing.

Use the Varsha command above. Compare the shelf backsplash at the threshold
and counter, the metal urn and the floor under the pendant. A continuous
diffuser should not break into bright dots on the tiles. Inspect exterior
views too, since the shared library uses strict floating-point semantics
throughout the shader. Run the same candidate twice in fresh directories and
check all eight images for repeatability. A passing still-image comparison
cannot establish smooth motion or physical presentation.

## Varsha Quarter acceptance

Use `--benchmark-offscreen 3840 2160 --profile-render-passes` to identify costly parts of the
scripted route on a Metal device that supports stage boundary timestamps. The optional profile
reports vertex and fragment distributions and sample counts for the sun shadow, contact depth,
contact occlusion, HDR scene and SDR resolve. It also reports the mirrored pass for wet frames
with projected road coverage. Run the same command without the flag to measure the uninstrumented command
distribution. Metal stages can overlap, so their percentiles cannot be added to estimate frame
time. These runs are serial offscreen and exclude real display presentation.

Use `--compare-spatial-4k` to pair native 4K against 1440p reconstructed to 4K by HDR MetalFX.
Both paths use the same simulation state, camera and SDR resolve for each timed pair.
The command warms both paths and alternates their order. It requires a compatible GPU and
reports separate GPU distributions. The two target sets are resident during the run.
Add `--output-dir NEW_DIRECTORY` to export eight full-resolution image pairs after timing,
including rain, an evening doorway, interior and driving views. This mode saves local files
only and does not change the game's display path.

The packaged executable is `Monsoon Republic.app/Contents/MacOS/monsoon-republic`. Run
`--district-frames --output-dir NEW_DIRECTORY` for 257 PNGs at 1024 × 576. The scripted
keys and mouse deltas flow through the playable simulation. The native window and image
export use the same actor deformation, shadows, materials, camera and HDR resolve.
The native objective and controls panel is an AppKit overlay and appears only in the window.

Compare the `walk-side-*`, `run-side-*` and `sprint-side-*` images for shoe spacing,
heel contact, ankle roll and knee bend. Check `crouch-side-swing`, `squat`, `jump` and
`landing-compression` for toe clearance and knee compression. The side views sample
controlled phases on copies of the playable state.

For repeatable motion sequences, use `--locomotion-frames --output-dir NEW_DIRECTORY`.
The 240 `motion-*` PNGs represent eight seconds at 30 frames per second. Read them in order
to see idle, walk, run, sprint, braking, crouch-walk, jump and landing. The separate
`turn-walk-*`, `turn-run-*` and `turn-sprint-*` sequences each contain 105 frames at the
same rate. Each starts on the same dry stretch and follows the same inputs: move forward,
turn 90 degrees, reverse direction, then release. Compare each sequence across builds to
inspect foot contact and body orientation during turns and stops. The command reports
median and p95 elapsed renderer encoding and GPU command time for those 315 frames. Encode
timing excludes the command completion wait and PNG writing. These serial offscreen times
do not measure native window presentation cadence.

The 150 `look-*` frames add a five-second front three-quarter view. The scripted player
moves the mouse left and right, looks up and down, walks, and turns. The observation angle
is fixed after each simulation step, so compare head, shoulders, back and hands across builds.
Watch the first sideways glance and its reversal frame by frame. The face should
turn first, followed by the lower neck and then the shoulders. At a sustained
side look the shoulders should settle. The neck should tip slightly toward the
look, with the eyes staying closer to level. Check both sides for a smooth
reversal, then look straight ahead and watch the shoulders settle back to
centre. The `turn-*` sequences exercise this response at each pace.

In the `turn-walk`, `turn-run` and `turn-sprint` sequences, watch the face as
the player changes direction with the camera held steady. It should lead the
torso into the turn, then face along the new path. In live play, turn the
camera with the mouse or Q/X while holding a lateral movement key. Kavya
should glance away and keep that bearing until the next movement direction.
`swift test --filter TravelLookTests` covers that input order, walking along
a blocked counter edge, and full reversals in both Varsha and Kesar.

For a close view of the hands, run `--hand-motion-frames --output-dir NEW_DIRECTORY`.
The ordinary movement controls take Kavya through a walk, run and sprint. After
each pace settles, two hip-height cameras track the same two seconds from the
left and right. The 60 `hand-PACE-SIDE-*` frames per view play at 30 fps. Check
the fingers at the front and back of the swing and as each hand passes the hip.

To check hand clearance against the outfit, run `swift test --filter HandFitCaptureTests`
with `HAND_FIT_MANIFEST` set to a fresh JSON file path. Open the approved V14 workbench
in background Blender with auto-execution disabled and run
`--python-exit-code 1 --python Scripts/check-gait-hand-clearance.py -- MANIFEST.json`.
Use the path written by the test. The check compares each hand's sampled triangles
against the garment, the other non-adjacent skin faces and one another through
stride blends, turns, curbs and a regional road grade. Neighbouring faces at a
shared mesh corner are excluded from the skin intersection count.
The manifest includes every 60 Hz step of the three steady gaits in the hand-camera study.
It samples discrete poses. It also reports hand-vertex distances for close approaches.

Compare the `curb-up-root-height` and `curb-up-fitted` images, then the corresponding
`curb-down-*` pair. Each pair uses the same camera, stride phase and lighting. In live play,
walk from the road toward Varsha Tea and back across both slopes. Check the raised shoe,
forward knee bend and pant cuff from the side. The fit queries the existing curb height at
each heel and toe. It applies to Kavya before the opaque, shadow and depth draws.

The separate neighbor walk starts at the same spawn. It uses W, mouse yaw and E to meet Mei,
Amara and Dev on the east pavement, then crosses to Ritu near City Tickets. Read the four local
clock times and replies on stdout. Compare `neighbor-ritu`, `neighbor-ritu-space` and
`neighbor-ritu-recovered` while moving in, staying close, and backing away. The recovery check requires Ritu to resume and cover another 0.85 m on her own route. For a hands-on check, simply pass first,
then sprint up and stop two metres away. Neither action should trigger a request for space.
Approach in view and press E when the name appears. A single brush and repeated crowding
should produce different responses. Inspect the reply and the name prompt in the native HUD.

Inspect the paired daylight/evening threshold, pour, drive and tea-display frames. The additional pedestrian route crosses both public thresholds, passes the parked auto and van, and returns through the ticket office door. Compare idle, street-shower and after-shower at a fixed pose for precipitation and retained road sheen. Inspect sheltered-counter for rain leakage. Compare idle and idle-wide at spawn. Inspect the optional door-side study and the normal entry and exit separately. Inspect the front and close views of Kavya, alternating walking phases, sprint, threshold,
crouch and car transfer. Inspect the stationary front-quarter and rear-quarter car views for lamp, seal and panel continuity, and compare the oblique storefront view at the threshold. Check the coast, brake and reverse samples for the rear lamps and parked grip. Compare the front and rear tires with the road in the parked
side view. Check end walls and street openings at the intersection. The straight intersection
sample branches from the completed drive before the parking turn.

For wet-road reflections, compare the feet, car, poles and shop doorway in `street-shower`
and `after-shower` against the dry `idle` view. The main road and its paint sample the
mirrored HDR scene through patches of surface water. During play, turn across the street
and drive north through the rain to check alignment, road edges and receding detail.
The Swift Metal readback test compares the bounded pass against a full-frame capture in
two viewport sizes and checks that the capture stops after the road dries.

At spawn, compare dry asphalt next to Kavya's boots and below the hatchback against
the wet views. Look for individual stones at close range, stable road detail as you
walk, and a smoother highlight in pooled water. The dry spawn readback also checks
that an area clear of paint and shadows retains visible texture contrast. The
[material notes](Art/Materials/asphalt-04/README.md) identify the four-metre scan,
its license and the source files needed to reproduce both packaged textures.

At the tea counter and in the threshold views, look for local shading under the urn, cabinets,
table legs and shoes. The game applies screen-space contact occlusion to diffuse ambient
light in the main opaque scene. It masks the effect at depth discontinuities when sampling
the smaller contact texture.

`--benchmark-offscreen 1280 720` and `--benchmark-offscreen 3840 2160` serialize Metal
commands on the V14-06 through-route without stopping to greet Dev. They sample at named checkpoints and every twelfth fixed step of the main route. The output
gives GPU median, p95 and maximum for sampled commands including the first render. Compare
the same build, dimensions and route. Older 463-frame bootstrap benchmarks use a different
scene and sampling schedule.

### Hands-on acceptance

1. Open the app and click the street. Move the mouse without dragging, scroll closer and farther,
   and turn the camera roughly 90°. W/S should follow the new view, A/D should strafe, and W+D
   should cover the same distance per second as W. Arrows mirror WASD. Hold Option to run,
   Shift to sprint, and C or Control to crouch. Jump with Space and check the grounded
   recovery, then hold Z to squat. Check that a held Space does not repeat and walking resumes
   after Z is released. Check foot contact, turning and pace transitions at ordinary camera distance.
2. Cross to the teal awning and walk through the Varsha Tea opening. Read the objective before
   and after the threshold. Watch Dev rise and walk from his stool. Press E when the greeting
   appears, pass him, and check that he returns and sits. Inspect dev-seated, dev-rising, both
   dev-walk frames, dev-welcome and dev-sitting from the ordinary follow camera. Approach the tall workbench along its centre while crouched. Release
   crouch underneath it, then walk clear and check standing clearance.
   At the copper urn, stand facing the counter and hold F. Release midway and verify the stream stops
   while the glass keeps its level. Hold F again to finish. Hold and release G for the optional
   waist-up view. Compare the normal pour, counter-study and chai-ready captures for hand contact,
   garment stretch and a level glass. The driving objective also accepts a visit without pouring.
3. Return to the hatch, try E from too far away, then approach the rear or right-hand door and
   press E. Watch Kavya approach the closed door. Compare `driver-latch` to `latch-release`
   for right-hand contact during the first few degrees of opening. The optional replay image
   `driver-latch-study` observes the same instant from the front quarter. Inspect `enter` and
   `seated` for release, seat alignment and the handoff to the chase view. Pan during boarding
   and check that your input carries through. Re-press W to pull away, steer in each
   direction, release to coast, and hold S to brake through zero into reverse. E at speed should
   keep the driver seated. Drive north across the marked goal, stop and press E with space on the
   driver's side. Re-enter, then use R to check spawn, objective and held keys.
4. Release capture with Escape and click to reacquire. Switch away while holding W, release
   the key there, and switch back. Check that movement resumes only on fresh input.

To record display intervals, invoke the executable with `--record-presentation NEW_FILE`
before starting a manual playtest. Close the window normally to save. The shared AEGIS recorder
retains up to 10,000 submissions and writes intervals between adjacent valid presentations,
excluding the interval across each focus pause. Keep the console summary with the interval
file. It reports drawable dimensions, missing or invalid callbacks, pause boundaries,
submissions beyond the limit, sampled process footprint and Metal allocation, and thermal state.
The two memory readings can overlap. Short peaks between samples may be missed. Missing
callbacks and a size change limit interpretation, and an empty file has no cadence evidence.

#### One-minute Dev greeting on the installed game

Start on foot at spawn in the default shoulder view. Leave the mouse, scroll and V alone for the greeting.

1. **0–15 s.** Hold W toward Varsha Tea’s open doorway under the teal awning. When Dev starts to rise from the stool, back up about a metre with S. Take a short step toward him with W and stop on the pavement just outside the opening.
2. **15–25 s.** Wait for **E · Greet Dev**. Tap E once. Look for Dev’s raised hand and head turn above the canvas apron, the copper-urn reply in the HUD, and any moment when Kavya obscures his face.
3. **25–40 s.** Walk inside. Check the objective changes to the drive task. Face the copper urn, stand close and hold F for chai.
4. **40–60 s.** Return through the same doorway, approach the hatchback’s driver door, then press E when the enter prompt appears. Check the greeting prompt has given way to the car action and the chase view settles. The full replay continues to the marker, exits and resets.

A hands-on check needs a coordinated minute on an unlocked desktop with the game in front. The AppKit HUD, mouse capture and keyboard focus require that session. To include live intervals, launch with the existing `--record-presentation NEW_FILE` option before playing and close normally afterward.

#### Prepared presentation and offscreen interaction evidence

For a repeatable comparison, run the packaged executable on an unlocked Mac with
`--replay-presentation-4k NEW_FILE`. Keep the window in front until it closes. The app
plays the continuous shop, chai, car, objective, exit and restart route at one simulation
step per submitted drawable. It presents one warm-up lap, then records three laps and
waits up to two seconds for outstanding presentation callbacks. The benchmark exits
with an error if interrupted, timed out, or missing valid fixed-size presentation data.
It writes the interval file only after a complete capture and refuses existing files.
The window renders a 3840 × 2160 Metal drawable, which macOS can scale to the display.
Record the panel mode separately and use a 4K-capable display for a 4K display claim.
The replay prepares simulation states before the first lap. Run the hands-on route
separately to include live simulation and input in the workload.

The window starts with Metal display-link scheduling when its backing layer is available.
During live play, resize or move the window to another display, then verify movement, camera
changes, and restart. A size or display change switches to MetalKit scheduling for the rest
of that session. A recording marks the scheduler switch as a segment boundary.

For the prepared lap that greets Dev outside before entering, append `--visit-dev` to
`--replay-presentation-4k NEW_FILE`. Keep its measurements separate from the original
through-route. The recorded 4K results in PERFORMANCE.md used the through-route. Both
modes discard the first lap before recording, so neither produces a cold-lap distribution.

For a windowless check on the same Dev route, run `--district-frames --output-dir NEW_DIRECTORY`.
Compare `door-greet-noticed.png`, `door-greet-prompt.png`, `door-greet-gesture.png`, `door-greet-reply.png`,
`door-greet-threshold.png` and `door-greet-seated.png`. These are game-camera images
from the approach, eligible pause, early and established greeting, walk inside and subsequent car boarding.
Watch the right-hand side of the doorway as a pedestrian crosses between the camera and Dev.
The prompt and reply are printed from the session. The AppKit HUD is separate from
these images. The `QuarterPresentationReplayTests` report the eligible step count and
verify that E reaches Dev before the room objective advances and boarding begins.

Run `python3 .build/checkouts/aegis-engine/Scripts/analyze-frame-intervals.py --fps 60 NEW_FILE`
to compare the measured intervals against 16.67 ms. The built-in M1 Max display previously
reported 3456 × 2234 physical pixels. Record the actual drawable size. The legacy
`--window-smoke` probes AEGIS's stock native window with the original 250 m Varsha fixture. The active Varsha play host needs a
hands-on run to verify cursor capture, camera comfort, keyboard feel and displayed pacing.

## Expanded city and package identity

The district spans −250 to +250 metres on both axes. Run `swift test --force-resolved-versions --filter QuarterTests` to check boundary travel, road setbacks, all three texture sizes, the shop objective and the cross-town walking tour. The packaged `--district-frames --output-dir NEW_DIRECTORY` adds east housing, the loom hall, the flower exchange and the public green. Each capture comes from walking from spawn; the capture sets daylight and dry weather for comparison. Use `--benchmark-offscreen 3840 2160` for the existing shop and car performance control.

Three original facade recipes bake linear R8 detail maps on Metal. Lime render uses 4096² over 4 metres, formed concrete 8192² over 8 metres and fired brick 16384² over 8 metres. The full mip chains total 448 MiB of logical texels. Tint, windows, trim and other existing materials use the play renderer's own shading.

Regenerate the application icon with `Scripts/build-app-icon.sh` on macOS. It scales the approved square PNG at `Art/Identity/MonsoonRepublic.png` to Apple's standard icon sizes, preserving the canvas. The packager embeds the resulting ICNS before signing.

## The Last Launch

From a release build, run the standard coast with a new local output
directory. The offscreen route drives gameplay through its input handlers.

```sh
MONSOON_LAUNCH_QA=1 .build/release/monsoon-republic --regional-survey --output-dir launch-route
```

For the signed Last Launch comparison, use the same command with the
packaged executable and a new directory per run. Add `MR_LAUNCH_HEIGHT=1080`
or `2160` and set `MR_ADAPTIVE_RENDERING=0` for fixed native or `1` for the
native-first controller. Leave Metal 4 and the separate seam survey off.
The ordinary export stays at 1024 × 576.

Each timed run keeps the named stills and prints 307 serial GPU samples.
The drive and departure each span 90 ticks. The flask transfer spans 43
ticks and each line release spans 42. Five of those frames also supply
stills. Group `Launch motion` by action and record the nearest-rank p95,
the observed internal sizes, and frames over budget. The nominal budgets
are 16.67 ms at 1080p and 33.33 ms at 2160p. A reduced internal size is
reconstructed output. These short intervals exclude presentation, PNG
encoding and the gaps between actions. Do not infer sustained pacing.

Expect the tea counter, packing the order, getting in, turning east, driving
to the harbour, parking, checking the handset with the standard cast, meeting
Idris, handing over the flask, releasing both lines, the launch turning away
and a reset. Failure to reach any required stop must fail the replay. The
offscreen output excludes AppKit overlays. Check the small map separately
in a supported native window. It should yield to the full map, disappear on
foot and never intercept clicks.

For matched streaming runs, add `MR_STREAM_QA=1 MR_VISIBILITY_COUNTS=1`.
Compare `MR_GROUND_AHEAD=0` and `MR_GROUND_AHEAD=1` with separate new
output directories and the same renderer settings. Check the images at
x = 800, 1200 and 1600 metres, on both approaches and just after entry.
Compare per-frame CPU encoding, GPU completion times and the number of jobs
consumed. Preserve the synchronous fallback on missing pressure samples,
cancellation, late delivery and budget denial. The staging estimate is a
reservation and excludes the rendered ground window, GPU and driver memory.
On the standard atlas the car can prepare ground in advance by default.
For a continuous drive use `MR_STREAM_TRAVEL_QA=1` instead of
`MR_STREAM_QA` with the regional survey command and no launch replay.
Run with `MR_GROUND_AHEAD=0` first. On an unconstrained Mac, repeat with
`MR_GROUND_AHEAD=1 MR_REQUIRE_READY_EDGES=1`. Compare all six moving
crossings in both directions. The 30 entering tiles should be ready on the
second run. Cold setup and the jump between roads are synchronous.
Report staging reservations separately from sampled Metal allocations.

Use `MR_GROUND_SURFACES=0` to inspect the previous paving and grass
materials and `MR_CITY_VISIBILITY=0` to compare city draw ranges. Change
one option at a time. This survey cannot measure presentation pacing.

Set `MR_CITY_SKY=0` to compare the same street with open-sky fill.
The standard quarter bakes four directional sky openings on four height
planes from the drawn roofs. Check the tea doorway and adjacent pavement
at noon and dusk. A missing or late bake keeps the ordinary hemisphere.
On the Last Launch route, inspect the deck at sunset for repeating dark
bands and the outgoing launch for a moving foam wake. Compare the
greeting close-up through the nod, especially the underside of the jaw.

## Regional survey

At Kesar Pass the survey measures the parked car and the player after exiting.
Each pose runs once to warm the target, then records 24 serial Metal commands
at 1024 × 576 and again at 3840 × 2160. Compare GPU time, CPU command encoding
time and resident sector geometry for the same pose and resolution in both builds.
The 4K samples use an offscreen target. The exported camera images are 1024 × 576.

After the car arrives, a copy of the on-foot session walks up to a scanned
boulder, stops against its footprint, then backs away. The survey exports
approach, contact and retreat views, plus matched dry-day and wet-dusk
material checks. To export the movement continuously, append
`--capture-pass-motion` to `--regional-survey --output-dir NEW_DIRECTORY`.
The numbered `pass-motion-%04d.png` frames run at 30 fps and are excluded
from the survey's timing samples.

The native play layout spans x = −3,000…3,000 and z = −3,000…1,000 metres. Run the packaged executable with `--regional-survey --output-dir NEW_DIRECTORY` to produce a north-up terrain survey and ordinary-camera samples. The replay places the initial hatchback at Sagar Harbour, enters with E, uses the normal WASD steering and braking path through Varsha, Western Gate, Sangam Rail Town and Kesar Pass, exits, and resets. A branch of the same arrival stops and walks to the Sangam toll lodge. The camera-level images use the packaged Metal renderer. The survey image is cartographic.

`swift test --force-resolved-versions --filter RegionalAtlasTests` checks all 600 sector addresses, the 25-sector detailed working set, grade, footprint clearance, bridge decks, walking both river crossings and shore collision. The distant ridge is a coarse underlay. Sampled GPU times exclude sector preparation and window presentation. The shared 500 m city art and resident packages stay resident separately from regional mesh buffers.

The regional survey also seeds a separate normal-camera encounter beside each of the seven new residents and captures their approach and E reply. `RegionalLifeTests` traces every errand against ground and building clearance, then checks attention, occlusion, bark cooldown and resumption after leaving. Residents outside a 100 m local radius use their schedule when revisited; the private game assets contain their original V14 idle and walk deformation.

The Sagar Harbour branch in `--regional-survey --output-dir NEW_DIRECTORY` starts the hatchback on the landward approach. Kavya enters, drives between the freight stack and transit shed, brakes, exits and walks to the berth coping. The `quay-*` PNGs repeat the chase, walking and crouched shoreline views in daylight and wet dusk. Adjacent simulation ticks either side of the 200 m sector boundary at z = 400 are saved at driving speed. The three main views each get 24 warmed GPU command timings at 1024 × 576 per lighting condition after the first capture. These measure rendering at the named pose. The continuous harbour-to-pass drive and the two river crossings remain independent controls.

The parked Sagar Medical ambulance faces north on the quay at regional X/Z (2165, 416), just west of the loading lane. In the same regional survey, `ambulance-walk-*` and `ambulance-drive-*` use the default walking and chase cameras on two seeded approaches from the lane. Each approach records daylight and wet dusk, presses forward to the chassis, checks the final clearance, then backs away. The four-wheel hatchback remains the drivable vehicle. For a hands-on check, approach the ambulance broadside, walk around the front, then take the hatchback past it along the marked lane.

The container semi is parked south of the transit shed at (2185, 425), facing north. The same survey writes `freight-walk-*` and `freight-drive-*` from the west side of the rig. The trigger points and cameras match between day and wet dusk. Both approaches hold forward against the trailer and then retreat. To find it in play, drive the marked lane toward the quay and look beyond the shed on the opposite side from the ambulance.

West Bus Station is in Mill Exchange, opposite the parcel exchange. The city bus is parked facing east on the south forecourt with both sets of passenger doors facing the station building. The regional survey's `west-bus-*` frames show the destination blind, the curb-side doors on foot, and the hatchback's front approach. The test checks contact and retreat from both sides of the maneuver. In play, approach the station from the eastern end of the forecourt and walk along the station-facing side of the bus.

The utility pickup is parked outside the Parcel Exchange at (−160, 17.5), north of the cross street at Z = 26. The regional survey uses E to enter the hatchback, drives up to the pickup, reverses, parks and exits. Kavya then walks around the open bed, checks the chassis on foot and backs away. The `pickup-driving-*` and `pickup-load-bed-*` images use matching daylight and wet-dusk poses. E at the pickup does not start a vehicle transfer.

Use the same district acceptance check on later regional passes. Keep the previous playable revision, camera, weather and route for comparison. Inspect ordinary props and terrain-to-road joins, feet and tyre contact, lifted corners, drainage and wet sheen, repeated foliage, storefront depth and streamed silhouettes across a moving sector boundary. Record what is visible and accessible. Compare offscreen GPU p50, p95 and maximum separately from a live 16.67 ms presentation target, including sector geometry bytes and loaded sector count. The original harbour reference is build 22 at `0723fe6` and the approved regional composition. For an isolated visual or timing comparison against build 24, use its immediate parent `7979bb93c0f137fbeef20b346fa3612c5158c0ea` with the same HarbourSurvey and QuarterMotionQA capture code; this holds the engine and gait constant. Use the [previously reviewed normal driving sequence](https://www.youtube.com/watch?v=tJbzMqJGH4k&t=492s) as a sightline reference. The industrial berth has closed loading bays and no foliage in its immediate work lane; inspect vegetation separately where the route enters a planted district.

### Varsha Tea daylight

Run `swift test --force-resolved-versions --filter TeaDaylight` for the game
field, room layout and native Metal readback. The Metal check samples all six
directions, a diagonal normal, the doorway at 1 cm intervals, and a point
above the ceiling. Use a Metal-capable Mac for that check.

Capture matched control and candidate builds with
`--district-frames --output-dir NEW_DIRECTORY`, then run
`python3 Scripts/check-varsha-light-frames.py CONTROL CANDIDATE`.
The report uses display-encoded luma in fixed image regions for the doorway,
tea counter, faces and exterior. Review the actual images for fixture shape,
metal response and readability. Use `--neutral` for a same-build control.

After changing the shop openings or awning, regenerate the bundled field with
`VARSHA_TEA_DAYLIGHT_CAPTURE=1 swift test --force-resolved-versions --filter VarshaTeaDaylightTests/testCaptureCanonicalField`.
Review the changed resource with the frame check above. A changed room layout
can bake its own field when the bundled geometry differs.

### Residential windows

Run `swift test --force-resolved-versions --filter ApartmentWindowTests` to check
street-facing geometry, the walking route outside Tamarind Court and Metal
readback of straight, oblique, upward and grazing rays in the shipped rooms.
The GPU check also compares lit and unlit windows at wet dusk.

The packaged district capture includes `tamarind-front-day.png`,
`tamarind-front-wet-dusk.png` and east and west oblique views. Watch the
60 numbered `tamarind-pass-*` frames at 30 fps. Follow a furnishing relative
to its window frame as the player passes. Check the rails, mullions and
curtains for masking and the surrounding pavement for lighting continuity.
The 64 Tamarind images are excluded from the original district timing sample.

### Seated driver gaze

`DriverLookTests` boards the hatchback with E, checks parked glances and
both steering directions, then checks that a held glance relaxes on exit.
`SeatedLookRenderingTests` runs the game's Metal vertex placement on the
bundled body and outfit. It checks the face, neck skin, shirt collar and
both palm positions during a glance. The seated grip check measures four
finger pads and an opposing palm pad on each hand against the triangles of
the rounded rim. Each must be within 6 mm of the surface, with the fingers
and palm on opposite sides of the wheel plane. It also checks that
vertices split at a texture seam stay together.

For a visual comparison, set `MONSOON_DRIVER_GLANCE_QA=1` when running
the packaged `--district-frames --output-dir NEW_DIRECTORY` route. After
Kavya boards, a copy of the session pans sideways, looks up and down, and
returns to center in dry daylight. Each of the 180 `driver-glance-normal-*`
frames has a matching `driver-glance-front-*` frame looking through the
windshield at the same instant. Play them at 30 fps. The ordinary shop,
driving and exit replay continues from its original seated state.

Set `MONSOON_DRIVER_GRIP_ONLY_QA=1` on the same district export to save just
three seated views from the route. Compare the passenger-side cabin view
for wrist and finger shape, then inspect the driver-side and exterior views
for visibility through the cabin and windshield. The full glance export also
includes these three images.

### Driver steering

Set `MONSOON_DRIVER_STEER_QA=1` on the packaged district export. Play the
100 numbered `driver-steer-*` frames at 30 fps to see the parked driver
steer right, unwind, steer left and unwind again. For a comparison, use the
same camera and inputs in both builds. The two `driver-steer-rolling-*` images
show a moving bend in each direction through the windshield.

`SeatedLookRenderingTests` runs the Metal vertex shader at both locks, at
each intermediate steering key, and halfway between keys. It checks that
each hand follows the rotating rim while the face and shoes stay in place
during parked steering. With the approved V14 workbench, append
`-- --steering` to the Blender invocation for
`Scripts/check-gait-hand-clearance.py` to check the hand, skin, outfit
and wheel triangles across the turn and the hands during the seating blend.

### Travel map and address access

Press M on foot or in the car. Select Tamarind court in the city view,
set the destination and follow its waypoints. Reopen the map to clear or
change it. Switch to Region to find the road from Sagar Harbour to Kesar
Pass and the approaches to the rail station, courtyards and foothill homes.
Esc closes the map. During a scripted presentation replay the map is disabled.

`CityFootwaysTests` checks routes and pedestrian clearance against the actual city
layout. `RegionalFootwayTests` walks each regional path both ways through the
game controller. Run `TravelMapTests` with `MR_MAP_REVIEW` set to a fresh
directory to export the native city and regional map views.

### Households, shops and regional homes

Run the packaged game with `--regional-survey --output-dir NEW_DIRECTORY` and one of these environment flags.

- `MONSOON_HOUSEHOLDS_QA=1` visits the Patil home and North iron market, records Aarti walking in each direction, greets her at the counter and returns to her home. The study seeds the clock and starting positions. It crosses both thresholds with ordinary movement input. Add `MONSOON_HOUSEHOLD_PROFILE=1` for 24 warmed 4K GPU commands in each of the family, commute and counter views.
- `MONSOON_REGIONAL_HOMES_QA=1` follows a footway and enters one home each at Western Gate, Sangam and the foothills. Each visit records the approach, threshold and interior.
- `MONSOON_FOOTWAYS_QA=1` runs the regional driving survey and captures both ends of each regional footpath. The unit tests walk each path in both directions.

`CityInteriorTests` checks rendered openings and walks through all 54 added city doors. `RegionalHomesTests` checks the 20 regional doorways, graded thresholds, terrain clearance, furniture and family positions. `HouseholdLifeTests` samples a full 12-minute day for every seller. `HouseholdSurveyTests` covers greetings and Dev’s shift handoff. `InteriorFootwayTests` exercises guidance around interior furniture and full building footprints.

### Patil home window

Set `MONSOON_PATIL_QA=1` and run the game with
`--regional-survey --output-dir NEW_DIRECTORY`. The replay enters the home
with ordinary movement, lowers the blind with E, leaves, re-enters and raises
it. The raised and lowered views use the same camera and time of day.
`PatilWindowTests` also checks the actual aperture, window collision and
interaction attempts from outside or facing away.

### Kavya’s collar, sleeves and hair

Compare `face-close`, `sprint` and the seated entry frames from
`--district-frames` and the moving views from `--locomotion-frames`.
`MONSOON_PATIL_QA=1` with the regional survey adds matched side and back
views of Kavya by the window. The hand-fit manifest and `--steering`
Blender sweep also apply to the revised outfit.

### Shadow comparisons and reflected sky

`QuarterLightingLookupTests` compares four packed hardware samples against
the original nine across a varying depth map, including the edges. It also
compares the reflected sky texture with the analytic sky across the azimuth
seam, just below the horizon and near the pole under three weather states.
Use `--benchmark-offscreen 3840 2160 --profile-render-passes` for the same
shop and driving route before and after shader changes. The command timing
includes the sky texture update. The individual render-stage timings cover
render encoders and do not sum to the command timing.

### Varsha household outings

Set `MONSOON_ERRANDS_QA=1` and use `--regional-survey --output-dir NEW_DIRECTORY`.
The replay enters North produce market with ordinary movement, greets Ashwin,
waits through his departure, and checks the same identity at the Patil home.
The automated route checks also sample a complete day for all eleven outings,
including entrances and furniture clearance.

### Regional ground and lowland weather

Run `swift test --force-resolved-versions -j 2 --filter 'QuarterAtmosphereTests|QuarterReflectionTests|QuarterWeatherTests|RegionalGroundWindowTests'` on Metal. The tests compare the authored shower against its original curves, sample atmospheric transmission, compare the AEGIS strip integration against a dense spatial sum using the same BRDF, and check the linear scene to sRGB resolve. The phone and renderer share the sampled weather. The lowland haze changes with rain while the highlands retain the authored cloud response.

Use `--varsha-quarter-250m --output-dir NEW_DIRECTORY` for the eight fixed views and `--regional-survey --output-dir ANOTHER_NEW_DIRECTORY` for streamed ground. The quarter fixture alone never crosses the regional grid. Each active ground window reserves up to 25 sectors at 8 MiB each for vertex data. Staging can temporarily retain both windows. The test checks every authored sector and exercises rollback and retry. Rocks, textures, CPU scratch, in-flight GPU resources and navigation are separate.

### Tea-shop realism benchmark

Use the existing quarter fixture with the pinned engine. Start from a clean
build, disable any local wardrobe override and use new output directories.
Do not import a player profile. The standard route and its two replay
bookmarks remain available without these environment switches.

```sh
swift build -c release -j 2 --force-resolved-versions
MR_TEA_BENCHMARK=1 MR_TEA_REALISM=0 .build/release/monsoon-republic --varsha-quarter-250m --output-dir control
MR_TEA_BENCHMARK=1 MR_TEA_REALISM=1 .build/release/monsoon-republic --varsha-quarter-250m --output-dir candidate
MR_TEA_REALISM=1 swift test -j 2 --force-resolved-versions --filter TeaStudyTests
```

For an interactive session use `MR_TEA_REALISM=1 .build/release/monsoon-republic --varsha-quarter-250m`.
The realism switch enables the visual study, contact marks, resident attention
and extra service details. The benchmark switch alone enables the additional
replay in ordinary export mode. Do not set it for the default eight-frame tests.
Each benchmark export includes eight standard frames and five storm views,
including a close-up. The second traversal starts 53 s into the weather cycle.
It also generates a short 24 kHz stereo WAV of the rain and dispensing
response from simulation ticks. This offline mix does not open a sound device.

Repeat the candidate into another directory. From the matching AEGIS checkout
pass the two output paths and all requested names to the comparison tool.

```sh
swift Scripts/compare-route-png.swift 1024 576 FIRST SECOND shop-oblique.png threshold.png pour.png chai-ready.png seated.png drive.png exit.png restart.png storm-shop-oblique.png storm-threshold.png storm-counter-study.png storm-chai-ready.png detail.png
```

Review camera-matched control and candidate pairs separately. Inspect the
tap, finger contact, floor marks and shadow boundaries. The study uses authored
gameplay poses, proxy shadows, approximate bounced light and a short steam
plume. Pixel equality is a repeatability check only. Timings are serial
offscreen samples and exclude presentation. Keep the exact dependency,
device, settings and output size with any saved results.

### Tea study 02

The same opt-in switch also enables the turned urn trim, service transom,
counter material and local reflection placement. The slab reuses the
[existing CC0 terrazzo](Art/Materials/sangam-terrazzo/README.md) by Amal
Kumar at a two-metre repeat, with linear normals and packed roughness.
The copper finish and room reflections are authored approximations.
The transom and fixtures share a 12,000-vertex limit. Inspect the trim
seams in detail.png and the wall clearance in storm-threshold.png.
Compare the study against the same camera at c88e02c as well as the
current control. Check that disabling the study preserves all eight
standard captures. Keep the default cast for this comparison.

### Tea study 03

Use the default bundled cast on the Varsha route. The local palm and finger
fit uses the authored pour clip, a moving lever anchor and a circular bend.
Inspect the fingertips, thumb, sleeve and full body during approach, hold
and release. The hand fit is specific to the original player. Compare the
new brass and enamel badge against 8248933 at the same camera. The scene
uses a diffuse return from an illuminated backsplash and a box projection
for the glass. Both are local approximations.

The interactive study includes stereo rain and tap audio. Moving the listener
outside the doorway changes obstruction. Pause, switch focus and restart to
check for stale playback. Output failure should leave gameplay available.
The replay export uses a deterministic mix without opening an audio device.

To test stationary counter sampling, run the following twice into distinct,
fresh output directories. Keep the standard timing comparison separate.

```sh
MR_TEA_TEMPORAL=1 MR_TEA_REALISM=1 MR_TEA_BENCHMARK=1 .build/release/monsoon-republic --varsha-quarter-250m --output-dir temporal
MR_TEA_REALISM=1 MR_TEA_TEMPORAL=1 .build/release/monsoon-republic --varsha-quarter-250m
```

Compare all 17 frames across the two exports. The paired views must differ
from the centered detail. The camera cut must match storm-counter-study.png,
and pair-return.png must match detail.png. The stationary filter needs a
completed frame, an identical camera and at most 100 ms between samples.
It retains two RGBA16F textures up to 1920 by 1080. Moving cameras, larger
sizes and spatial upscaling retain the ordinary resolve. Similar-color motion
can still blend. This study does not establish general TAA or physical audio
quality. Run TeaReplayTests, TeaStudyTests and TeaAudioTests for the device
and simulated output controls.

### Tea study 04

Compare the opt-in study with the same study at game revision 65fc8e1.
Keep the default cast, route, weather, timing and resolution fixed. The
bundled player, resident and their garments reuse the original pose streams.
AEGIS plans the indexed triangle splits on the CPU at upload. The shader
evaluates midpoints after pose sampling, with a displacement limit of
2.5 mm on the body and 4 mm on clothing. Open edges
remain linear. Oversized topology retains the original draw. Inspect the
hand on the tap, garment pattern, face silhouette and apron in motion.
The extra detail uses the existing authored meshes and procedural surfaces.
It does not establish scanned skin or anatomically accurate deformation.

Run the ordinary 13 views above with the study off, on, on, off in fresh
processes. Repeat that sequence three times. Compare all repeat images,
then check that the pooled median GPU time for 78 study samples is at
most 1.25 times the 78 control samples. The opaque building pipeline log
reports availability of a discard-free variant for eight static finishes.
Creation failure falls back to ordinary shading. The log does not count
draws. Separately, run this command twice
using fresh output directories.

```sh
MR_TEA_ASSET_VIEWS=1 MR_TEA_TEMPORAL=1 MR_TEA_REALISM=1 MR_TEA_BENCHMARK=1 .build/release/monsoon-republic --varsha-quarter-250m --output-dir assets04
```

All 19 images should repeat, including the cut and return checks from 03.
Use joinery.png to inspect the shop fittings and portrait.png to check
the cast. These two inspection cameras are outside the GPU comparison.
Check that the menu stays clear, objects sit on their supports and the
doorway stays traversable. Run TeaArchitectureTests, TeaServicePropsTests
and TeaRefinementTests alongside the existing tea study checks. Offscreen
timings do not measure display cadence.

### Tea study 05

Keep the same default cast and compare against c836112 at the same exposure
and weather. Follow the 04 timing protocol without extra inspection cameras.
For the separate inspection run, add the face flag and repeat in a fresh
directory. The 19 previous checkpoints and face.png must all repeat exactly.

```sh
swift build -c release --force-resolved-versions -j 2
MR_TEA_FACE_VIEW=1 MR_TEA_ASSET_VIEWS=1 MR_TEA_TEMPORAL=1 MR_TEA_REALISM=1 MR_TEA_BENCHMARK=1 .build/release/monsoon-republic --varsha-quarter-250m --output-dir assets05
swift test -j 2 --force-resolved-versions --filter TeaRefinementTests
```

Regenerate the original 512 × 512 pigment and roughness texture with
`python3 Scripts/build-kavya-complexion.py --portrait`. Check that the SHA-256
is `e75389c34973262c98a0e411e6122976ebc3613cc0a8ab3281272807fd12d87a`.
The unflagged generator continues to write the original 128 × 128 map.
The portrait uses bind-space cheek and lip relief, the existing eye shells
and filtered iris masks. Inspect pupil alignment, lids and reflected light.
The two highlights follow UV flow on the existing locks. Hair remains opaque
geometry. The overhead bounce approximates one ceiling patch in the shop.
These tests cover an authored material study on the existing rig. They
cannot establish likeness, strand simulation or reference-quality skin.

### Tea study 06

This is an opt-in local wardrobe study. The public game keeps the existing
bundled player. Use only an authorized editable wardrobe scene with matching
meshes and packed images, the five-part wardrobe from the photo cast notes,
Blender 5.3 and FFmpeg. Keep all source art, generated files and captures
outside Git. Set the three path variables below to the matching local inputs
and a new private output directory.

```sh
blender --background --factory-startup --disable-autoexec "$WARDROBE_BLEND" --python-exit-code 1 --python Scripts/export-portrait.py -- "$DETAIL"
swift build -j 2 -c release --force-resolved-versions
MONSOON_PHOTO_CAST=1 MONSOON_KAVYA_PACK="$WARDROBE" MR_PORTRAIT_PACK="$DETAIL" \
MR_TEA_REALISM=1 MR_TEA_BENCHMARK=1 MR_TEA_ASSET_VIEWS=1 MR_TEA_FACE_VIEW=1 MR_TEA_TEMPORAL=1 MR_PORTRAIT_VIEWS=1 \
.build/release/monsoon-republic --varsha-quarter-250m --output-dir "$CAPTURES"
```

For interactive inspection omit the output directory and capture flags,
keeping both pack paths, photo cast and tea realism enabled. Confirm the
portrait readiness message and compare head-day, head-rain, portrait and
detail. The two additional head views are untimed. Check all 22 frames
twice and compare a second clean export. Repeat the 04 timing protocol
with the same wardrobe and tea study on both sides, changing only the
portrait pack path. A bad header must fall back to the original wardrobe.
Verify valid relaunch and that the ordinary bundled route still matches 05.

The pack header contains MR, version byte 6 and a part count from 5 to 16.
Each geometry-only part is a bounded JSON mesh in centimetres relative to
(0, 1.65, 0) metres. Total detail is capped at 49,152 vertices. The three
external maps (4096 face, 2048 hair and 1024 lashes) have a shared logical
mip budget of 128 MiB. Their memory stays resident beyond the four-metre
draw cutoff. Source and posed landmarks drive one rigid head frame.
Blink and lever contact are local approximations. This does not establish
seamless detail switching, independent hair motion or full facial animation.

### Benchmark 07 · portrait movement

Use the Benchmark 06 wardrobe, portrait pack, cameras and temporal flags.
Add MR_CONTACT_VIEWS=1 for ordinary Varsha exports only, with render-pass
profiling disabled. The release player must produce four extra untimed
views. Inspect reach and pause for wrist narrowing, expression for eyelid,
brow and lip movement, and release for residual curl. Compare all 26 PNGs
on repeat and after recovery. Check the original 20 fallback frames with
a malformed pack and with the bundled actor. Disable diagnostic views for
timing and retain the Benchmark 06 median GPU overhead limit of 25%.

The turn plane, garment heights, iris offsets and expression masks are
specific to this wardrobe. These are pose correctives and local RGB diffuse
wrap. They do not solve joint constraints, cloth collision, eye tracking
or spatial skin scattering. The four-metre LOD boundary still applies.

### Benchmark 08 · Performance portrait

Keep the source and every output private. Use the same verified wardrobe
and Blender settings as 06. Set MR_PERFORMANCE_EXPORT=1 for two exports to
different empty destinations. Compare all files byte-for-byte. With the flag
absent the exporter still produces version 6. Use the same portrait folder
variable and Varsha release entry point as 07. The expected version 8 load
reports 13 chunks and 28,951 vertices for this particular source.

Version 8 keeps the 16-part and 49,152-vertex limits. It adds the internal
mouth to slot 8. The RGB eye and mouth maps use 1024 and 512 square texels.
The linear 1024 square relief map uses red for height and green for the
source gloss control. Total logical mip data remains under 128 MiB. The
binary control file contains SHA-256 of the ordered part JSON bytes followed
in the hash input by the weight bytes, then those same weight bytes on disk.
Each vertex in slots 1, 6, 7 and 8 receives six unsigned normalized bytes
in order of lip corner, upper cheek, brow, jaw, upper lid and lower lid.
Bind side determines left or right. This integrity check detects accidental
mixing and does not authenticate a pack. The source rig is reduced to these
controls, two measured eye pivots and one jaw pivot for this actor.

Use the 07 contact and temporal flags for two exact runs. Change a weight
byte with the digest unchanged and require wardrobe fallback. Relaunch with
the valid pack and compare all 26 frames. Repeat with the original version
6 pack against 07. Check default frames separately. For timing disable all
extra cameras and use three groups of control, candidate, candidate, control
with the same wardrobe as 07. The pooled median GPU overhead limit is 25%.

For a separate ordinary export set MR_PERFORMANCE_REPLAY=1. Leave render
pass profiling off. Inspect performance-000.png through performance-119.png
at 30 Hz and half speed. The camera follows four seconds of fixed-step
simulation starting at the first reach. Confirm the interrupted hand returns,
the second reach turns the gaze first, the expression changes with cup fill
and the arm withdraws. These frames are excluded from the timing samples.
The optional effects are specific to this actor and interaction. This does
not demonstrate a full facial action rig, independent finger constraints,
general motion matching, speech or spatial subsurface scattering.

### Benchmarks 09 through 18 · Detailed local portrait

Run the Benchmark 08 exporter with MR_HUMAN_EXPORT=1 and the matching
MONSOON_KAVYA_PACK directory to opt in. Keep the blend file, reduced body,
output, captures and logs private. Use the existing pack variable and route.
Version 9 adds one level of bounded point-normal refinement for the face and
lips, interpolating the six existing weight lanes. The current source fits
16 parts and 37,130 vertices. Existing limits are unchanged. Rebuild twice,
compare every byte and reproduce the previous export without the new flag.

The new grip.bin contains a 32-byte SHA-256 digest followed by five unsigned
normalized bytes per reduced body vertex, in thumb to little finger order.
Hash the ordered bind positions as little-endian Float32 xyz, then the five
weight bytes for each vertex in order. The digest checks compatibility and
is not an authenticity guarantee. Change one byte and verify the wardrobe
fallback. Restore the correct directory and require all 26 views to match.
Repeat with the version 8 pack against the prior build.

In a separate ordinary Varsha export use MR_HUMAN_RESPONSE=1 with profiling
disabled. Inspect human-dry, human-wind, human-damp, human-rain, human-shelter
and human-dusk at the same pose. These are controlled climate inputs and
the dusk view changes lighting too. Check each differs from dry, then repeat
exactly. Use MR_PERFORMANCE_REPLAY=1 separately to inspect all 120 frames.
Keep diagnostic flags off for the timed series and retain the 25% limit.

The near actor receives local pigment filtering, a recessed iris approximation,
expression offsets, partial two-link elbow placement, finger-specific curl,
wind-responsive hair cards, garment folds and wetness. No full rig replacement,
strand simulation, fabric collision, general grasp solver, spatial irradiance
diffusion or physical display qualification is implied.

### Benchmark 19 · Local hero reconstruction

Use the same private source and matching body as 09–18. Set
`MR_HERO_EXPORT=1` for the Blender export. This includes the version 9
controls and adds a local facial sculpt and short tapered hairline ribbons.
Keep the generated pack outside source control. Compare two fresh exports
byte for byte. The reference has 16 parts, 38,210 vertices and 45,440
triangles. Use the existing portrait launch flags and the new pack.

Compare head-day, head-rain, reach, pause, expression and release against
18 at the same pose. Inspect the eye reflection, brow, scalp boundary,
forearm thickness, hand placement and hem. The section adjustment is at
most 9 mm and fades at either end of the lift. Recheck the full 26 views,
fallback and recovery, version 8, weather probes and motion sequence.
Retain the three-group pooled 25% GPU limit relative to wardrobe.

This remains an opt-in approximation. The character retains the source
maps, dental geometry and sampled clips. The fringe is geometry, without
strand collision. No actor performance capture, finger contact constraint,
physical cloth or display qualification is implied.

### Benchmarks 20–25 · Varsha avenue and tea frontage

Use the tracked AEGIS pin. From the game root, run the opt-in playable
district with the normal controls and an existing release build.

```sh
MR_TEA_REALISM=1 MR_DISTRICT_REALISM=1 .build/release/monsoon-republic --varsha-quarter-250m
```

For paired 1024 × 576 offscreen views, use fresh output directories.
The view flag is independent of the district toggle. Leave pass profiling
off during diagnostic capture. Full-world mode does not enable this kit.

```sh
root=$(mktemp -d)
index=0
for mode in 0 1 1; do
  index=$((${index:-0}+1))
  MR_TEA_REALISM=1 MR_TEA_BENCHMARK=1 MR_DISTRICT_VIEWS=1 MR_DISTRICT_REALISM="$mode" \
    .build/release/monsoon-republic --varsha-quarter-250m --output-dir "$root/run-$index"
done
diff -qr "$root/run-2" "$root/run-3"
```

Expect 13 ordinary and tea checkpoints and 20 additional views. Compare
drive, shop-oblique, threshold and gutter at day, cloud, storm, sunset and
night. These are fixed samples of the existing clock and shower. The route
still uses the original controls, objectives, collisions and saves.

* 20. Check five signed frontages, utility lines and the tea menu. Keep
  the added frontage below 30,000 vertices. Architecture is visual only.
* 21. Inspect slab joints, marking loss and 30 gutter grates. The 15,120
  grate vertices stay below marking height. The road collision is unchanged.
* 22. Check local sky attenuation, chassis contact shade, wall return and
  dusk lighting. These are approximations rather than full-scene GI.
* 23. The existing asphalt scan stays in use. Look for stable repair bands,
  tinted plaster and damp surfaces. No new scan acquisition is required.
* 24. Compare storm rings with wet pavement after rainfall and the dry
  baseline. Tyre spray reuses rain instances during forward travel.
  Water coverage follows weather and local elevation without fluid transport.
* 25. Inspect rear trim, high brake light, clearcoat and wheel alignment.
  Suspension is a bounded visual response to load. Vehicle physics is unchanged.

For GPU comparisons omit MR_DISTRICT_VIEWS and alternate the district flag
0, 1, 1, 0 across three groups using the same release executable. Keep all
13 timings per process. Require pooled study median at most 1.25 times the
control, exact repeat images and a fresh-process replay from a disposable
bookmark. Render timings do not measure physical presentation.

### Benchmarks 26–31 · Living Varsha

Build with the exact package lock. Enable the three district flags for
interactive play. The fourth flag opts into stationary history.

```sh
swift build -j 2 -c release --disable-automatic-resolution
MR_TEA_REALISM=1 MR_DISTRICT_REALISM=1 MR_LIVING_DISTRICT=1 MR_TEA_TEMPORAL=1 \
  .build/release/monsoon-republic --varsha-quarter-250m
```

Repeat the 20–25 comparison above with MR_DISTRICT_REALISM fixed at 1
and MR_LIVING_DISTRICT set to the loop's mode. Leave MR_TEA_TEMPORAL
unset for the 33-image comparison and the three 13-view timing groups.
Compare both PNG and WAV files across repeats. Keep the same GPU limit.

* 26. Look for six shade trees, six palms and five planters. Check that
  leaf roots stay fixed in the wind and the shop entrance stays clear.
  Allow 50,000 vertices. Collision approximates the trunks and containers.
* 27. Inspect the skyline and pavement in rain. The engine integrates an
  exponential height profile. A drifting noise sample approximates local
  mist variation. This does not simulate fluid flow or multiple scattering.
* 28. Walk to the counter, pour tea and release the tap. Inspect the grip,
  bakery display, tiffin and pendant fixtures within 22,000 added vertices.
  The display items are scenery. The existing tea interaction remains playable.
* 29. Check four cars in two lanes, wheel travel, yielding, brake lamps and
  restart. The fixed-step route reconstructs traffic on bookmark replay.
  There is no new save format, city routing or persistent population database.
* 30. Compare rain.wav across modes. Require 24 kHz stereo, different
  channels and no full-scale samples. The moving motors are synthesized.
  The room response uses two early reflections with 12 and 32 ms delays.
* 31. Exposure follows a fixed-tick weather, daylight and shelter estimate.
  The climate views hold the route exposure while changing the sky.
  For a separate offscreen replay enable MR_TEA_TEMPORAL=1 alongside
  MR_TEA_BENCHMARK=1 and the three district flags. Require pair-second
  to differ from detail, pair-cut to match storm-counter-study and
  pair-return to match detail. This only tests stationary history and cuts.

The current gates cover offscreen SDR replay. Check actual presentation,
speaker playback and interactive frame pacing separately.

### Benchmarks 32–35 · Coast, valley and high range

Use the exact SwiftPM pin. To explore the 6 × 4 km region with its new
terrain, run the following from the game root.

```sh
swift build -j 2 -c release --disable-automatic-resolution
MR_REGIONAL_RELIEF=1 .build/release/monsoon-republic --full-world
```

Omit the flag to restore the original atlas. The flag selects one landscape
for the process. The regional survey uses the same atlas and renderer as play.
It seeds a harbour start and exercises the existing controller and encounters.
No save migration or replacement of the separate Varsha fixture is involved.

```sh
root=$(mktemp -d)
for variant in control study repeat; do
  mode=1
  if [ "$variant" = control ]; then mode=0; fi
  MR_REGIONAL_RELIEF="$mode" MR_REGIONAL_VIEWS=1 \
    .build/release/monsoon-republic --regional-survey --output-dir "$root/$variant"
done
diff -qr "$root/study" "$root/repeat"
MR_REGIONAL_RELIEF=1 swift test -j 2 --filter 'Regional|TravelMap|Sagar'
```

* 32. Inspect the western summit, central depression and Kesar ridges.
  The game authors signed relief in metres around the five existing stops.
  The noise and falloff functions come from AEGIS. The reference is an
  oblique concept painting, so this layout is an interpretation.
* 33. Compare the two crescent bays and widening tidal channels. Confirm
  both road crossings, rail approach and level berth still work. The water
  follows the existing height function. There is no hydrodynamic simulation.
* 34. Check the world-anchored fields and shore, then traverse a sector edge.
  The fixed backdrop uses 40 m fans with 10 m sector rims. Keep it within
  400,000 vertices, with at most 25 detailed ground sectors. The backdrop
  approximates distant land and water. It omits distant street furniture.
* 35. Check the fort, three farm clusters, detached mole, lantern and two
  boats. Allow 100,000 additional landmark vertices. The buildings have
  exterior collision and no interiors. The boats are static scenery.

The six region-* camera studies are separate from the controller route and
the regional-survey relief diagram. Require repeatable exports, unchanged
baseline images with the flag off and a median below 33.33 ms over the
38 timed 1024 × 576 offscreen views on the development M1 Max. Check display
cadence and continuous travel separately before making performance claims.

## Regional detail studies 36–50

Keep the 6 × 4 km layout. Launch with both switches for the detailed study.
The relief switch alone retains the 32–35 scene. Restart between modes.

```sh
swift build -c release -j 2 --disable-automatic-resolution
MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 .build/release/monsoon-republic --full-world
MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 swift test -j 2 --filter 'Regional|TravelMap|Sagar|Kesar|PassMotionCapture'
survey=$(mktemp -d)
for run in control study repeat; do
  detail=1
  if [ "$run" = control ]; then detail=0; fi
  MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL="$detail" MR_REGIONAL_VIEWS=1 \
    .build/release/monsoon-republic --regional-survey --output-dir "$survey/$run"
done
diff -qr "$survey/study" "$survey/repeat"
```

* 36–39. Inspect gullies on the ridge, groves at the fort and farms, river
  foam over a 12 m drop in 40 m, shoreline foam, rock and crop variation.
  Water uses animated gradients and depth masks. The rapid changes the
  regional water height upstream. There is no fluid or erosion simulation.
* 40–45. Compare haze across the valley, warm ground fill, four-neighbour
  terrain sky visibility, projected cloud shadows, reflected sky and wet
  highlights. These approximate lighting and reflect the sky only.
* 46–50. Check shaded tower windows, loading doors, station canopy, road
  stripes, station emblems and floodlight housings. Compare port and dusk
  from the same camera. Fittings are exterior scenery and use existing
  materials. Lamp emission does not add local shadow-casting lights.

Six extra cameras bring the export to 77 PNGs including 12 regional views.
Require identical repeated images, all 71 previous frames unchanged in
control mode, at most 25 resident sectors and 8 MiB per ground batch across
600 sectors. Keep the existing 38-view median below 33.33 ms on M1 Max.
Record tail latency separately. Fixed offscreen views cannot establish
continuous playback, physical presentation or photorealistic fidelity.

## Coastal market studies 51–55

These five studies cover one block south of the coastal towers. Enable all
three flags at launch. The regional detail route stays unchanged when the
market switch is absent. Use the same release binary for each survey.

```sh
swift build -c release -j 2 --disable-automatic-resolution
export MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1
MR_COAST_MARKET=1 .build/release/monsoon-republic --full-world
MR_COAST_MARKET=1 swift test -j 2 --filter 'Regional|TravelMap|Sagar|Kesar|PassMotionCapture'
survey=$(mktemp -d)
for run in control study repeat; do
  on=1
  if [ "$run" = control ]; then on=0; fi
  MR_COAST_MARKET="$on" MR_REGIONAL_VIEWS=1 .build/release/monsoon-republic \
    --regional-survey --output-dir "$survey/$run"
done
diff -qr "$survey/study" "$survey/repeat"
unset MR_REGIONAL_RELIEF MR_REGIONAL_DETAIL
```

* 51. Walk east and west from (1140, 283) to (1228, 283). Check eight
  exterior retail bays and clear gaps. The displays have no playable rooms.
* 52. Compare the arcade camera for awnings, raised signs, door hardware,
  shutters and roof heights. Check the promenade camera at eye level.
* 53. Compare the market and monsoon views for wet paving, glass reflection,
  contact darkening, drainage and warm display shelves. Shelf depth uses
  view-dependent shading. It does not simulate an interior.
* 54. Keep the palm blades attached at their stems, with normalized wind
  weights. Check all leaves for finite upward normals.
* 55. Check the planted bench footprints against player collision. The
  furniture is scenery. The seats have no interaction.

The three additional camera studies bring the export to 80 frames. Require
the prior 77 control frames unchanged, exact repeats and differences at all
three market cameras. Retain the 25-sector, 8 MiB per sector and 38-view
median gates above. The timed traversal excludes the three fixed cameras.

## Detailed coastal block 56–65

Run the native release against the exact resolved engine. This is an opt-in
study of the south side of the coastal towers around (1161, 283). Use a
fresh process for each mode. The default world is unchanged.

```sh
swift build -j 2 -c release --disable-automatic-resolution
export MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 MR_COAST_MARKET=1
MR_MARKET_DETAIL=1 .build/release/monsoon-republic --full-world
MR_MARKET_DETAIL=1 swift test -j 2 --filter 'Regional|TravelMap|Sagar|Kesar|PassMotionCapture'
survey=$(mktemp -d)
for run in control study repeat; do
  on=1
  if [ "$run" = control ]; then on=0; fi
  MR_MARKET_DETAIL="$on" MR_MARKET_WALK=1 MR_REGIONAL_VIEWS=1 \
    .build/release/monsoon-republic --regional-survey --output-dir "$survey/$run"
done
diff -qr "$survey/study" "$survey/repeat"
unset MR_REGIONAL_RELIEF MR_REGIONAL_DETAIL MR_COAST_MARKET
```

| Study | Check at walking height |
| --- | --- |
| 56 | Reuse the existing 1024² road colour, roughness and normal maps. Inspect oblique paving and the service road. |
| 57 | Inspect the roofline, projecting fixtures and clearance under the balconies. |
| 58 | Check plant roots and leaf wind response within each bench footprint. |
| 59 | Look for contact darkening and warm fill at shop and planter bases. The renderer uses local diffuse proxies. |
| 60 | Check four background walkers and a yielding service car. Test tire contact and recovery when the player steps away. |
| 61 | Compare sheltered ground, the drain and puddle highlights in the rain. Coverage and reflections are analytic approximations. |
| 62 | Inspect trade signs, displays and individual shop details. The shops remain exterior sets. |
| 63 | Check painted edges, wear and the service loop. The road is shaded onto the existing terrain at the collision grade. |
| 64 | Compare daylight and rainy dusk for warm spill, weather-dependent exposure and highlight compression. |
| 65 | Walk the 88 m lane both ways in the controller regression. Compare four frames from a separate 60-tick moving camera run. |

The release survey includes 86 PNGs with both diagnostic flags enabled.
Compare the 80 prior exports with the control, and compare all enabled
exports across two runs. Report the 60 GPU samples separately from the
existing 38 views. Retain the 33.33 ms regional median gate, 25 resident
sectors and 8 MiB per detailed ground sector. These captures wait for each
command buffer and measure offscreen work. They do not measure display
cadence. A single market block cannot establish city-wide fidelity or cost.

## Coastal market interiors and light (66–80)

Run the opt-in study from the pinned package. The silk and book shops open
at street coordinates (1167, 279) and (1178, 279). Approach from positive Z.
The original six other shops remain exterior sets.

```sh
swift build -j 2 -c release --disable-automatic-resolution
export MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 MR_COAST_MARKET=1 MR_MARKET_DETAIL=1
export MR_MARKET_SHOWCASE=1
swift test -j 2 --filter 'Regional|TravelMap|Sagar|Kesar|PassMotionCapture'
.build/release/monsoon-republic --full-world
survey=$(mktemp -d)
for mode in control study repeat; do
  show=1
  if [ "$mode" = control ]; then show=0; fi
  MR_MARKET_SHOWCASE="$show" MR_REGIONAL_VIEWS=1 MR_MARKET_WALK=1 MR_SHOP_ROUTE=1 \
    .build/release/monsoon-republic --regional-survey --output-dir "$survey/$mode"
done
diff -qr "$survey/study" "$survey/repeat"
python3 Scripts/build-market-mineral.py "$survey/mineral.rgba"
cmp Assets/District/market-mineral.rgba "$survey/mineral.rgba"
unset MR_MARKET_SHOWCASE MR_MARKET_DETAIL MR_COAST_MARKET MR_REGIONAL_DETAIL MR_REGIONAL_RELIEF
```

| Study | Scope and inspection |
| --- | --- |
| 66 | Compare the street silhouette, shade and shop scale at eye height. Dimensions are authored estimates. |
| 67 | Inspect the modular bays, parapets, openings and canopy edges. |
| 68 | Rebuild the original procedural 1024² tile. One metre repeats with linear RG slopes, blue pigment variation and alpha roughness. |
| 69 | Check recessed glass, trim, cloth folds and shelving at oblique angles. Edge detailing is selective. |
| 70 | Enter and leave both rooms. Test the shelving boundaries, canopy clearance and vehicle exclusion. |
| 71 | Compare doorway and rear light on different normals. The two artist-set AEGIS ambient cubes per room approximate indirect light. |
| 72 | Inspect shelf and wall contacts plus warm strip illumination. Analytic darkening does not trace occluders. |
| 73 | Compare reflected frontage and sky on wet ground. The analytic panel test omits moving objects. |
| 74 | Compare sunset and night at a common camera. SDR exposure follows location and weather. |
| 75 | Check a fresh frame then paired history in each room. Camera changes reset accumulation. Moving-camera reconstruction remains separate. |
| 76 | Inspect planted verge roots, silhouettes and curb drainage. |
| 77 | Check service traffic braking, clearance and recovery. |
| 78 | Observe a pedestrian pause and turn toward a display. Behaviour follows authored paths. |
| 79 | Compare rain rings, sheltered paving and dry views. Water coverage is procedural. |
| 80 | Check both room visits and the lane walk. The additional 3,600 fixed ticks sample every 60 ticks with five street exports. |

Expect 93 control images including the previous 86 unchanged. Each enhanced
run adds four room frames for 97 total. Require identical repeat PNGs.
Keep the 38-view offscreen median below 33.33 ms at 1024 × 576 and report
the two walk timings separately. Keep the 25-sector limit, 8 MiB detailed
ground sector budget and fewer than 65,000 market vertices per sector.
Review the playable camera separately from the survey viewpoints. These
checks do not establish physical presentation or neighbourhood photorealism.

## Benchmark 81. Silk shop

The original shop remains available with MR_SILK_STUDY unset. For a
comparison, build the pinned release and run the following in a subshell.
Approach (1167, 279) from positive Z for the playable storefront.

```sh
(
  set -e
  export MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 MR_COAST_MARKET=1
  export MR_MARKET_DETAIL=1 MR_MARKET_SHOWCASE=1 MR_SILK_STUDY=1
  swift build -j 2 -c release --disable-automatic-resolution
  survey=$(mktemp -d)
  python3 Scripts/build-silk.py "$survey"
  for f in silk-brocade silk-fascia; do
    cmp "Assets/District/$f.rgba" "$survey/$f.rgba"
  done
  for mode in control study repeat; do
    show=1
    if [ "$mode" = control ]; then show=0; fi
    MR_SILK_STUDY="$show" MR_SILK_VIEWS=1 MR_REGIONAL_VIEWS=1 MR_MARKET_WALK=1 MR_SHOP_ROUTE=1 \
      .build/release/monsoon-republic --regional-survey --output-dir "$survey/$mode"
  done
  diff -qr "$survey/study" "$survey/repeat"
  swift test -j 2 --filter 'SilkDisplay|RegionalMarket|RegionalGround'
  .build/release/monsoon-republic --full-world
)
```

The two additional views show the window and the right-hand fabric rack.
Compare all 99 enhanced frames across two runs and the original 97 controls
with Benchmark 80. Retain the existing sector, timing and clearance limits.
Inspect the doorway, letter edges and highlights from more than one angle.

The deterministic Python bake draws the original ornament and lettering.
The 1024² linear textile stores pigment variation, gold thread coverage,
cross-thread relief and roughness. The 512² board stores sRGB colour and a
linear lettering mask. AEGIS evaluates a directional highlight using each
pleat normal. Local fill, glazing film and edge wear are approximations.
The offscreen route cannot establish photometric calibration or display cadence.

### Coastal market studies 82–111

This opt-in study extends Benchmark 81. The numbers below describe investigation scope. A rendered example alone does not qualify a production subsystem. Use the exact AEGIS revision from Package.resolved. Run from the repository root with a fresh output directory.

```sh
export MR_REGIONAL_RELIEF=1 MR_REGIONAL_DETAIL=1 MR_COAST_MARKET=1 MR_MARKET_DETAIL=1
export MR_MARKET_SHOWCASE=1 MR_SILK_STUDY=1 MR_SURFACE_STUDY=1
swift build -j 2 -c release --disable-automatic-resolution
.build/release/monsoon-republic --full-world
```

For finish editing, copy market-wood.json and market-stone.json from Assets/District into a separate local directory. Set MR_FINISH_DIRECTORY to its absolute path before launch. Option-R requests both finishes together. A failed reload keeps the prior pair. Scripts/build-counter-tins.py documents the Blender export and offline compiler commands for both original props.

```sh
export MR_SILK_VIEWS=1 MR_SHOP_ROUTE=1 MR_MARKET_WALK=1 MR_REGIONAL_VIEWS=1
newdir=$(mktemp -d) && for mode in control study repeat; do
  on=1
  if [ "$mode" = control ]; then on=0; fi
  MR_SURFACE_STUDY="$on" MR_SURFACE_AUDIT="$on" .build/release/monsoon-republic \
    --regional-survey --output-dir "$newdir/$mode" || break
done
```

Compare all 99 control PNGs with the prior route on the same machine. Require exact study/repeat PNG equality, visible changes in both rooms and rain, at most 25 resident sectors and a median below 33.33 ms for the 38 GPU samples at 1024×576. Inspect walk and traversal tails separately. The audit compares 60 sampled session states over 3,600 ticks and captures native recovery after a spatial upscale when supported. These are offscreen measurements.

| Study | Exercised scope and remaining work |
| --- | --- |
| 82–86 | Two versioned finish recipes, layered deposits, surface normals and image comparisons. Texture residency and compression (84), displaced silhouettes (85) and photographic matching (86) remain open. |
| 87–91 | Local opening light, ambient cube reflection and contact darkening. Exposure, probes and shadows have separate lab checks. Calibrated game exposure, spatial probe interpolation, dynamic GI, traced reflections and cached shadow updates remain open. |
| 92–96 | Two original Blender prop variants cooked through the static compiler. Automatic clustering and LOD, virtual geometry, scan ingestion and GPU instancing remain open. |
| 97–101 | Local mist, drainage response and branch motion in existing weather. No new physical sky, volumetric clouds, persistent water simulation, ecosystem or procedural city generator. |
| 102–106 | Separate engine motion and temporal checks, optional 768×432 to 1024×576 spatial MetalFX comparison and native fallback. Skinned motion, temporal reveal in this scene, automatic scaling, physical camera and HDR display matching remain open. |
| 107–111 | Session snapshots, divergence reporting, paired finish reload, PNG regression and bounded GPU timings. Full state inspection, whole-game determinism, shader and scene reload, independent visual review and physical performance qualification remain open. |

### Seven-district landscape study

Run `MR_LANDSCAPE=1 swift run -c release --disable-automatic-resolution monsoon-republic --full-world` to play. This single launch switch opts into the rebuilt terrain, regional detail and coastal market through the layered finish study. It does not install an app or require access to the reference photos. Omit the switch for normal play.

For a repeatable offscreen check, use the existing survey in a fresh directory.

```sh
swift build -c release -j 2 --disable-automatic-resolution
output=$(mktemp -d) && MR_LANDSCAPE=1 MR_REGIONAL_VIEWS=1 MR_SURFACE_AUDIT=1 \
  MR_SILK_VIEWS=1 MR_MARKET_WALK=1 MR_SHOP_ROUTE=1 \
  .build/release/monsoon-republic --regional-survey --output-dir "$output/study"
MR_LANDSCAPE=1 swift test -j 2 --filter 'LandscapeTests|Regional|MarketSurfaceTests'
```

Use the landscape compiler from the AEGIS working source. It is an offline
authoring tool independent of the pinned runtime package. From the game root,
run `python3 "$AEGIS/Scripts/cook_landscape.py" Configuration/landscape.json Assets/District/Landscape.metal`
where AEGIS points to the engine checkout containing the tool. Review the
generated diff and rerun the survey. No reference art belongs in this bundle.

The game brief uses local X east and Z south with seven overlapping ellipses in
reference order. Match them to the ridge, farms, fort, station, towers, tidal
and port views. These are existing diagnostic cameras and differ from the
concept compositions. The numeric daylight fit comes from corresponding
ungraded frames. To retune, omit daylight, cook, rebuild and capture those
views. Follow the engine's ADR 0203 with the new ungraded pairs.

The north, east and west visual perimeter joins the ten-metre lattice and
carries no gameplay surfaces outside the 6 × 4 km bounds. Distant tree crowns
use the same roots as streamed trees. The static draw uses UV X=2 for
perimeter terrain and X above 500 for a root encoded as (X+4000,Z). The
perimeter and crown batch is tracked separately from streamed sector memory.
The added station hood, ventilator and fittings are exterior details. No new
rail service, flyover, navigable buildings or simulation state is implied.

### Regional architecture and output resolution

With MR_LANDSCAPE enabled the game places three balcony assemblies on each
of eight towers, five screens above the station arcade and a louvre on both
ends of eight warehouses. The game supplies the millimetre patterns in
Configuration/frontage.json. Run
`python3 "$AEGIS/Scripts/cook_frontage.py" Configuration/frontage.json Assets/District/frontage.json`
to regenerate the parts, then repeat the landscape cook for the wall shader.
Missing or invalid assemblies leave the original shells in place.
Use `MR_LANDSCAPE=1 swift test -j 2 --filter 'RegionalFrontageTests|RegionalArchitectureTests|RegionalGroundWindowTests'`
to check dimensions, invalid data, mirrored placement and sector limits.

Add MR_PROFILE_4K=1 to the regional survey command to compare the two
mountain views with spatial MetalFX after the normal native measurements.
Each spatial input gets a warm-up and 24 timed serial commands at 3840×2160
output. Unsupported sizes are reported separately. The final command uses
native resolution again. The 33.33 ms p95 limit is a GPU-only screen.
Use `--compare-spatial-4k` separately for the paired Varsha route.

The window uses its drawable size on the standard Metal queue. Neither
measurement selects a live quality profile or enables the Metal 4 backend.
A live selection needs successful presentation, sufficient memory and a
supported scaler with safe overlapping frame lifetimes.

### Serial resolution experiment

Run `MR_LANDSCAPE=1 MR_ADAPTIVE_RENDERING=1 .build/release/monsoon-republic --full-world`.
Output follows drawable pixels. Recording and presentation replay retain their
existing modes. The live experiment allows one submission in flight. When
supported, HDR MetalFX spatial scaling can lower internal resolution after
four consecutive GPU times over 33.33 ms. The floor is half each dimension.
Only nominal thermal state with low power mode off permits a step back up.
Spatial frames skip native temporal accumulation. A failed scaler is disabled
until resize. This does not select a Metal 4 backend or guarantee a frame rate.

Add MR_ADAPTIVE_RENDERING=1 to the landscape regional survey with
MR_REGIONAL_VIEWS=1. Inspect the 22 tower samples and corresponding start,
middle and end captures. The injected rejection must restore native 3840×2160
on the next frame and remain native when resized. Compare adaptive-restored.png
with adaptive-start.png and adaptive-recovery.png with region-towers.png.
These are serial offscreen measurements on a shared target, separate from
the private-target performance run and physical presentation.


### Regional detail and visibility experiments

Keep the landscape and adaptive flags above for both survey runs. Set
MR_REGION_CULLING=1 for one run and 0 for the other. Use separate empty
output directories. Compare all regular PNGs and all 60 Market state lines.
The static sector CPU test uses separate camera, mirror and depth transforms.
It does not perform GPU occlusion queries.

The tower survey logs 22 adaptive samples plus rejection and resize.
Under continuous overload, check for 4 native samples, 4 at three quarters
and the rest at half size. Within half size expect full, balanced and
constrained detail after each four misses. A different device may remain
native. Serious thermal or memory pressure can lower detail immediately.
Low power mode prevents recovery. The constrained path retains shadow
mapping and storefront bounce while reducing shadow taps, omitting screen
contact and reducing planar reflection size. It also simplifies distant
terrain and thins decorative crowns. Compare adaptive-floor.png with
adaptive-end.png at matching internal sizes. Inspect the logged tiers first.

The current game has no qualified alternate backend receipts. Device support
alone cannot switch the command queue or enable temporal reconstruction.

### Regional GPU draws and reconstruction

The standard launch is unchanged. From a release build run
`MR_LANDSCAPE=1 MR_REGION_CULLING=gpu MR_METAL4_SPATIAL=1 .build/release/monsoon-republic --full-world`
to evaluate static GPU frustum draws and serial half-size HDR input on the
Metal 4 spatial path. The scene and output still use the ordinary queue.
This diagnostic takes precedence over adaptive resolution, uses one frame
in flight and excludes recording and presentation replay. Unsupported
extents or unavailable setup keep native output. Encoding failure retires
the experiment and resumes native rendering on the next frame. A resize
to an unsupported extent requires a relaunch to try the experiment again.

For repeatable offscreen checks, use separate empty output folders.

```sh
output=$(mktemp -d)
MR_LANDSCAPE=1 MR_REGIONAL_VIEWS=1 MR_SURFACE_AUDIT=1 MR_SILK_VIEWS=1 \
  MR_MARKET_WALK=1 MR_SHOP_ROUTE=1 MR_REGION_CULLING=gpu MR_RECONSTRUCTION_STUDY=1 \
  .build/release/monsoon-republic --regional-survey --output-dir "$output/gpu"
```

Repeat with MR_REGION_CULLING=0 and 1 to compare direct and CPU visibility.
Check the GPU pass count, regular view images and 60 Market state samples.
Compare spatial-metal4 against spatial-reference. The nine temporal frames
freeze the simulation, step the camera laterally with jitter and cut back on
the last frame. Compare temporal-0 against temporal-8 and reconstruction-recovery
against region-towers. This explicit study requires both scaler paths. It
must fail when either is unavailable instead of reporting fallback as success.

### Regional rigid motion, detail and Metal 4 scene checks

Add MR_VEHICLE_MOTION_STUDY=1 and MR_MIRROR_STUDY=1 to the survey above.
Capture three fresh directories using these options.

| Run | MR_REGION_CULLING | MR_METAL4_SCENE |
| --- | --- | --- |
| Full geometry control | gpu | 0 |
| Scene backend comparison | gpu | 1 |
| Distance selection | lod | 1 |

Compare full geometry renders pixel by pixel, including quay-mirror
(a forced full-frame wet road reflection). Require positive depth, main
and mirror counts. Compare all Market state lines and review changes from
the third run. Only complete thin metal fittings and the small painted stones and
fixings can drop beyond 125 m from the nearest point of the draw bounds. Check the reported coarse draws
and vertices saved at the regional views checkpoint. These count submitted main-view
draws across sampled frames, not unique geometry or time saved.

Both vehicle resets must clear velocity and the two moving frames must
show motion with a stationary camera. Check vehicle-motion-0 against
vehicle-motion-3. For interactive regional landscape play use
MR_DRIVE_TEMPORAL=1 without replay, recording or MR_METAL4_SPATIAL.
This tests opaque hatchback parts and wheels while driving. Leaving the car,
large camera changes and resizing clear history. Pedestrians, glass and
other vehicles have no independent velocities here.

MR_METAL4_SCENE=1 schedules shadow and contact depth, reflected and
main HDR rendering on supported systems. Compute, temporal scaling and
output still use ordinary Metal. Survey times for this backend span encode
through completion. Do not combine with adaptive resolution, stage profiling
or MR_PROFILE_4K. The interactive path disables adaptive sampling for this
experiment. Keep the default path for ordinary play pending displayed tests.

### Scheduled frame comparison

Keep MR_METAL4_SCENE=1 and MR_REGION_CULLING=lod in both runs of the
regional survey above. Include the mirror and vehicle checks. Use
MR_SERIAL_SCENE=1 for the synchronous control. Omit it for the scheduled
run and set MR_FRAME_OVERLAP=1. Compare every image and Market state
line. Require four pairs of independent tower-camera outputs to match
their individually drained reference images. The overlap test holds two
output commands before committing either. Its duration includes readback.
The ordinary 38-view timing series still drains each frame for capture.

Interactive regional scenes use at most two submitted frames, or one
with driving history. The game skips a submission when all slots are
occupied. It presents only after aggregate completion, discards stale
notifications and recovers on the ordinary renderer after a failure.
Spatial scaling shares the GPU event chain when used with the scene
backend. Standalone spatial scaling retains its serial path. Check native
presentation separately from offscreen image correctness.

### Local sampled market character and wet contact replay

Use an authorized local cast scene with the original rig, packed pigment
and roughness, and matching standing and walking actions. Keep the blend
file, cooked output, logs and captures outside Git. Set BLENDER to the
Blender executable, CAST_SCENE to the absolute source path and ACTOR to
the object prefix. For the manual steps create an empty directory outside
the checkout first and set OUTPUT to its absolute path.

```sh
"$BLENDER" --background --factory-startup --disable-autoexec "$CAST_SCENE" \
  --python-exit-code 1 --python Scripts/bake-market-performer.py -- "$OUTPUT/actor.avp" "$ACTOR"
MR_LANDSCAPE=1 MR_REGIONAL_VIEWS=1 MR_TEA_REALISM=1 MR_PERFORMER_STUDY=1 \
  MR_MARKET_PERFORMER="$OUTPUT/actor.avp" \
  .build/release/monsoon-republic --regional-survey --output-dir "$OUTPUT/survey"
MR_TEA_REALISM=1 swift test -j 2 --filter 'SurfaceStepTests|TeaStudyTests'
```

Repeat the cook to a second filename and compare exact bytes. Inspect the
three walking frames and the market-performer-detail portrait. Require the exit and re-entry check to
pass. Use MR_MARKET_PERFORMER and MR_LANDSCAPE with the regional game
for ordinary playback. The character replaces one background appearance.
The existing route controls motion, avoidance and stopping. The two clips
use 12 samples each. The fitted outfit and shoes are game-authored.
AVP2 stores explicit skin and textile coverage per vertex. Trim, shoes and
accessories stay on the base layer. Check the collar and hands for spill.
Legacy AVP1 keeps the roughness-based wetness estimate. Skin detail is
sampled per vertex. The cook expects head-bound brow and lash polylines
and a packed 1024-square radial iris map. It transfers strand coverage from
the first idle pose. Inspect the portrait for dark rings and UV seams.
This path does not import the source
renderer, live cloth, facial controls or full-resolution shading networks.

The CPU cache remains loaded. Optional GPU parts are staged with the market
sector and released on exit after in-flight references drain. Without the
pack the original cast is used. For a negative control pass a truncated
copy without MR_PERFORMER_STUDY and compare to the original cast. With
MR_PERFORMER_STUDY the same missing character must fail verification.

MR_TEA_REALISM enables synthesized footfalls and moisture transfer on the
supported walking routes. The same contact ID links an audible cue and a
deposited mark when moisture transfers to dry ground. The wet-walk test
checks IDs and positions. A separate synthetic mix test compares signal
energy by distance. Listen separately to assess mix quality.

For a single local verification command after building release, run the
following with OUTPUT set to a new, nonexistent path outside the checkout.

```sh
python3 Scripts/verify-market-performer.py "$CAST_SCENE" "$ACTOR" "$OUTPUT" --blender "$BLENDER"
```

The tool cooks twice, compares hashes, checks the original scene is
unchanged and runs the release survey with four distinct images and
a sector exit and return. Only a successful run writes verified.json.
It records file digests for repeatability. It cannot assess artistic quality.
To try the candidate locally, run the same release with MR_LANDSCAPE=1,
MR_MARKET_PERFORMER="$OUTPUT/candidate.avp" and the --full-world argument.

### Coastal market benchmarks 133–150

Build the pinned checkout with `swift build -j 2 -c release --disable-automatic-resolution`.
Keep each run in a new local directory. The ordinary game entry remains
`MR_LANDSCAPE=1 MR_REGION_CULLING=lod .build/release/monsoon-republic --full-world`.

```sh
output=$(mktemp -d)
MR_LANDSCAPE=1 MR_REGION_CULLING=lod MR_TEA_REALISM=1 MR_REGIONAL_VIEWS=1 \
  MR_MARKET_WALK=1 MR_MARKET_CONTROLS=1 \
  .build/release/monsoon-republic --regional-survey --output-dir "$output/market"
MR_LANDSCAPE=1 MR_REGION_CULLING=lod swift test -j 2 --filter 'MarketMipTests|MarketStreetDetailTests|MarketSurveyImageTests|RegionalMarketTests|RegionalGroundWindowTests'
```

- **133**. Use the follow camera throughout the 60-tick walk. Check all
  camera positions against a body proxy with 10 cm clearance. The four
  walk exports and two fixed storefront views must have at least 4% neutral
  pavement candidates in each outer bottom ninth. Keep this screen-space
  check specific to these landscape views. Inspect every image for partial
  occlusion. For an attended, unlocked Mac, adding `MR_MARKET_PRESENTATION=1`
  briefly shows one corner panel during the survey. Require 30 positive
  callbacks and 29 intervals at a fixed 1024×576 drawable. Submission is
  deliberately serialized. These intervals cannot certify gameplay throughput.
- **134–136**. Compare `MR_MARKET_MIPS=compact`, `full` and `baseline` in
  separate runs. The budget covers logical mip payload for four maps.
  The mineral slopes contribute to filtered roughness. R8 masonry uses
  the same world scale across tiers. All texture channels are preserved.
  Check lower-detail painted sectors for retained balconies and lamps.
- **137–141**. Check moving contact darkening, local bounce, glass, pavement
  cracks and stained plaster. The optional local cast flags above enable
  the baked heel and toe check for the known shoe layout. Compare the
  rain view with the disabled planar pass. Require at least 64 changed
  pixels and fewer than a quarter of the frame. Wet surfaces retain the
  capture after rain stops. Dry surfaces must release the pass. This
  is a local projection, authored irradiance and SDR surface treatment.
- **142–148**. Inspect planting bed sediment and loose stones, tapered
  palms, backlit fronds, distant cloud and mist layers, shower rings, river
  and coastal water and recessed displays. Use the tidal, rapids, ridge,
  arcade, drying and dry views. These are bounded shading and geometry
  techniques. Full fluid transport, computed scene-wide indirect light,
  HDR display qualification and navigable interiors behind closed glazing
  remain separate.
- **149–150**. Exercise all eight bays, compare the placement prefix after
  eviction and reload, and check the resident sector anchors change from
  20 to 21 and back on opposing controller walks. Inspect the seam captures
  for gaps and popping. Keep the 8 MiB per-sector vertex limit and the
  existing 25-sector window. These short walks do not qualify a city-scale
  endurance run.

### Regional environment

Start the landscape with the same `--full-world` command as the market.
The named sites and home indices stay fixed. Extra exterior shells are part
of the static landmark draw. Balconies and roof fittings stream with their
owning sector. Check the full building list for camera and vehicle clearance,
as well as the sector-local pedestrian check. These dwellings have no interiors.

The game owns the layout, settlement rules, tree silhouettes, art direction
and 10 m ground-cover field. Its generated shader includes the AEGIS landscape
functions. The Swift package pin alone does not identify the offline tool.
When recooking, record the engine template and generated shader hashes, then
compare the bytes before replacing an asset. Use an engine checkout that
implements `terrain_surface`, `cloud_uv` and `wind_chop`.

```sh
output=$(mktemp -d)
python3 "$AEGIS_CHECKOUT/Scripts/cook_landscape.py" Configuration/landscape.json "$output/Landscape.metal"
cmp "$output/Landscape.metal" Assets/District/Landscape.metal
shasum -a 256 "$AEGIS_CHECKOUT/Scripts/Landscape.metal.in" Assets/District/Landscape.metal
MR_LANDSCAPE=1 MR_REGION_CULLING=lod swift test -j 2 --filter 'LandscapeTests|RegionalAtlasTests|RegionalCanopyTests|RegionalInfillTests|RegionalRoofscapeTests|RegionalTerrainSurfaceTests|RegionalGroundWindowTests|RegionalDetailTests'
swift build -j 2 -c release --disable-automatic-resolution
MR_LANDSCAPE=1 MR_REGION_CULLING=lod MR_TEA_REALISM=1 MR_REGIONAL_VIEWS=1 \
MR_MARKET_WALK=1 MR_MARKET_CONTROLS=1 .build/release/monsoon-republic \
  --regional-survey --output-dir "$output/survey"
```

Inspect the ridge snow and silhouettes, the valley crop boundaries, the hill
fort and terraces, station canopies, coastal roofs and market, estuary crowns,
harbour water and loading sheds. Compare the same views at fixed quality
before and after each art change. Check both streaming directions. Keep
survey images local. This route measures offscreen rendering. It cannot
demonstrate presentation cadence, visual parity with reference photographs
or continuous traversal of every parcel.

### Regional coast, terrain and trading districts

Use the same pinned runtime and landscape cook above. Start the regional
game with `MR_LANDSCAPE=1 MR_REGION_CULLING=lod MR_TEA_REALISM=1
.build/release/monsoon-republic --full-world`. Run the survey in a fresh
directory and keep the quality flags, camera, game revision and device fixed.
Add `MR_REGIONAL_TRADE_VIEWS=1` to include the siding, stepped market,
gantry and flyover. For an opaque pipeline comparison use
`MR_REGION_SHADING=unified` to disable the optional specialization. The
unified pipeline is also the fallback when specialization fails.

Run the regional tests with and without the landscape flags. Include
`RegionalEcologyTests`, `RegionalFlyoverTests`, `RegionalPromenadeTests`,
`RegionalTradeTests`, `RegionalRoofscapeTests` and `LandscapeTests`. Check the
ground batch ceiling (8 MiB per sector), both window crossing directions,
static occupancy, terrain contacts and the 36,000 vertex total budget for
trade scenery. The flyover deck is decorative. The siding, crane and stalls
add fixed scenery and do not simulate transport or trade.

The mineral sheet supplies slope, pigment and roughness. Inspect its loaded
mip level on the target device. Daylight contrast and offset were adjusted
by eye from 1.52 and −0.65 EV to 1.32 and −0.38 EV at the same pivot. This
change is independent of the reference fitter. Compare the same windows
and pavement in daylight, rain and dusk.

The regional roof field covers 1,500 × 1,000 four-metre cells, with a
6,000,000 byte RGBA8 payload and a similarly sized temporary CPU grid. At
most 1,024 static stamps are accepted. Height uses whole metres from −7 to
247. Reject oversized, out-of-map and unrepresentable stamps. Four horizon
samples approximate diffuse colour and sky visibility. Five sun samples
extend coverage near the shadow boundary and three probes supply nearby
colour for glazing. The field cannot represent covered passages or moving
objects. If it is unavailable, retain local shading and shadows. Check for
leaks at roof edges and for changes while the terrain window moves.

### South arcade materials and detailing

Use the regional launch command above. See [the street art sources](Art/Materials/coastal-arcade/README.md)
for texture reproduction. Run `RegionalArcadeSurfaceTests`, `RegionalArcadeCraftTests`,
`RegionalMarketFoliageTests`, `RegionalMarketTests`, `SilkDisplayTests` and
`RegionalGroundWindowTests` in the enabled configuration. Retain the ordinary
game tests with the regional flags unset.

Compare the arcade, shopfront, market, wet road, mirror-off, drying and dry
frames plus walk frames 0, 20, 40 and 59. Check the whole row for lettering
orientation and upper room alignment. Walk through both shop doors and
inspect the clearance under the brackets. Check tiling at the drain and
both directions over the sector boundary. A static view cannot establish
motion or display pacing.

The optional maps use 13,981,008 logical mip bytes. Require a unified device
and at most 1/256 of its recommended working set for this set. Keep this
budget separate from room and sign textures, sector geometry and the
existing mineral tier. For a control run, add `MR_ARCADE_SURFACES=baseline`.
Lettering and geometry remain in this control. Compare regular Metal GPU
timings separately from Metal 4 encode-through-completion measurements.

### Regional world benchmarks 154–180

Use the pinned AEGIS checkout in Package.resolved to cook
`Configuration/landscape.json` twice with `Scripts/cook_landscape.py`.
Compare both outputs with `Assets/District/Landscape.metal`. The shipping
resources are self-contained. The Python and Swift cooks run offline.

Run the ordinary game tests with the flags unset. For the landscape use the
market survey command above with the same camera path and weather sequence.
Run the release tests in this environment too. Keep all captures local.

```sh
export MR_LANDSCAPE=1 MR_REGION_CULLING=lod MR_TEA_REALISM=1 MR_DISTRICT_DETAIL=1
swift test -c release -j 2 --disable-automatic-resolution --build-system native
out=$(mktemp -d)
game=.build/arm64-apple-macosx/release/monsoon-republic
export MR_REGIONAL_VIEWS=1 MR_MARKET_WALK=1
MR_MARKET_CONTROLS=1 "$game" --regional-survey --output-dir "$out/world"
MR_DISTRICT_DETAIL=0 MR_MARKET_CONTROLS=1 "$game" --regional-survey --output-dir "$out/ordinary"
MR_REGIONAL_TRADE_VIEWS=1 "$game" --regional-survey --output-dir "$out/trade"
MR_ADAPTIVE_RENDERING=1 "$game" --regional-survey --output-dir "$out/adaptive"
```

| Benchmarks | Inspect at the same time of day | Scope and limits |
| --- | --- | --- |
| 154–155 | Market and tower facades, shadow edges and sheltered shopfronts | Short-range and district roof samples for sky visibility and colour return. Existing contact depth. No path-traced GI. |
| 156–157 | Compare bright cloud edges, distant silhouettes and the valley floor | Sun attenuation and shallow atmospheric scattering share the weather inputs. |
| 158–159 | Pass and ridge, especially snow on shelves and shaded gullies | Oblique strata, frost masks and surface normals. Walking heights stay fixed. |
| 160–161 | Forest edge, scrub, palms and near rushes | Layered silhouettes and footprint-filtered shading. Check near and reduced detail. |
| 162–163 | Upper rapids, offshore water and both breakwaters | 25 authored outcrops, advected foam and depth-dependent wave fronts. No fluid dynamics claim. |
| 164–165 | Tidal margin and planted terraces | Silt, wrack, wet shoreline and crop bands. The roof field suppresses planting on occupied lots. |
| 166–167 | Wet and dry asphalt, bay stripes, kerb paint and refuge edges | Filter repairs and aggregate with distance. Check paint against the walking triangles. |
| 168–170 | Tower glazing, roof profiles, upper rooms and peeling plaster | Inspect window depth and wall repeats during camera movement. Distant housing remains exterior only. |
| 171–175 | Flyover bearings and lights, fort ornament, station crossing, freight roof, drains and lamps | Static site detail. Check the rail and road clearances and lot ownership. The elevated road remains scenery. |
| 176–178 | Dusk yard, wet mirror, mirror disabled, drying street and dry street | Rain film, reflections and shallow mist use local approximations. Compare both sector-crossing directions. |
| 179–180 | Tower cut, moving car, reconstruction refusal, overlap and adaptive recovery | Check the actual output, texture tier and timing domain separately. Physical display checks remain independent. |

Enable the district study with `MR_LANDSCAPE=1 MR_DISTRICT_DETAIL=1` for
`--full-world` or `--regional-survey`. This adds oblique terrain and surf
shading, a second local roof gather, detailed window trim, extended plaster,
road patches, loading apron materials and yard reflections. Without this flag
the landscape keeps its lighter material path. Both include the new geometry.
Do not roll out the study based on a still frame. Its walk and traversal times
must be compared with the earlier build on the same machine.

The existing solid pipeline is restricted to the renderer's known opaque
finishes. Keep foliage, actors, water, terrain and glass on the ordinary
shader path. On the standard 1024 × 576 offscreen run, record 38 regional GPU
samples and 60 walk samples. Flag p50 or p95 increases over 10% against the
matched previous build. Check the 425 MiB Metal allocation and 8 MiB ground
batch limits separately. The ground budget covers one sector.

For the Metal 4 comparison, omit market controls and adaptive rendering.
Select the same texture tier in both runs. The optional `overlap` tier keeps
complete chains starting at level 2, with 29,709,651 logical bytes across
four maps. It sacrifices the finest two levels. Scheduling by itself never
changes this choice. Compare the ordinary `compact` level 1 separately.

```sh
export MR_METAL4_SCENE=1 MR_RECONSTRUCTION_STUDY=1 MR_VEHICLE_MOTION_STUDY=1
export MR_MARKET_MIPS=overlap
MR_SERIAL_SCENE=1 "$game" --regional-survey --output-dir "$out/serial"
MR_FRAME_OVERLAP=1 "$game" --regional-survey --output-dir "$out/scheduled"
```

Require the four overlapping pairs to match the drained frames and compare
the serial and scheduled images. Compare temporal frames 0 and 8 and the
vehicle reset frames. Keep the encode-through-completion measurement separate
from ordinary Metal GPU times. These checks cannot establish display cadence,
stable 4K gameplay or visual parity between texture tiers.

## Dense Coast playtest

The original region remains the source atlas. `MR_DENSE_COAST=1` selects
a 2,000 m square from (400, −1400) to (2400, 600) in east/south metres.
The near window is clipped at the boundary. Distant terrain continues
beyond it. The new market neighbourhood runs from (1060, 162) to
(1310, 412). Unset the flag to return to the original regional game.
The bungalow and Varsha quarter remain separate entry points.

Use a fresh output directory for each run. The camera route is offscreen.
The playable mode uses the same session, map selection, ground and
renderer through `--full-world`.

```sh
swift test -j 2 --disable-automatic-resolution
MR_DENSE_COAST=1 swift test -j 2 --filter 'DenseCoastTests|RegionalMarketEntryTests|RegionalMarketVergeTests'
swift build -c release -j 2 --disable-automatic-resolution
game="$(swift build -c release --show-bin-path)/monsoon-republic"
out="$(mktemp -d)"
export MR_LANDSCAPE=1 MR_TEA_REALISM=1 MR_DISTRICT_DETAIL=1 MR_REGION_CULLING=lod
export MR_REGIONAL_VIEWS=1 MR_MARKET_WALK=1 MR_MARKET_CONTROLS=1
unset MR_DENSE_COAST
MR_COAST_VIEWS=1 "$game" --regional-survey --output-dir "$out/original"
MR_DENSE_COAST=1 "$game" --regional-survey --output-dir "$out/coast"
MR_DENSE_COAST=1 MR_ARCADE_SURFACES=baseline "$game" --regional-survey --output-dir "$out/fallback"
```

Compare the same seven cameras in both layouts. Check approach, promenade,
rainfront, crossing, lanes, quarter and palms. Look for obstructed junctions,
low floating fittings, duplicated roofs and ground that tilts under fallback
materials. The north approach must reach 25 sectors and the market must
use 20. Keep the existing 8 MiB per-sector upload limit and compare the
highest sampled Metal allocation to 425 MiB. These are completed frames
after temporary resources drain. They do not measure transient allocations
or display cadence. Compare the 60-sample market walk separately from the
original region's 38-sample traversal, which leaves the compact map.

The compact survey tests a new session, a short on-foot approach from
outside boarding range, car entry, forward travel and an in-session reset.
Inspect the first and last images for parity. Door access at both old shops,
the clipped sector union, unique buildings, walking clearance, map controls
and lot budgets are tested separately. The new shopfronts are closed. A
bearing can lead past obstacles and does not imply a navigable route.
