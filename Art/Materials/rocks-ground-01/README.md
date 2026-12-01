# Rocks Ground 01

The ground material comes from Poly Haven's [Rocks Ground 01](https://polyhaven.com/a/rocks_ground_01)
by Rob Tuytel. Poly Haven publishes it under [CC0](https://polyhaven.com/license) and
reports a 2 m tile width. The game uses the original 1024 × 1024 JPEG maps, packed
into two game-owned runtime rasters. They remain in the private game repository.

The official 1K source files were downloaded on 2026-12-01. The packing script
verifies the SHA-256 of each input before decoding it.

| Source | SHA-256 |
| --- | --- |
| [Diffuse](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rocks_ground_01/rocks_ground_01_diff_1k.jpg) | `294214908cbb1785125954ac5e631cb12ad05f2c2960458cf5fc485799841294` |
| [Roughness](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rocks_ground_01/rocks_ground_01_rough_1k.jpg) | `cfdf41c4c78634f7fa11666ec39c190eb5f48880efe073fb20e9f243cb4e7398` |
| [OpenGL normal](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rocks_ground_01/rocks_ground_01_nor_gl_1k.jpg) | `3e4b405b57d3515169e585e005a0b8d6155a169350e6190124669ca6ed334c51` |

The shared material packer uses FFmpeg to decode each JPEG to RGB24 with the
original top-to-bottom row order. `terrain-rock-color-roughness.rgba` contains
sRGB diffuse RGB and linear roughness in alpha. Bind it as sRGB so color is
decoded for lighting and alpha remains linear. `terrain-rock-normal.rgba` stores
the linear OpenGL tangent-space normal in RGB and opaque alpha. Bind it as linear
UNorm data. Both files are headerless, tightly packed row-major RGBA8. With the
first image row at Metal v=0, the sampled normal's positive green points toward
decreasing texture V. The tangent basis must follow the chosen terrain UV mapping.

| Packed file | SHA-256 |
| --- | --- |
| `terrain-rock-color-roughness.rgba` | `9c2a0ae5066e3c9a7cc416b6bb0a6e985dcd8ff6b0502d9b2b61dbdcf020823f` |
| `terrain-rock-normal.rgba` | `0449ebf1efc3f0475ca780758aab7e24e10fd53555228004a8e069e374cce45f` |

To reproduce the rasters, put the three downloaded JPEGs in one directory using
their original filenames, install FFmpeg, and run from the game root:

```sh
python3 Art/Materials/rocks-ground-01/pack.py SOURCE_DIRECTORY Assets/District
```

The recorded files were produced with FFmpeg 9.0.2. JPEG decoder differences can
change the resulting bytes, so compare the printed hashes before replacing them.
