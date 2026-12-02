"""Pack the distant vegetation from Poly Haven's 4K Pretoria Gardens HDRI.

Run with the source HDR and output RGBA file as arguments. Requires ffmpeg and numpy.
Each 1024x256 strip covers a quarter turn; gutters include actual adjacent columns.
"""
import argparse
import hashlib
import subprocess
import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source')
parser.add_argument('output')
args = parser.parse_args()
with open(args.source, 'rb') as source:
    if hashlib.file_digest(source, 'md5').hexdigest() != 'b741d5d2bbd7014e8a2fc260306cf05b':
        raise ValueError('Expected the published 4K HDRI')
raw = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', args.source,
                               '-pix_fmt', 'gbrpf32le', '-f', 'rawvideo', '-'])
g, b, r = np.frombuffer(raw, np.float32).reshape(3, 2048, 4096)[:, 624:1104]
luma = 0.2126*r + 0.7152*g + 0.0722*b

def smooth(lo, hi, value):
    t = np.clip((value-lo)/(hi-lo), 0, 1)
    return t*t*(3-2*t)

# The captured sky is much brighter and cooler than sunlit and shaded foliage.
# Preserve fine crown gaps and let the game's weather illuminate the photograph.
sky = smooth(.91, 1.14, b/np.maximum(g,.001)) * smooth(.065,.22,luma)
sky = np.maximum(sky,smooth(.28,.72,luma)*smooth(.68,.99,b/np.maximum(g,.001)))
opacity = (1-sky)*smooth(0,24,np.arange(480)[:,None])
rgb = np.stack([r,g,b],axis=-1) * 1.6
rgb /= 1 + np.maximum(luma[...,None]-.12,0)*1.4
premult = rgb * opacity[...,None]
gutter = 8
atlas = np.empty((1024,1024,4),np.uint8)
for quarter in range(4):
    xs = np.arange(-2,1022)+quarter*1024
    xs = np.round(quarter*1024 + (xs-quarter*1024)*1024/1020).astype(int)%4096
    color = (premult[0::2,xs] + premult[1::2,xs])*.5
    alpha = (opacity[0::2,xs] + opacity[1::2,xs])*.5
    color /= np.maximum(alpha[...,None], .001)
    color = np.where(color <= .0031308, color*12.92, 1.055*np.maximum(color,0)**(1/2.4)-.055)
    rgba = np.dstack([color,alpha])
    tile = np.pad(np.rint(np.clip(rgba,0,1)*255).astype(np.uint8),((gutter,gutter),(0,0),(0,0)),mode='edge')
    atlas[quarter*256:(quarter+1)*256] = tile
atlas.tofile(args.output)
