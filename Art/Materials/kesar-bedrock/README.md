# Kesar bedrock

The exposed rock material uses Poly Haven's [Rock 06](https://polyhaven.com/a/rock_06)
by Rob Tuytel. Poly Haven publishes it under [CC0](https://polyhaven.com/license)
and reports a 1.5 m tile width. The source is a weathered, striated rock face.
The game stores two 1024 × 1024 derived rasters in its private repository.

The official 1K source maps were downloaded on 2026-12-01. The packer checks
the SHA-256 of each JPEG before decoding.

| Source | SHA-256 |
| --- | --- |
| [Diffuse](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rock_06/rock_06_diff_1k.jpg) | `0f9f0fc0438f99cdd9e33cfadc9ba01c527f74c1085fdac425e06e6a808a7736` |
| [Roughness](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rock_06/rock_06_rough_1k.jpg) | `7ff234224bb9ad113951279a06890c017215804e49653bd085f8eb511bb7630c` |
| [OpenGL normal](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/rock_06/rock_06_nor_gl_1k.jpg) | `e48374ac46351f6e3c45385074cc95bb936612ce9820bf78827b0d846de24869` |

The shared material packer decodes the original JPEGs to RGB24 with their
top-to-bottom row order and no vertical flip. `kesar-bedrock-color-roughness.rgba`
stores sRGB diffuse RGB and linear roughness in alpha. Bind it as sRGB so RGB is
decoded for lighting while alpha remains linear. `kesar-bedrock-normal.rgba`
stores the OpenGL tangent-space normal in linear RGB and opaque alpha. Bind it
as linear UNorm. Both outputs are headerless, tightly packed row-major RGBA8.
With the first image row at Metal v=0, positive green points toward decreasing
texture V. The tangent basis must follow the terrain UV projection.

| Packed file | SHA-256 |
| --- | --- |
| `kesar-bedrock-color-roughness.rgba` | `1da7da51f90ac593da13dbe2c9fa16356e5a4654861f0cd1f3aa8defc4b3a973` |
| `kesar-bedrock-normal.rgba` | `4164993ae91aeeec80708e1e989a7705ec7a6ae5595e800e427fe616fa49ec11` |

To reproduce the rasters, put the three downloaded JPEGs in one directory under
their original names, install FFmpeg, and run from the game root:

```sh
python3 Art/Materials/kesar-bedrock/pack.py SOURCE_DIRECTORY Assets/District
```

The recorded output was produced with FFmpeg 9.0.2. JPEG decoder differences can
change the resulting bytes, so compare the printed hashes before replacing them.
