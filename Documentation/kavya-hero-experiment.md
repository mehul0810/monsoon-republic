# Kavya hero fidelity experiment (not release-qualified)

The current hero candidate is independently opt-in: `MR_KAVYA_HIGH_FIDELITY=1`.
The default cast and eleven other identities retain their existing packages.
Do not enable by default until representative gameplay, image quality, motion,
memory and 1080p/4K frame-time requirements pass. A good offline portrait is
not a physical playtest or proof of photorealism.

## Geometry and materials

The old exporter had to simplify fine eyelid and optical geometry because
AEGIS's standard world-mesh validation used a fixed absolute area floor.
AEGIS `bff58ab7fa0ce8f23918be5d4f73450512c316dd` introduces explicitly
selected fine-detail skinned geometry. The standard policy remains in use
for all other actors. The hero keeps the original 52-joint binding, authored
wardrobe and gameplay identity. Neutral anatomy is fitted against a
topology-compatible base without retaining a baked expression; the eye
placement, scalp/hair, braid, brows and lashes are independently fitted.

Candidate cooked hero: 15 bounded parts, 40,546 vertices and 37,392
triangles. All 7,408 original head triangles and 1,056 each of sclera and
iris triangles are retained. The 2K hero head base-color mip-chain has a
24 MiB logical budget, and uses the standard shared body, head normal and
roughness maps. Other identities do not allocate this texture.

Remaining visual work: calibrated complexion/normal/roughness, pupil/iris
optics, lashes and hair silhouette/temporal appearance, garment weave and
fold detail, individual eyelid/gaze and speech controls, close-up and
ordinary camera-distance play. The existing hero candidate is demonstrably
not yet a photorealistic reference-quality digital human.

## Provenance and isolated reproduction

No original owner-supplied source file, photo, proprietary or raw asset is
included. The source exporter checks the previously approved source
digest. The following upstream assets are explicitly published under CC0;
copy only the relevant source files to a separate working directory:

- [Blender Studio and community Human Base Meshes v1.4.1](https://www.blender.org/download/demo-files/)
  (asset bundle license described in the [Blender source provenance](https://projects.blender.org/blender/blender/commit/4c4293010c2e21122b54681cd22556b727efbb11)).
  ZIP SHA-256: `811f43accbb31a88266d932f8f5563b2d13586fca0ba2693aad1f5fe582b3515`.
  Extract only `human_base_meshes_bundle.blend` (SHA-256
  `3c121505651140ceb4d69fd1d8923f7788ffadd81672f5be14845a5f2c75c137`).
- [MakeHuman core base and asset license](https://github.com/makehumancommunity/makehuman/blob/master/LICENSE.md).
  Geometry source `makehuman/data/3dobjs/base.obj` SHA-256
  `8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c`.
- [MakeHuman natural female skin pack, CutOff3D Indian Female Enhanced](https://static.makehumancommunity.org/assets/assetpacks/skins01.html).
  CC0 per asset-pack listing. Pack SHA-256
  `7495ab99287053bd19ff1636114e64b608994d9f7437fea6cc75ea387f96dba9`.
  Extract only `skins/cutoff3d_indian_female_enhanced/indian_skin3e.png`
  (SHA-256 `087daf46924f3997f05a4ba66849409b564baf9c706f10879a40afe68899f5c4`).
  Do not redistribute the skin source, which is mapped and filtered into
  the clothed fictional game's head material.

From Blender 5.3, run with the approved private source, a fresh output
directory, and the verified CC0 mesh:

```sh
blender --background --factory-startup --disable-autoexec --threads 1 \
  APPROVED_PRIVATE_SOURCE.blend --python Scripts/export-regional-skinned-cast.py -- \
  NEW_HERO_OUTPUT kavya --hero-fine-detail --anatomy-base human_base_meshes_bundle.blend
```

Make exact raw texture inputs with FFmpeg; input source maps stay unchanged:

```sh
ffmpeg -v error -threads 1 -filter_threads 1 -i indian_skin3e.png \
  -vf vflip -f rawvideo -pix_fmt rgba -frames:v 1 donor-skin.rgba
ffmpeg -v error -threads 1 -filter_threads 1 -f rawvideo -pixel_format rgba \
  -video_size 1024x1024 -i Assets/District/regional-kavya-skin-head-base.rgba \
  -vf 'scale=2048:2048:flags=lanczos' -f rawvideo -pix_fmt rgba -frames:v 1 base-upscaled.rgba
blender --background --factory-startup --disable-autoexec --threads 1 \
  --python Scripts/cook-kavya-hero-skin.py -- \
  base.obj donor-skin.rgba base-upscaled.rgba NEW_HERO_OUTPUT hero-head-base.rgba
```

The material cook was independently rerun on the actual final groom-pack
head geometry. Both cooked outputs matched SHA-256
`8d15992bc1360ca31683d5d7d2153012a5631aa96fc760af39e531c2b1bacdbc`.
Raw-source and transfer-data hash/byte guards fail closed. Keep the hero
pack separate from the complete standard actor manifest.

## Required acceptance

- Exact AEGIS pin, default-policy rejection of malformed/degenerate meshes,
  trusted fine geometry admission, unchanged other eleven actors.
- Compare the same skin/lighting on front, 3/4 and profile head shots, eyes
  open and blink, idle, walk, run, crouch, vehicle and conversation.
- Inspect pores, color transitions, cornea/iris/lash contact, hair silhouette,
  hands, wardrobe contact, and body/face movement without replacing the
  existing verified installed package.
- 4K adaptive GPU p95 at most 33.34 ms on M1 Max, 1080p target 16.67 ms;
  repeated actual route measurements, display pacing separately verified.
  No automated VoiceOver or narration checks by owner instruction.
- Preserve exact geometry provenance and cooked bytes, test signature and
  actual user launch; private approved reference files never go to GitHub.
