"""Paint a local-space facial pigment multiplier and linear roughness for the original V14 head."""
import math
from pathlib import Path

size = 128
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
        for value in pigment:
            v = max(.01,min(1,value*shade/2))
            data.append(round(255*(1.055*v**(1/2.4)-.055)))
        data.append(round(255*rough))
out = Path(__file__).resolve().parents[1]/"Assets/District/kavya-complexion.rgba"
out.write_bytes(data)
