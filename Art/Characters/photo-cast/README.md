# Kavya and Idris photo cast preview

The two preview characters use the fitted body surfaces, shape keys, armatures,
eyes, grooms, and UV images from the owner-supplied private cast. The source
archive is `Monsoon Republic - 12 Rigged Characters - 4K PBR.zip` with SHA-256
`9cb10e0fc983252ca58562dbba1f753eaf0bbf8c10494194fc0d03c8644261a9`.
The editable `Monsoon Republic - Photo Reference Cast and 4K Body.blend`
requires Blender 5.3 and its adjacent baked body and head skin folders.

Keep those working files private and outside Git. Run both scripts against the
same extracted file and stage the output before copying assets into the game.

```sh
blender --background --factory-startup --disable-autoexec "$source_blend" \
  --python-exit-code 1 --python Scripts/export-photo-cast.py -- "$stage"
blender --background --factory-startup --disable-autoexec "$source_blend" \
  --python-exit-code 1 --python Scripts/bake-photo-cast.py -- "$stage"
python3 Scripts/build-photo-greeting.py "$stage" "$stage"
python3 Scripts/build-photo-phone.py "$stage" "$stage/kavya-photo.phone"
```

The exporter requires FFmpeg. Keep each actor's mesh, poses, RGBA maps and
greeting skin in `Assets/District`, alongside Kavya's foot, look and phone files. Bind sidecars are bake
inputs. Each mesh is limited to 4,096 vertices and triangles. The game loads six
mipmapped 512 px skin maps per actor. The original 4K body and 8K head textures
remain in the source. The preview garments are opaque fitted surfaces with
raised hems. They share the actor's skin weights.

Kavya uses the game's twelve pose groups, including terrain-aware locomotion,
crouch and squat, jump and landing, tea-service reach, and driver transitions.
Idris uses idle and walk on his scheduled harbour route. Kavya's seated grip
follows the elliptical rim across each palm. Her fingers curl around the rim and
her thumbs press from the opposite side across twelve steering samples.
An accepted greeting raises Kavya's right hand. Idris answers with his own
gesture and lowers his hand before walking on. The two small greeting skins
store shoulder and forearm influences from each original rig.

Idris slows at his work shelter on the Sagar Harbour apron and takes short
steps to face the return path. Rain darkens exposed clothing and changes its
sheen. Under the roof, the cloth retains moisture and gradually dries. The
groom's roots stay pinned while free lengths respond to world wind and the
wearer's velocity. Wet hair has less flutter. These are real-time approximations
on the preview meshes.

Use `MONSOON_PHOTO_CAST=1` to opt in with a SwiftPM build. The signed private
preview package enables the same feature by default. The existing capture entry
point supports the A/B survey on a Metal-capable Mac.

```sh
MONSOON_PHOTO_CAST=1 MONSOON_PHOTO_CAST_QA=1 .build/release/monsoon-republic \
  --regional-survey --output-dir "$new_capture_directory"
```

Hold **P** while standing to check Kavya’s handset. Its face follows the game
clock and local weather. The shoulder camera eases in while the wide camera
keeps its normal framing. The private phone skin packs the three idle arm
pivots and the original right-arm vertex influences. Run the matched idle,
hold and stow survey with the packaged executable using
`MONSOON_PHONE_QA=1` and `--regional-survey --output-dir NEW_DIRECTORY`.
