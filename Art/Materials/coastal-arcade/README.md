# Varsha street materials

These two original, generated PNGs depict a worn basalt footway and flaking
plaster. They were created for this project from text descriptions only.
They contain no game captures or photographic scans. The lettering uses
the existing eight shop trades in promenade order. The drawing script uses
local macOS text rendering. It distributes no fonts.

The two inputs have 1254 × 1254 pixels. The intended repeats in metres are
3.72 × 3.00 for the six basalt courses and 3.72 × 3.10 for the limewash.
The relief and roughness channels are tonal estimates. Their scale and the
response to moisture are set in Quarter.metal.

## Reproduce the maps

Use a macOS checkout containing the AEGIS surface cook. From the game root
set AEGIS_CHECKOUT and stage outputs for comparison.

```sh
set -eu
art=Art/Materials/coastal-arcade
out=$(mktemp -d)
swiftc -O "$AEGIS_CHECKOUT/Scripts/cook-surface.swift" -o "$out/cook"
for name in basalt limewash; do
  for mode in pigment relief; do
    file="arcade-$name-$mode.rgba"
    "$out/cook" "$art/$name.png" "$mode" "$out/$file"
    cmp "$out/$file" "Assets/District/$file"
  done
done
swift "$art/build-signs.swift" "$out/arcade-signs.rgba"
cmp "$out/arcade-signs.rgba" Assets/District/arcade-signs.rgba
```

The bundled raw maps are the runtime inputs. Check results before replacing
any of them. Glyph rasterization and image downsampling can vary between
toolchains. The sign atlas is a required game asset for the regional street.
The two pigment and relief pairs are optional as one set. A missing pair
retains regional shading. Use `MR_ARCADE_SURFACES=baseline` to compare the
same geometry without the four optional maps.
