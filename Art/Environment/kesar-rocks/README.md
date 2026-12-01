# Kesar boulders

Two photo-based rock models are derived from Poly Haven's
[Boulder 01](https://polyhaven.com/a/boulder_01) by Rico Cilliers and
[Namaqualand Boulder 02](https://polyhaven.com/a/namaqualand_boulder_02),
photographed by Greg Zaal and modeled by Rico Cilliers. Poly Haven publishes
both under [CC0](https://polyhaven.com/license). The source pages list widths of
1.8 m and 2.5 m respectively. These derivatives belong in the private game.

The official 1K glTF model, binary geometry and texture files were downloaded on
2026-12-01. Each source is verified against the SHA-256 below before Blender import.
The model is the downloaded glTF geometry, not a site preview or concept image.

| Source | SHA-256 |
| --- | --- |
| [Boulder 01 glTF](https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/boulder_01/boulder_01_1k.gltf) | `51487934db898b4c24072780a451e34eca5c02e3ada24a62bbc600bbc4019e92` |
| [Boulder 01 geometry](https://dl.polyhaven.org/file/ph-assets/Models/gltf/8k/boulder_01/boulder_01.bin) | `7f5b06503d62bd95bfe9c6b8a354a5cc8ff04a4d271a8cf87a3e3125db4232d7` |
| [Boulder 01 diffuse](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/boulder_01/boulder_01_diff_1k.jpg) | `c38f0e918f6dc16b8d386ba3cdd89805c78320c119a1ceec85856f82b09a65b8` |
| [Boulder 01 ARM](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/boulder_01/boulder_01_arm_1k.jpg) | `c57187c5746b6be913fa53846cb44ff78743e7ca5000f131c9627b99563c2b87` |
| [Boulder 01 normal](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/boulder_01/boulder_01_nor_gl_1k.jpg) | `0810cf6e89d89bb6eb065b4d2e2855288f5dcbd2c15c6e40ab90d462021b50aa` |
| [Namaqualand 02 glTF](https://dl.polyhaven.org/file/ph-assets/Models/gltf/1k/namaqualand_boulder_02/namaqualand_boulder_02_1k.gltf) | `3c41b5946cd5b208673ec481a3969047665688b2fab1de99b57a7b4eedde099b` |
| [Namaqualand 02 geometry](https://dl.polyhaven.org/file/ph-assets/Models/gltf/8k/namaqualand_boulder_02/namaqualand_boulder_02.bin) | `0f6daa7ec9b1a92207c0b09b737ff1eec904aebc1c1eada778afa6e5eacd55c0` |
| [Namaqualand 02 diffuse](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/namaqualand_boulder_02/namaqualand_boulder_02_diff_1k.jpg) | `e567620fa04906e023e3d3b49860dd32db39b368d72ecfc10ad005945fd4034d` |
| [Namaqualand 02 ARM](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/namaqualand_boulder_02/namaqualand_boulder_02_arm_1k.jpg) | `e67643f5de3e2bfdd07fae1137eff0b9d86745a8c60ccac7e64b62e85ae9cee0` |
| [Namaqualand 02 normal](https://dl.polyhaven.org/file/ph-assets/Models/jpg/1k/namaqualand_boulder_02/namaqualand_boulder_02_nor_gl_1k.jpg) | `2407a9915ea0cf42b164d42f548618145da892b948327fff67bef6123790a5d7` |

The offline exporter welds coincident vertices, preserves per-corner UVs, and
reduces each scan to 2,400 triangles. It retains metres, centers X and Z, and
places the lowest Y at zero. The exported AEGIS binary contains the original
1K diffuse, metallic-roughness and tangent-space normal maps and authored
tangent frames. The original material is two-sided and the game renderer must
preserve that behavior. UVs lie within 0…1 and the compiled sampler clamps to
the texture edge.

AEGIS linear material textures require PNG and normals in the positive
hemisphere. The exporter converts the OpenGL normal JPEG to lossless PNG and
clamps blue to 128 for 71 texels in A and 23 in B, each out of 1,048,576.
It preserves the other channels and does not flip the image. The output GLB uses
standard glTF UV coordinates and contains its generated tangent handedness.

| Runtime binary | X × Y × Z extent in metres | SHA-256 |
| --- | --- | --- |
| `kesar-rock-a.agmesh` | 1.28074 × 0.99807 × 1.83064 | `ad66898716975c1f687dbea27971974c5786d8645f5b0cdb73951b8c30248930` |
| `kesar-rock-b.agmesh` | 2.51652 × 0.87452 × 1.22429 | `a62f4b84ccf122d71d73e6252a50bbdc64c4e5a61a40f2482ffdcb200e1833c7` |

To rebuild, arrange the downloaded files under `SOURCE_DIRECTORY/boulder_01`
and `SOURCE_DIRECTORY/namaqualand_boulder_02`, with each glTF, `.bin`, and
`textures/` folder as in the official distribution. Create a fresh `OUTDIR`, then
run from the game root with Blender 5.3.0, FFmpeg 9.0.2 and a reviewed AEGIS
`aegis-benchmark` executable:

```sh
blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
  --python Art/Environment/kesar-rocks/export.py -- SOURCE_DIRECTORY OUTDIR
python3 Art/Environment/kesar-rocks/conform-glb.py OUTDIR/kesar-rock-a.glb OUTDIR/a.glb
python3 Art/Environment/kesar-rocks/conform-glb.py OUTDIR/kesar-rock-b.glb OUTDIR/b.glb
aegis-benchmark --compile-static-glb-binary OUTDIR/a.glb OUTDIR/kesar-rock-a.agmesh
aegis-benchmark --compile-static-glb-binary OUTDIR/b.glb OUTDIR/kesar-rock-b.agmesh
```

The compiler requires fresh output paths. Confirm the printed binary hashes
before replacing packaged assets. Different tool versions may produce different
geometry or JPEG decoding results.
