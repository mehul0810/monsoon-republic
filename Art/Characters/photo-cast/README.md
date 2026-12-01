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
```

The exporter requires FFmpeg. Keep the mesh, pose and RGBA files for each actor
and Kavya's foot and look files in `Assets/District`. Bind sidecars are bake
inputs. Each mesh is limited to 4,096 vertices and triangles. The game loads six
mipmapped 512 px skin maps per actor. The original 4K body and 8K head textures
remain in the source. The preview garments are opaque fitted surfaces with
raised hems. They share the actor's skin weights.

Kavya uses the game's twelve pose groups, including terrain-aware locomotion,
crouch and squat, jump and landing, tea-service reach, and driver transitions.
Idris uses idle and walk on his scheduled harbour route. Kavya's seated grip
follows the elliptical rim across each palm. Her fingers curl around the rim and
her thumbs press from the opposite side across twelve steering samples.
Wetting accumulates in rain and decays under a roof or in dry air. Hair uses a bounded deformation with pinned
roots. These are preview materials and deformations for visual evaluation.

Use `MONSOON_PHOTO_CAST=1` to opt in with a SwiftPM build. The signed private
preview package enables the same feature by default. The existing capture entry
point supports the A/B survey on a Metal-capable Mac.

```sh
MONSOON_PHOTO_CAST=1 MONSOON_PHOTO_CAST_QA=1 .build/release/monsoon-republic \
  --regional-survey --output-dir "$new_capture_directory"
```
