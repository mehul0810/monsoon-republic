"""Original brocade and painted fascia. Pure Python, no imported imagery or fonts."""
import math
import random
import sys
from pathlib import Path


def brocade():
    # Linear channels: ground value, metal thread, transverse slope, roughness.
    rng = random.Random(8103)
    data = bytearray()
    warp = [rng.randrange(-17, 18) for _ in range(1024)]
    for y in range(1024):
        weft = rng.randrange(-14, 15)
        for x in range(1024):
            u, v = x / 1024, y / 1024
            edge = min(u, 1-u)
            hem = min(v, 1-v)
            band = min(edge, hem*1.66)
            a = (u*6 + (int(v*10)%2)*.5) % 1 - .5
            b = (v*10) % 1 - .5
            r = math.hypot(a,b)
            petal = math.cos(8*math.atan2(b,a))
            gold = (r < .17+.085*petal or .282 < r < .313) and band > .113
            if band < .11:
                wave = (v*32 if edge < hem*1.66 else u*20) % 1
                vine = abs(wave-.5)*.092
                gold = (.012 < band < .022 or .087 < band < .099
                        or abs(band-.031-vine) < .009 or abs(band-.077+vine) < .006)
            thread = (x//2 + y//3) % 2
            grain = warp[x]+weft+rng.randrange(-9,10)
            data.extend((157+grain+thread*26, 211+grain if gold else 0,
                         91+thread*72+warp[x], (93 if gold else 157)+weft))
    return data


def fascia():
    # Four hand-plotted letters on a dark teak board with double brass keylines.
    glyphs = [
        [(1,.86),(.83,.99),(.23,.99),(.04,.81),(.08,.63),(.87,.41),(.98,.22),(.83,.04),(.17,.02),(0,.16)],
        [(.5,.01),(.5,.99)], [(0,.99),(0,.01),(.98,.01),(.98,.15)],
        [(0,.01),(0,.99)], [(1,.99),(.06,.46)], [(.36,.63),(1,.01)]]
    strokes = []
    for path, offset in zip(glyphs, [0,1,2,3,3,3]):
        for (a,b),(c,d) in zip(path,path[1:]):
            strokes.append((.7+offset*.88+.55*a,b,.55*(c-a),d-b,.047))
    for x,y in [(1.855,0),(1.855,1),(2.46,1),(3.34,0),(3.34,1)]:
        strokes.append((x-.16,y,.32,0,.02))
    rng = random.Random(1181)
    data = bytearray()
    for j in range(512):
        grain = rng.randrange(-9,10)
        for i in range(512):
            x,y = (i+.5)/512*4.6, (j+.5)/512*1.7-.35
            rim = min(x,4.6-x,y+.35,1.35-y)
            ink = .057 < rim < .078 or .12 < rim < .13
            for a,b,dx,dy,w in strokes:
                t = min(1,max(0,((x-a)*dx+(y-b)*dy)/(dx*dx+dy*dy)))
                if (x-a-t*dx)**2+(y-b-t*dy)**2 < w*w:
                    ink = True
                    break
            noise = grain + rng.randrange(-9,10)
            color = (231,180,97) if ink else (55,34,26)
            data.extend([c+noise for c in color]+[255 if ink else 0])
    return data


if __name__ == '__main__':
    for name, bake in [('silk-brocade',brocade),('silk-fascia',fascia)]:
        pixels = bake()
        with (Path(sys.argv[1])/(name+'.rgba')).open('xb') as out:
            out.write(pixels)
