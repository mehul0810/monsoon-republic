# Varsha apartment cube-array art

The game-only `Assets/District/varsha-apartment-rooms.rgba` is a derivative of two
photographed residential panoramas by Greg Zaal, from Poly Haven:

1. [Lythwood Lounge](https://polyhaven.com/a/lythwood_lounge), official [8K tonemapped JPEG](https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/lythwood_lounge.jpg), SHA-256 `14fb89bdaadfcc3f3974d1bad29656db0354bf7d96d72f69bc137d991d2fa119`, published MD5 `482855e7c9d03b260f3ff26c115ad774`.
2. [Lythwood Room](https://polyhaven.com/a/lythwood_room), official [8K tonemapped JPEG](https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/lythwood_room.jpg), SHA-256 `6c7a6f1e9aab94d7810e142dfbcb2eaf73aa57861462b41e743a184c4f6fd5d3`, published MD5 `004ed677597376a17b4642f4d6e61883`.

Both source asset pages and [Poly Haven's license](https://polyhaven.com/license) identify the assets as CC0. The original JPEGs are not included. Source inspection found no visible people or identifiable logos; the panoramas include furnishings and framed art.

## Layout and color

The file is exactly 3,145,728 bytes: two rooms × six faces × 256 × 256 × four bytes. Images are mip level zero, tightly packed RGBA8 in sRGB color space, alpha 255; all rows run top to bottom. Each room occupies six consecutive faces in Metal order `+X, -X, +Y, -Y, +Z, -Z`. The 256×256 image of each face occupies 262,144 bytes. The source is the already-tonemapped LDR JPEG, with no extra exposure, color grading, or invented HDR lighting. The offline packer downsamples each input to 4096×2048 via ImageIO, projects sixteen subsamples per cube texel, and averages them in linear light before encoding sRGB. The source panorama centers for +Z are U = 0.13 (lounge) and U = 0.88 (room): their furnished walls face the opening, rather than centering the exterior windows.

The cube's local +Y is up, +Z looks into the room, and +X is right from the viewer looking toward +Z. The panorama mapping is `u = center + atan2(x,z)/(2π)` and `v = acos(y/length)/π` with horizontal wrap. For top-left face coordinates `(s,t)` in [-1,1], the directions are `+X=(1,-t,-s)`, `-X=(-1,-t,s)`, `+Y=(s,1,t)`, `-Y=(s,-1,-t)`, `+Z=(s,-t,1)`, `-Z=(-s,-t,-1)`. This mapping must be paired with a Metal cube sampler and a matching room-space direction; it is not the orientation convention of every panorama renderer.

## Rebuild

On macOS with Xcode command-line tools, download the two exact files above into a private temporary directory. The packer opens regular files without following a final symlink, bounds their compressed sizes before reading, and checks image dimensions and SHA-256 before decoding. Choose output paths distinct from both inputs and each other; use a scratch contact-sheet path. Then, from the game repository root:

```sh
xcrun swiftc -O -module-cache-path /tmp/varsha-cube-module-cache Art/Materials/varsha-apartments/pack.swift -o /tmp/varsha-cube-pack
/tmp/varsha-cube-pack /tmp/lythwood_lounge.jpg /tmp/lythwood_room.jpg Assets/District/varsha-apartment-rooms.rgba /tmp/varsha-cube-contact.png
shasum -a 256 Assets/District/varsha-apartment-rooms.rgba
```

The checked output has SHA-256 `b02a7d4df385e9d0fdf173f179a50b787e9653219a5328269a737b41c0364a8a`. Two consecutive optimized runs on the authoring Mac produced identical bytes; ImageIO and floating-point implementations may differ across OS/toolchain versions. The contact sheet has two room rows and the six faces in the order above. No runtime dependency on the source panoramas or the packer is required.
