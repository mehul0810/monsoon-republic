"""Paint a local-space facial pigment multiplier and linear roughness for the original V14 head."""
import argparse
import math
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--portrait", action="store_true", help="Bake the separate tea study atlas")
portrait = parser.parse_args().portrait
size = 512 if portrait else 128
data = bytearray()
for row in range(size):
    y = 1.423 + (row + .5) / size * .186
    for col in range(size):
        x = -.089 + (col + .5) / size * .178
        side = abs(x)
        def oval(cx, cy, rx, ry):
            return math.exp(-((side-cx)/rx)**2 - ((y-cy)/ry)**2)
        # Positions are in metres on Kavya's bind head, including her existing lip projection.
        cheek = oval(.049,1.506,.025,.021)
        orbit = oval(.031,1.548,.022,.012)
        lower_lid = oval(.031,1.534,.021,.004)
        nose = oval(0,1.509,.014,.024)
        nostril = oval(.010,1.501,.0031,.0021)
        corner = oval(.024,1.477,.004,.0038)
        arch = 1.479 + .0026*math.exp(-((side-.007)/.005)**2) - .004*(side/.023)**2
        lip = math.exp(-(x/.023)**4 - ((y-arch)/.0060)**2)
        part = math.exp(-(x/.024)**4 - ((y-(arch-.0018))/.00145)**2)
        brow_height = 1.559 + .004*math.sin((side-.018)/.04*math.pi)
        brow = math.exp(-((side-.034)/.022)**4-((y-brow_height)/.0028)**2)
        # Low-amplitude varied density within the original eyebrows and pigmented regions.
        brow *= .73+.13*math.sin(2800*x+1550*y)
        fleck = .012*math.sin(360*x+32*y)*math.cos(167*y-63*x)
        pigment = [1+.14*cheek+.11*lip-.16*orbit,
                   1-.10*cheek-.32*lip-.22*orbit,
                   1-.10*cheek-.18*lip-.17*orbit]
        shade = 1-.58*brow-.40*part-.41*nostril-.12*corner-.12*lower_lid+fleck
        rough = .63-.20*nose-.13*lip-.08*cheek+.07*orbit
        if portrait:
            # Painterly masks in metres. Keep color in linear space until the
            # final encoding. Fine pigment and brow hairs are filtered by mips.
            ridge = oval(.003,1.521,.008,.028)
            trough = oval(.032,1.534,.017,.0038)
            fold = oval(.033,1.550,.017,.0018)
            philtrum = oval(.001,1.488,.003,.005)
            chin = oval(.006,1.463,.015,.0035)
            ridgelets = math.sin(x*3900 + 2*math.sin(x*850) + y*165)
            pore = math.sin(5191*x+31*math.cos(86*y))*math.cos(4054*y+471*x)
            shade *= (1+.065*ridge-.16*trough-.19*fold-.14*philtrum-.12*chin
                      -.085*lip*ridgelets-.24*brow*math.sin(4200*side-740*y)
                      +.032*pore-.18*part-.25*nostril)
            flush = .21*cheek+.27*lip+.09*nose
            pigment[0] *= 1+.29*flush
            pigment[1] *= 1-.63*flush
            pigment[2] *= 1-.38*flush
            rough = max(.29,min(.82,rough-.105*ridge-.16*lip+.06*pore+.04*brow))
        for value in pigment:
            v = max(.01,min(1,value*shade/2))
            data.append(round(255*(1.055*v**(1/2.4)-.055)))
        data.append(round(255*rough))
out = Path(__file__).resolve().parents[1]/"Assets/District/kavya-complexion.rgba"
if portrait:
    out = out.with_name("kavya-portrait.rgba")
out.write_bytes(data)
