# Bungalow lawn

The grass material uses Charlotte Baglioni’s 2.51 m Grass Ground scan. It is included locally so the bungalow works offline. [Grass Ground](https://polyhaven.com/a/grass_ground) · [Poly Haven CC0 license](https://polyhaven.com/license)

The game uses the published 1K JPEG diffuse, OpenGL normal and packed AO/roughness/metalness images. Both output textures contain 1024 × 1024 RGBA8 texels in row-major order. Color RGB is sRGB with AO in alpha. Normal RGB and roughness alpha are linear. The source JPEG MD5 values below are from the official file manifest. [Source manifest](https://api.polyhaven.com/files/grass_ground)

| Source | MD5 |
| --- | --- |
| grass_ground_diff_1k.jpg | 299047258586c762735b7284d3c662c3 |
| grass_ground_nor_gl_1k.jpg | d518c5b2af6f2c0297bc807b351f511f |
| grass_ground_arm_1k.jpg | e0499d084eaddc110671ebfee26bd941 |

To reproduce, decode each JPEG with ffmpeg to RGBA at native resolution. Replace diffuse alpha with the ARM texture’s red channel and normal alpha with its green channel.
