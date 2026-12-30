# Monsoon Republic

Native macOS game project built on [AEGIS Engine](https://github.com/mehul0810/aegis-engine). The standard installed macOS app opens the regional world. The default direct CLI development scene is Kavya’s bungalow and its bounded front and back gardens. The preserved larger playable region spans 6,000 m east–west and 4,000 m north–south. Varsha Quarter remains its detailed 500 × 500 metre coastal district. The original bootstrap district remains available for regression tests.

On Apple Silicon with macOS 14+ and Xcode/Swift 6:

    swift test
    swift run -c release monsoon-republic
    swift run -c release monsoon-republic --smoke
    swift run -c release monsoon-republic --full-world
    swift run -c release monsoon-republic --varsha-quarter-250m

Use the [Varsha pin comparison](TESTING.md#varsha-pin-comparison) when updating AEGIS.

For a standard local package, use a trusted clean checkout and a new directory
outside it. Save the JSON output outside the checkout as well.

    python3 Scripts/package_preflight.py --standard /tmp/monsoon-standard > /tmp/monsoon-receipt.json
    swift test -c release --filter BungalowSocialTests

The preflight checks the locked build, engine checkout, compiled graphics revision,
signed package metadata, arm64 deployment target, bundled resources and offscreen
`--smoke` launch. A receipt with `modifiedCheckout` set describes a local candidate.
The direct packager alone does not certify the pin. See [architecture](ARCHITECTURE.md).

The engine dependency is pinned to an exact remote revision in Package.swift; no adjacent checkout is necessary. Keep source checkouts adjacent when working on both, and update the checked-in revision and lockfile only after testing the candidate engine. GitHub-hosted CI is not enabled on this game repository; verify changes locally before pushing.

## Bungalow development scene

The default launch starts Kavya in front of a single-storey home. Walk through the
central hall to the living room, kitchen or bedroom. The en-suite opens from
the private vestibule beside the bed. Both the vestibule and the living room
have routes to the pool garden. Walk up to an accessible pool edge to enter.
The HUD shows available keys when Kavya is within reach. **E** starts the primary action, **Q** selects an alternate, and **G** opens a door or uses a fixture when it has its own prompt. A blocked door stops until Kavya moves clear. **H** shows the key guide. **R** resets the bungalow scene.

Beside the bed, press **E** to sit or **Q** to sleep. Beside the sofa, **E** sits and **Q** takes the relaxed corner seat. At the pool, **E** enters, **WASD** swims, and **E** returns Kavya to the entry side. **E** also finishes other routines.

Use **WASD** to walk. While moving, hold **L** to jog, **Option** to run or **Shift** to sprint. **Space** hops and **Shift+Space** makes a higher jump with a knee tuck. Press **J** for a standing stretch. With the authored character pack, **6** bends forward, **7** bends backward, and **8** lowers Kavya onto her hands and knees. Press the same key again or move to return to standing.

The bladder meter rises one percentage point every five seconds while walking or resting, and every second while running or sprinting. Press **E** at the toilet at any urge level. From **20%**, **T** starts relief elsewhere or queues it after leaving the current activity. Above **50%**, a pale yellow stream increases with the starting urge. At **100%**, an accident wets the ground and any worn bottoms. **K** cleans a nearby wet spot and **Y** at the wardrobe changes wet items for dry ones.

Kavya lowers her worn bottom layers to knee height to use the toilet or crouch for bladder relief. Both layers come back up as she stands. During a shower she sets worn layers aside and restores them afterward. The local character pack supplies the poses, fabric motion and tracked hand positions.

Idris, Elena and Mahesh each walk their own route near the road. Approach a neighbor, face them and press **E** to talk. After three conversations with the same person, **I** invites them into the bungalow. Visitors use the front entrance, find a seat on the living room sofa when the path is clear, and stand to greet Kavya over tea. Outdoors they adjust their rain layer and pick up their pace as the rain intensifies.

Face the book from the east side of the living room coffee table and press **M** to pick it up. Return to the same spot and press **M** to put it down.

When a neighbor is in focus, the HUD shows their name and relationship with Kavya. Press **N** to choose a line or select **Write your own…**. The offline text input understands short compliments such as “I like your outfit.” The recipient can bring up that outfit on a later visit. Use the named choices for friendship, dating, and relationship decisions. Neighbors can ask to drop by and wait for you to accept with **I**.

Bungalow activities, relationships, and outfit memories save locally in `~/Library/Application Support/Monsoon Republic/bungalow-relationships.json`. **R** restarts the scene while preserving them. If a save cannot be read or written, the HUD reports it and the current session keeps its changes in memory.

Press **O** to see activities where Kavya is standing. The veranda, garden pots, living-room table, bedroom and hall each have their own choices. Taking a garden photo or an agreed portrait places it in the living-room frame. The record and fictional cricket radio are generated locally. Turn the radio off or change its volume in the same menu.

Face Elena and press **N**, then choose **Write your own…** and enter *I like that green dress on you.* The dress has its own memory, and Elena can bring it up on a later visit. A comment about a photo asks for clarification.

During a close moment, **Esc** pulls back in the story. **Space** skips the presentation of an agreed story scene. **O** shows choices when someone is waiting for an answer. Close moments are narrated on screen. The bundled NPC models use idle and walking animations.

To host a guest, face them inside and press **B** to offer tea. The same key picks optional mint from the front planter, fills the kettle at the kitchen tap, and starts it at the hob. When the tea is ready, collect it and bring the tray back to your guest. Their reply depends on who is visiting and what you brewed. **Space** or **Esc** skips the welcome or handoff scene. To make a cup for yourself, start at the sink. Press **U** when “Put tea away” appears to cancel preparation, or clean up at the sink after drinking to start again.


| Place | Activities |
|---|---|
| Living room | Sit on the sofa, relax in its corner, or switch the TV on or off |
| Kitchen | Wash dishes at the sink, cook at the hob, and eat the prepared meal |
| Bedroom | Sit on the edge of the bed, lie down to sleep, fold the runner, and slide the wardrobe door |
| En-suite | Use or flush the toilet, wash hands at the basin, and take a shower |
| Backyard | Enter the pool, swim, and climb out |

Face the bedroom wardrobe and press **E** to change clothes. Keys **1–5** remove or put back individual layers. **↑/↓** select a layer and **←/→** cycle through its available styles. **Esc** returns to play. Kavya sets aside her shoes when sleeping, showering or swimming. The wardrobe includes distinct knit and woven finishes. The authored character pack adds a tailored waistcoat and denim shorts with their own meshes. [Hunkemöller cotton camisole](https://www.hunkemoller.co.uk/cotton-cami-green-205136.html) · [Hunkemöller loungewear](https://www.hunkemoller.co.uk/loungewear/lounge-pants)

Press **F** while standing to preview Kavya’s neutral expression, smile, blink and glance using **1–4**. The local Blender pack supplies her eyes, animated body, fitted garments, and the original face and body colour and bump maps. Baked damped springs add up to 8 mm of secondary motion at the outer hems. Hanging garments use a separate cloth simulation. The regional route is available with `--full-world`.

To rebuild the private player, open the artist’s `Kavya.blend` in background
Blender using the command in `Scripts/export-bungalow-kavya.py`. Set
`MONSOON_KAVYA_HOME` to the exported directory for a development run, or
`MONSOON_PACKAGE_KAVYA_HOME` when running `Scripts/package-macos.sh` to include
the pack in a local app. The binary, manifest and optional skin texture file stay local. Checkouts without the pack use the bundled character.

For offscreen room and fixture inspection images, run
`monsoon-republic --bungalow-frames --output-dir NEW_DIRECTORY`. Use
`--bungalow-4k` in place of `--bungalow-frames` for 3840 × 2160 images.

## Varsha Quarter on Mac

The regional route defaults to the fitted twelve-character skeletal cast
using the bundled, game-ready runtime packs. Each character has its own
fitted body, clothing shells, shoes and a common 52-joint semantic rig: the original 22 body joints and 30 articulated finger joints.
The game retains the original mapped materials, refined street and canopy
geometry, and the native-first AEGIS adaptive rendering session. On supported hardware the
session can choose spatial MetalFX while retaining full output size; it
continues to use native rendering when reconstruction is unsupported or
unnecessary. The new engine's AgX scene-referred output and rate-limited
room/daylight exposure are used on the ordinary regional route. HD output
(through 1920 × 1080) targets 60 FPS and larger output targets 30 FPS. Subtle
HDR bloom is admitted only after sustained GPU headroom at full detail;
it drops immediately on pressure, low power, heating or budget misses.
Use `MR_REGIONAL_AGX=0`, `MR_REGIONAL_EXPOSURE=0`, or `MR_REGIONAL_BLOOM=0`
for matched reference captures; `MR_REGIONAL_BLOOM=1` enables its bounded
diagnostic trial. In the regional route, AEGIS weather consequences reduce
acceleration, braking and steering grip on wet roads, with a residual
surface-rain audio bed that follows the same wetness as reflections.
Lowland haze blends in a quarter of the extra fog density from AEGIS
when the air thickens. At Sagar Harbour, Idris finishes his turn under
the quay roof and waits there if the rain is heavy. Approach him and
press **E** to hear why. He resumes his inspection as the shower eases,
even if you leave the harbour and return.

In ordinary regional play, AEGIS SurfaceStep drives synthesized stereo
footsteps from walking, running and landing contacts. Roofs and awnings
keep fresh contacts dry, while wet shoes carry moisture briefly indoors.
Enclosed rooms add short AEGIS stereo reflections to footsteps, rain and
the tea tap. The delays approximate the room’s shorter span and diagonal,
with at most 100 ms of history. Open-sided shelters keep the direct sound.
Nearby pedestrians trigger sounds when accepted movement crosses a half
cycle of their walk animation. AEGIS AudioCueRuntime selects from eight
synthesized wet and dry stone impacts. Up to four pedestrian voices can
play within eight metres, separately from the player. Crossing a room
boundary attenuates the sound. The model does not trace sound through walls.
Footfalls use a stone sound across the region until terrain materials are
available at each foot. The bungalow and recorded routes retain their own
audio behavior.

A deliberately asset-free checkout without the manifest uses the
previously shipped cast; incomplete or invalid installed packs are rejected.
For diagnostic comparisons, `MR_REGIONAL_SKELETAL=0` restores the prior
photo/vertex cast, `MONSOON_PHOTO_CAST=0` restores the legacy
regional cast, `MR_REGIONAL_VISUALS=0` restores the reference daylight grade,
`MR_ADAPTIVE_RENDERING=0` disables adaptive play, and `MR_REGION_CULLING=0`
disables the ordinary route's conservative world culling. Offscreen adaptive
benchmarks remain explicitly enabled with `MR_ADAPTIVE_RENDERING=1`.
The default bungalow scene and its save profile are unchanged.

Regional character movement uses measured travel distance, AEGIS
`PlanarVelocity` for acceleration/braking, `DampedResponse3` for smooth
gait transitions and individual NPC pose clocks, and the existing
`TwoBoneReach` contact correction for the player. Short strides and pivots
advance a bounded gait phase; a stopped actor no longer advances its walking
clock, while its individual idle motion continues. Walk/run/sprint speeds are
1.25/2.75/4.20 m/s, with a slower 0.85 m/s crouch in the regional game.
The fitted regional cast retargets captured walk and run/jog motions through
AEGIS SkeletalClip, blends joint-local transitions and fits the ground-facing
ankles with AEGIS two-bone IK. Heel and toe samples use deterministic
tie-breaking on flat shoe edges. For slow grounded motion with both soles
near the floor, AEGIS fits the ankles together with up to 15 mm of pelvis
drop. If the pair cannot fit, the independent leg corrections still apply.
The supplemental turn, crouch, jump, seat and
gesture clips are authored or derived, not claimed as captured motion. Fitted
clothing has independent shells, seams, shoe geometry and shared textile/leather
PBR maps. Exposed skin retains more source geometry and uses 1024-pixel skin maps; iris geometry has its own pupil/iris material. AEGIS shapes both hands in each fitted wrist’s rest frame at load time.
Idle, walk and run blend these procedural poses with the gait cycle. The
fingers return to their bind pose during full gestures, crouching, squatting,
seating and peak jump. Legacy 22-joint rigs skip the finger layer.
During regional greetings, Kavya and the responding regional resident
look toward each other using AEGIS PortraitActing. Each pair of eyes
aims at a shared fixation point, with a 65 cm minimum focus distance
to limit convergence at close range. Turning or walking interrupts
the exchange and the eyes settle back to neutral. This needs the 52-joint
cast with separate iris and sclera surfaces. Older rigs retain head motion.
At load time, AEGIS PortraitAnatomy fits the regional eye surfaces and
adjusts the compact face’s eyelid margins. The globe and pigment share
a rotation around each fitted pivot. The higher-detail Kavya model
remains a [separate experiment](Documentation/kavya-hero-experiment.md).
Regional garments use AEGIS WovenFabric parameters in the game’s Metal pass.
Fine normal detail fades with distance while retained moisture darkens the
dye and reduces sheen. Shoes keep their separate leather finish.
AEGIS SurfaceMoisture tracks wet clothing independently for fitted regional
residents, including people sharing a mesh. Roofs stop rain immediately.
For returning background residents the game estimates the missed interval
from current conditions, capped at 60 seconds. Restart clears that history.
Vehicle, handset and precise tea-hand contacts retain their calibrated
reference lane until independently retargeted; the bungalow is unchanged.
See [cast asset provenance and limitations](Art/Characters/regional-skinned-cast/README.md).


Play as Kavya in the 500 × 500 metre Varsha district. From spawn, walk toward Varsha Tea
under the teal awning, enter the shop and return to the hatchback. Approach the driver's
side or rear, press E and drive north to the turquoise road markings. Stop with room at
the right-hand door to step out. The lower-left guide tracks the objective.

From the tea shop, follow the cross street at z = 26 east to the homes and school in East Gardens, or west to the mill and bus station in Mill Exchange. The outer ring connects North Works and South Maidan. Names on the facades and the area beside the clock identify your location. Walk through the street-level entrances to the 52 city sites, the two gallery buildings and the original tea shop, hospital and ticket office.

The ground floors of Varsha’s 13 residential addresses and 20 regional homes have families. Upper-storey windows still show furnished rooms from the street. Regional homes have level floors and paths to their entrances.

To leave town by car, take the cross street at z = 26. East leads to Sagar Harbour. West leads across the estuary approach to Western Gate, then east across the Sangam toll bridge to the rail town and uphill to Kesar Pass. R returns you to Varsha Tea. The toll lodges are exterior landmarks. Snowfields, mangrove channels and distant urban blocks are first-pass scenery.

The region uses twelve original adult character models, including playable Kavya. Household members share these base models and clothing variants. Dev, Mei, Amara and Ritu keep their Varsha routines. Meet Idris on the harbour apron, Elena near the western courtyards, Mahesh at the toll lodge, Lin at Sangam station, Bisi on the field margin, Sofia on the estuary approach and Omar at the pass. Approach on foot where they can see you and press E when their name appears. Their walking routes, waits, replies and workwear follow their occupations.

| Action | Control |
|---|---|
| Walk forward, backward or sideways relative to the camera | WASD or arrow keys |
| Look around | Click the scene, then move the mouse or trackpad. Q/X also rotate the view. Kavya looks into walking turns. A horizontal camera turn lets her glance away until you choose another movement direction. |
| Walking camera | V switches between shoulder and centered wide views. Scroll adjusts distance. |
| Jump / stationary squat | Space jumps once. Hold Z to squat and release it to stand. |
| Run / sprint / crouch | Hold Option / hold Shift / hold C or Control while moving |
| Enter or leave the car | E, close to the car or nearly stopped |
| Drive | W accelerates, S brakes to a short standstill then reverses, A/D steer about the rear axle |
| Pour cutting chai at Varsha Tea | Stand near the counter tap and hold F. Hold G for the optional counter view. |
| Greet a neighbor | Approach where they can see you and press E when their name appears. Their reply appears above the controls. |
| Check Kavya’s phone in the photo-cast playtest | Hold **P** while standing to check the in-game time and weather. Release **P** to put it away. |
| Travel map | Press M to choose a named destination or clear a route. Esc returns to play. |
| Restart | R |
| Release mouse / close | Escape releases captured input. A second Escape closes the window. |

### The Last Launch

In the standard regional game, cross the avenue and enter Varsha Tea.
Face the copper urn and hold **F** until the cup is full. Press **E** to
pack the chai for Idris. You can also leave without taking the job.

1. Walk to the hatchback and press **E**. Follow the turns east to Sagar
   Harbour. Use **M** for the full map. A pin you select takes priority
   until you clear it. The small driving map follows the car's heading.
2. Stop by the quay and press **E** to get out. Approach Idris and press
   **E** when prompted. Stay still while he takes the flask. If you step
   away early, approach him again to finish the handoff.
3. Walk around the crane and face either mooring bollard. Hold **F** for
   1.25 seconds to release the line. Repeat at the other end of the launch.
   You can let go and try again. Each released line stays free.
4. Watch the launch turn into the channel. Keep exploring or press **R**
   to restart. The job lasts for this session and uses no bungalow save data.

### Harbour character preview

For the private photo-cast playtest, launch the app with `--meet-idris` to start
on foot at Sagar Harbour facing Idris. Press **E** to greet him, then step to
one side to watch him walk to his covered work station. When you greet him
from a standstill, Kavya smiles first and Idris responds. Moving again ends
the gesture. Rain wets the actors’
clothes outside, and a few seconds under the roof lets you see them begin to dry.
Start the original 6 × 4 km region with `--full-world`. For a separate
2 × 2 km coastal playtest at the same physical scale, run

    MR_DENSE_COAST=1 MR_TEA_REALISM=1 MR_REGION_CULLING=lod swift run -c release monsoon-republic --full-world

You start at the silk shop. Press **M** to switch between the 250 m market
and the full coast. Choose **Your hatchback**, close the map and walk to
the driver’s door. Press **E** to enter, **W** to drive and **R** to reset.
The street west of the market joins the road to the harbour. The compact
version keeps Sangam and Sagar in place. Visit the western heritage quarter
and Kesar Pass in the original region by launching without `MR_DENSE_COAST`.

The first redesigned neighbourhood includes 41 new residential and trade
buildings and two existing walk-in shops. New facades have sealed interiors.
The rest of the coastal area still uses the earlier regional scenery.

The previous V14 reference route uses baked vertex poses. The fitted regional
cast replaces ordinary locomotion with retargeted skeletal motion while retaining
the calibrated reference lane for door handles, vehicle and tea-tap contacts.
When you change direction on foot, her head turns toward the new path ahead of
her shoulders. You can also look sideways, up or down with the mouse. On a
sustained side glance, the neck tilts slightly and the upper body follows.
In the hatchback, Kavya looks into bends as the car turns. You can look
left, right, up or down while parked or driving. Her neck and head turn
from the seated pose while her elbows stay bent and her fingers curl around
the sides of the wheel. While parked or driving, A and D turn the cabin wheel
and both arms together. The elbows bend as each hand rises or falls, and
releasing the control unwinds the wheel.
The fitted regional wardrobe follows the same skeletal palette as its body.
The earlier canvas overshirt, twill trousers and shoes remain on the calibrated
reference lane. Dev gets up from his stool to meet an arriving visitor, yields in the doorway and returns to his seat. Mei makes deliveries on the east pavement and usually has time for only a quick reply. Amara takes longer breaks by the tea frontage. Across the road, Ritu walks from her waiting spot to City Tickets to check the queue. Their pauses follow the district clock. Passing normally leaves them to their errands. If someone asks for room, back off a few steps and let them continue. Kavya’s tea-and-driving route stays under your control. The car has an articulated right-hand
door, curved shell, laminated glazing, wrapped lamps, steered front wheels and a fitted driver seat. On entry Kavya walks to the driver’s door, grips the handle as the door cracks open, releases it and takes her seat. Mouse look stays available throughout.
The unbranded body, rims and fictional VQ 204 plates are authored locally with
`python3 Scripts/build-quarter-car.py`. Varsha Tea has two divided display cabinets and
a glazed tile base. Inside, a copper urn sits on the timber service counter beneath two
shelf lights. Daylight reaches the room through the doorway and two display
bays. The awning shades the entrance, and the pendant reflects in the copper
urn as the player moves around the counter. Regenerate the urn and furniture packs with
`python3 Scripts/build-tea-counter.py`. Nearby gallery apartments and workshops have different frontages. North of Varsha Tea, Nira Hospital has a walk-in reception and waiting room. City Tickets has a separate public counter across the street. An original parked auto and delivery van stand at the kerbs. Two rooftop cell installations are fixed scenery. Daylight moves into evening over a twelve-minute cycle. Each live session has a fresh forecast. Cloud cover can pass without rain or bring a shower that leaves the road wet. Restarting the route restores the starting forecast. Captures and recorded replays keep their repeatable three-minute shower. The shop, pavements and surrounding
facades share the game-owned Metal play pass. AEGIS supplies the district data, mesh
validation, simulation clock, camera intersection helpers and HDR output transform.

The Tea Shift milestone shipped as build 14. Its original bundle reports `1.4`; the three-component game version for that build is **1.4.0**. The last row of the [game version history](Configuration/game-versions.tsv) supplies the version and build number for the next package. In Finder, select the app and choose **Get Info** to see its packaged version.

For a local arm64 application bundle, build the release product and run
`Scripts/package-macos.sh "$(swift build -c release --show-bin-path)" NEW_DIRECTORY`.
The destination must be new. Double-click **Monsoon Republic.app** inside it.
The bundle includes the game data and Metal shader resources and runs offline.

Run its executable with `--district-frames --output-dir NEW_DIRECTORY` to export the
playable character, shop, intersection and driving views without displaying a window.
`--benchmark-offscreen 1280 720` times the same shop-to-car route. The original
`--smoke`, camera matrix and material checks continue to use the small reference fixture.

Press **M** to open the travel map. Choose the region or Varsha city, click a
marker or select a named destination, then choose **Set destination**. The
map pauses play. The city view can plot a pedestrian route to a frontage.
On regional footpaths in Sangam, the Western Courtyards and the foothills,
the map can trace a walk between connected frontages, including the way
out of a home or shop. Choose **Show region** to see the whole atlas.
The HUD counts down the walking distance and points to the next turn.
While driving or away from a connected footpath, it shows a direct bearing.

### Meet a household and follow a seller

Play starts at 09:00. Open the Varsha city map with **M**, select **North iron market** and set the destination. Walk in from the frontage, stand on the customer side of the counter and press **E** when Aarti’s name appears. Her home is **North terraces**, where Ashwin lives. Aarti normally leaves the counter at 16:30, about three minutes and 45 seconds after a fresh start. Stand to the side to watch her walk out. A seller waits if you block the way. One hour on the district clock takes 30 seconds of play. Opening the map pauses the clock.

At **Rain court**, Leon and Mira live with their 18-year-old twins. Greet a family member to hear who lives there. At **Gulmohar court**, Anita and Ravi share a home. The regional map also lists family homes at Western Gate, Sangam and the foothills. Across the 33 addresses there are 85 named residents aged 18 to 50. Kavya and Idris are both 25. Household members use different bodies within each family and keep their own clothing colors on the regional skeletal path. Dev keeps his tea shop outfit. The cast still shares a limited set of faces. In live play, greet someone at home again after eight seconds to hear about their day. Rain changes what people say and how quickly they walk their outdoor rounds. Eleven work at specific retail addresses and walk there from home. Eleven city residents make separate outings to markets, libraries, schools, clinics and pavilions. Ashwin is at North produce market from about 11:00, or one minute into a new game, until 11:48. Press E to greet him there. Two Sangam residents visit the provisions shop. The other family members stay home. In live play, they take short morning and evening walks inside their rooms at individual times. Upper floors, distant scenery and industrial sites outside Varsha have no additional household interiors.

In **Sangam Rail Town**, choose **Sangam Provisions** on the regional map. The entrance faces west, toward the path from the station. Meera Nair staffs the counter from 08:00 to 17:00. Press **E** on the customer side to greet her. At closing, step aside and follow her along the paved lane to **Nair home**, where Venu and Anu live. Venu browses the shelves from 11:00 to 11:44 and Urmi Choksi visits from 14:00 to 14:44. You can greet either shopper while Meera staffs the counter.

At the **Patil home in North terraces**, look at the green-framed window
from inside and press **E** when the blind prompt appears. Watch the room’s
daylight change. The blind stays in position when you go outside and return
during the same session.

## Experimental crate physics

For local development, set `MONSOON_EXPERIMENTAL_PHYSICS=1` before launching the
executable to enable one movable crate near the Varsha Tea route. Package builds
may opt in with `MONSOON_PACKAGE_EXPERIMENTAL_PHYSICS=1` when running the packaging
script. The setting adds an experimental local rigid-body world, not general
clothing or character physics.

The prototype does not support standing or landing on the crate, or physically
pushing it against the car. If an unsupported contact or physics error occurs,
the crate remains visible as a frozen obstacle and the game displays “Physics
paused · R to restart”. Move away if there is room, or use R to reset the route
and retry. The contact check near the car is conservative, so it can pause before the meshes
touch. This mode is an experiment; it has not established production stability.
