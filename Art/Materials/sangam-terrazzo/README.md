# Sangam terrazzo

The Sangam Provisions floor uses [Terrazzo Tiles](https://polyhaven.com/a/terrazzo_tiles)
by Amal Kumar. Poly Haven publishes the material under [CC0](https://polyhaven.com/license)
and gives it a 2 m repeat. The official asset API reports these 1K JPEG files.

| Source | SHA-256 |
| --- | --- |
| [Diffuse](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/terrazzo_tiles/terrazzo_tiles_diff_1k.jpg) | `462e3e719cda0472a33152523cf5ca2fc660e1c5869348be1609ba3dca12a2ef` |
| [OpenGL normal](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/terrazzo_tiles/terrazzo_tiles_nor_gl_1k.jpg) | `56bbe2d960b47ddb2dc538be2953a1ad07083b017cdada1cdc7958421a6cfcd9` |
| [Ambient occlusion, roughness, metal](https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/terrazzo_tiles/terrazzo_tiles_arm_1k.jpg) | `f6bc98a79c33010b54759c5dba5f915179a74b78d46f7b0d03ecf4feb6347c0e` |

Run `python3 Scripts/build-sangam-terrazzo.py INPUT_DIR Assets/District` with
the three files above and ffmpeg available. The script checks source hashes,
resamples to 512 by 512, and packs AO in the sRGB color texture's alpha and
roughness in the linear OpenGL normal texture's alpha. The floor is nonmetallic.
Each output is exactly 1,048,576 bytes. The two mipmapped RGBA8 Metal textures
occupy approximately 2.67 MiB in total before platform alignment.

The outputs in this revision have these SHA-256 hashes. JPEG decoding and
resampling can vary between ffmpeg versions, so verify the output hashes when
rebuilding.

- `sangam-terrazzo-color-ao.rgba` — `13ac6d39f8b984632bf664883ad378d05c4ff64261f24286bb4f3e09b4e05910`
- `sangam-terrazzo-normal-roughness.rgba` — `ce772d155aa836dfd59b3be0637677a5497ab6c9acc5196bd453945a18afc91a`
