# V14 residents of Varsha Quarter

Dev and Ritu are private game derivatives of the supplied Monsoon Republic V14 workbench.
The exporter checks the exact workbench checksum. Ritu’s playable street mesh uses a 256 × 256 clothed base-color bake and twelve samples each of idle and walk. Her previous stationary mesh and placement are retained as authoring history. Dev's shop mesh in Assets/District uses a 256 × 256
sRGB bake, his original groom, brows and eye geometry. A separate millimetre-quantized
vertex stream stores twelve samples each for idle, walk, bench seating and greeting.
Bench seating uses the delivered frame 81 with shoes aligned to their standing location.
Units are metres. The unmodified V14 authoring original stays outside the repository.

On the authoring Mac, run from the repository root:

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  "$HOME/Downloads/Monsoon_Republic_NPC_Workbench_V14.blend" \
  --python-exit-code 1 --python Scripts/export-v14-street.py -- Dev Ritu
python3 Scripts/build-varsha-street.py
```

The second command uses only Python’s standard library. It adds the shop fittings and lanes to the existing route mesh, then groups
opaque draws by material. The assembled resource must fit the pinned engine's 4,096 vertices,
4,096 triangles, 16 materials and 768 KiB pack limits. The archived Dev.mesh.json here is the former stationary street-distance derivative. Both Dev and Ritu draw separately so their motion and collision share the same session state.

Kavya and Dev use an opaque groom undercoat with raised, tapered locks. The Blender exporter fits the locks to each original groom surface. Short front sections end on the corresponding head mesh. Kavya’s plait follows slices through her original pony fibers, and the cloth yoke, rear pleat and chest flap come from her fitted overshirt. The hair stays attached to the head throughout locomotion, greeting and seating. Each iris has a continuous shallow cap fitted to its original outline so gaps in the reduced mesh no longer expose the eye white.

To regenerate this pair, use the same background Blender command above with `-- Kavya Dev`. Then run it with `--python Scripts/build-kavya-outfit.py -- Kavya` to refit the cloth. Inspect `idle`, `face-close`, `sprint`, `dev-seated`, `dev-welcome`, `driver-latch-study` and the matched daylight/evening threshold frames from the packaged replay. The close view makes any overly broad highlights or straight hairline edges easy to see.

### Tea Shift character comparison (1.4.0, build 14)

The gym screenshot shows a distinct brow, eye opening and cheek plane under one light. The night motorcycle screenshot shows the separation of a jacket, shirt and bent trousers by their edges and reflections. These prompted a local pigment and roughness study on Kavya’s own V14 head and a separate woven work shirt and apron for Dev. The screenshot of the pair shows two faces remaining legible at different angles and distances. Dev now turns his head slightly as he greets Kavya from his existing doorway position. All shipped character art comes from the original V14 workbench and the game’s own authoring scripts. [Lucia Caminos 01](https://www.rockstargames.com/VI/_next/static/media/Lucia_Caminos_01.0a7yqvewctkfp.jpg) · [Lucia Caminos 03](https://www.rockstargames.com/VI/_next/static/media/Lucia_Caminos_03.14xgd2y_ymmeg.jpg) · [Jason and Lucia 01](https://www.rockstargames.com/VI/_next/static/media/Jason_and_Lucia_01.0naeahss9-1x6.jpg)

The earlier video review at 9:54 showed independent activity in a shared space. At 16:54, differences in cloth volume, skin and hair remained readable on moving bodies. The shopkeeper’s shirt, apron hem, pocket and tapes follow his own seated, walking and greeting samples. Kavya counterbalances her shoulders over each step, and her braid has a short baked lag below the nape. Neither feature drives the simulation. [Social movement at 9:54](https://www.youtube.com/watch?v=tJbzMqJGH4k&t=594s) · [Materials in motion at 16:54](https://www.youtube.com/watch?v=tJbzMqJGH4k&t=1014s)

Use the background export command above with `-- Kavya Dev`, then run the outfit script separately with `-- Kavya` and `-- Dev`. Run `python3 Scripts/build-kavya-complexion.py` to regenerate the 128 × 128 map. RGB encodes an sRGB pigment multiplier with linear 0.5 as neutral. Alpha encodes linear roughness. Sample coordinates come from Kavya’s bind head in metres, so the markings follow her movement. Eyelid closure uses an animated mask on the original eye surfaces. The original face has limited geometry and has no speech animation.

Compare the packaged `--district-frames` captures at `face-close`, `face-blink`, `face-reopened`, `walk-a`, `walk-b`, `sprint`, `dev-seated`, `dev-walk-b` and `dev-welcome`. The `walk-b-daylight/evening` and `threshold-daylight/evening` pairs hold the camera and character poses fixed across lighting changes. The blink observation advances a copy of the session so every subsequent control pose retains its original timing.

Kavya’s walking, running, sprinting and crouch-walking clips use separate stance and swing paths. The bake solves the knee from the original thigh and shin lengths, brings the shoe tracks inward, and rolls each foot from heel contact toward toe-off. The foot rises and the knee folds during swing. In crouch, squat and landing compression, the knees bend over planted soles. The airborne pose points the toes at takeoff and lifts them as Kavya prepares to land.

Rebuild the paired body and outfit streams with the Kavya export commands above. Each gait uses 12 samples. The cycle distances are 1.22 m for walking, 2.06 m for running, 2.60 m for sprinting and 1.10 m for crouch-walking. The playable simulation advances the cycle by distance actually moved after collision. The bake keeps the active heel or toe planted through ankle roll. The pelvis moves toward the supporting leg while the shoulders and hands follow through.

The same export writes two `.feet` resources for the curb fit. The body pack records
the hip, knee, ankle, heel and toe in each baked sample and the original leg weights.
The outfit pack uses its barycentric binding to carry those weights. The game probes
the city pavement and regional terrain under the heel and toe, bounds ankle pitch on slopes and
uses AEGIS's local two-bone solve to correct the leg. Each support foot retains a
ground reference through a turn. The correction eases out at toe-off and limits
how far the leg reaches during a reversal. Straight travel on flat ground uses
the baked pose. The skin and the foot solver sample the same bounded curves.
Use the straight and turning sequences in `--locomotion-frames` to inspect the result.

The source rig has one bone per hand. Before applying the wrist pose, the
offline bake curves four finger tracks around three fitted joint locations.
Each track has a different bend and timing. During a stride, fingers on the
forward and trailing hands relax and curl at opposite phases. The fitted palm
and webbing carry the transition into each finger. The thumb follows the hand
and has no independent opposition control on this mesh.

The upper arm swings opposite the foot on the same side. Elbow and wrist
rotations follow it at different times, and the ankle relaxes during swing.
The serving, squat, airborne, latch and landing samples retain their authored
hand shapes. Kavya's seated sample fits her original arm and hand geometry to
the hatch steering rim, using a wheel-relative offline fit and a small seated
sleeve clearance. Split skin vertices share one fitted position and normal.
The reduced rig has one bone per hand. The seated bake curls the finger mesh around the rim and rotates the thumb skin toward the palm at its base.
To reproduce the body and outfit from the approved V14 workbench, run the
export commands above with `-- Kavya`. The seat fit is tied to the dimensions
in `Scripts/build-quarter-car.py` and the driver anchor in `DriverEntry.swift`.
Recheck the grip and sleeves if either changes.
The seated body and outfit streams store the steering poses in clip 5. Frame
zero is the neutral grip. Frames 1–5 advance in 9° steps around the wheel
axis, and frames 11–7 step the other way. Frame 6 duplicates the positive
lock. Both hands follow the same wheel rotation. The elbows and sleeves
follow their own fitted motion, and steering changes no lower-body joint.

The bake records the current lumbar, neck and skull pivots in `kavya.look`.
The final two lanes of each eight-byte `.feet` skin row carry the original
neck and skull influences. The fitted shirt uses their barycentric weights and
the braid follows the skull through the full turn. The skull starts a glance
before the lower neck catches up. As Kavya changes direction or brakes, the
two joints respond to the actual turn and acceleration. During steady travel
the skull takes up part of each step’s sideways tilt and nod around that
pace’s average posture. Inspect the `look` and `turn` sequences from the
packaged `--locomotion-frames` replay for the front and three-quarter views.

The regional roster uses seven additional derivatives of the same original clothed V14 source, with bounded idle/walk vertex poses. Run the existing background Blender exporter with `-- Idris Elena Mahesh Lin Bisi Omar Sofia`. The exporter checks the original workbench SHA before reading the actors. The private game stores only the baked runtime meshes, poses and original generator. Role equipment is bound to the chest or pelvis before pose baking. No new body master or reference image is packaged. Regional roles draw on the approved City & Heritage and Coast, Rail & Highlands concepts. Kavya and Dev retain their existing identities.

In build 42, the overshirt collar follows the base of Kavya’s neck instead
of cutting a flat edge through the shoulders. The shoulder cap fits closer
to her body and the back yoke uses a shallow stitched seam. Rebuild only
the outfit with `Scripts/build-kavya-outfit.py -- Kavya` after loading the
approved workbench in background Blender. The body, inherited joint
weights, steering clip and shoe contacts remain as authored in V14.
Kavya’s existing groom undercoat and raised locks retain their geometry.
Their highlights follow the U and V directions of their respective hair
textures.


The bungalow uses a green-dress variant of the original bundled Elena model. The
dress geometry and material are generated from a game-authored garment profile.
It reuses the base mesh’s idle and walk poses with torso-driven cloth motion.
Generate it with `python3 Scripts/build-elena-green-dress.py` and verify it with
the same command plus `--check`.
