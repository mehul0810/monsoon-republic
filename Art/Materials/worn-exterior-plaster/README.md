# Worn exterior plaster

Original procedurally authored material study for the Monsoon doorway frontage. The maps are generated
entirely by `Scripts/build-plaster-material.py` from a fixed integer seed; they contain no downloaded,
scanned or third-party imagery. They are a private source asset, not installed on the game wall.

- Both maps are periodic 256 × 256, tightly packed RGBA8 PNGs with opaque alpha. A 2 m repeat is a
  starting scale for authoring, not a setting in the current district. Broad color variation is restrained
  to reduce obvious dark repeats while retaining small flecks and hairlines.
- `base-color-srgb.png` contains warm plaster base color. It has an sRGB PNG tag; sample it as sRGB
  so it is decoded to linear before lighting. Its variation describes material color, not baked shadows.
- `metallic-roughness-linear.png` is linear data with a PNG gamma of 1.0. Green is roughness (the current
  bytes span 208–243, or about 0.816–0.953); blue is metallic (all zero). Red is reserved and set to 255;
  alpha is 255. Load this map as linear UNorm data without an sRGB conversion. Scalar factors of
  metallic 0 and roughness 1 preserve these channels.
- No normal, height, occlusion or emissive map is supplied. The procedural texture is a starting material
  study, not a measured plaster scan or a claim of photorealism.

The pinned engine can sample the base color on one decorative mesh but cannot consume the packed
roughness map or apply a material to the existing instanced wall. A future integration needs a reviewed
engine path for linear material maps on the frontage geometry, appropriate UVs and repeat sampling. Do not
replace the production wall or infer that this asset is active from the diagnostic preview.

From the repository root:

```sh
python3 Scripts/build-plaster-material.py --check
python3 Scripts/test-plaster-material.py
python3 Scripts/build-plaster-material.py --check --preview /private/path/new-plaster-preview
```

The preview directory must be new and its parent must exist. `tile-preview.png` is a 2 × 2 repeat of the
base color on the left and a grayscale visualization of raw roughness on the right. It is an unlit map
inspection image, not a PBR render. Generated previews stay private and are not checked in.
