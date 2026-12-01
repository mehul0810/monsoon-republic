# Asphalt 04

Varsha's street uses Poly Haven's [Asphalt 04](https://polyhaven.com/a/asphalt_04),
photographed by Sergej Majboroda and processed by Jenelle van Heerden. Poly Haven
publishes the material under [CC0](https://polyhaven.com/license). The source page
describes the photographed tile as 4 m wide. These files are game assets and stay
in the private game repository.

The 1K JPEG maps were downloaded on 2026-12-01 from Poly Haven's official file
server. SHA-256 hashes of the source JPEGs are checked before packing.

| Source | SHA-256 |
| --- | --- |
| [Diffuse](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/asphalt_04/asphalt_04_diff_1k.jpg) | `837a78bb1e94864c221f847c85480484e953a9ee958772481dd2c501e18def2e` |
| [Roughness](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/asphalt_04/asphalt_04_rough_1k.jpg) | `0e91a8117a8ec8c89e210dcd680186e66058b92028e89a858cc2fbde4bbfe6da` |
| [OpenGL normal](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/asphalt_04/asphalt_04_nor_gl_1k.jpg) | `18b91c2a6d83a8fbaa8d7fe84e80a66bd6451e4ec2774a09bf4429498c8f3912` |

Each source is 1024 × 1024. `pack.py` decodes the files with FFmpeg to RGB24
and keeps the original top-to-bottom row order with no image flip. The sampled
diffuse RGB is sRGB color. The roughness JPEG is linear data and its red channel
is stored in alpha without sRGB conversion. The normal JPEG is linear tangent-space
OpenGL RGB. With the first image row at Metal v=0 and road UVs increasing along
world X and Z, red tips the normal toward +X and green tips it toward −Z on
level ground. The secondary orientation rotates the sampled normal back into
that frame before blending. Snow, paint, concrete and the character use their
own surface materials.

The packed files are tightly packed row-major RGBA8 with no header or padding.
`asphalt-color-roughness.rgba` contains diffuse RGB and roughness A. Bind it as an
sRGB texture so RGB is decoded to linear for lighting and alpha remains linear.
`asphalt-normal.rgba` contains the GL normal RGB and opaque alpha. Bind it as
linear UNorm data. Runtime mipmaps and repeat sampling serve the 4 m surface tile.

| Packed file | SHA-256 |
| --- | --- |
| `asphalt-color-roughness.rgba` | `8e1aee72b3ec50d17a0847319c442485391344d2f678e15be91b16cf69584c58` |
| `asphalt-normal.rgba` | `db9da32a57471ecbe2b13b2931368c40f2246cb7d66cbc7fb68257613265111c` |

To reproduce the maps, put the three source JPEGs in one directory using their
download names, install FFmpeg, and run from the game root:

```sh
python3 Art/Materials/asphalt-04/pack.py SOURCE_DIRECTORY Assets/District
```

The recorded output was created with FFmpeg 9.0.2. JPEG decode results can vary
slightly with a different decoder or FFmpeg version, so compare the printed hashes
before replacing packaged maps.
