"""Bake a periodic one-metre lime/oxide relief tile. RG slope, B pigment, A roughness."""
import argparse
import random
from pathlib import Path

EDGE = 1024


def bake():
    rng = random.Random(8071)
    relief = [0.0] * (EDGE * EDGE)
    for size, gain in [(8, .25), (32, .19), (128, .16), (512, .12), (1024, .09)]:
        grid = [rng.uniform(-gain, gain) for _ in range(size * size)]
        stride = EDGE // size
        for y in range(EDGE):
            j, fy = divmod(y, stride)
            t = fy / stride
            t = t*t*(3-2*t)
            r, s = size*j, size*((j+1) % size)
            row = [grid[r+k]*(1-t)+grid[s+k]*t for k in range(size)]
            for x in range(EDGE):
                i, fx = divmod(x, stride)
                u = fx / stride
                relief[y*EDGE+x] += row[i]+(row[(i+1) % size]-row[i])*u*u*(3-2*u)
    result = bytearray()
    for i, h in enumerate(relief):
        x, y = i % EDGE, i // EDGE
        dx = relief[y*EDGE+(x-1)%EDGE]-relief[y*EDGE+(x+1)%EDGE]
        dy = relief[(y-1)%EDGE*EDGE+x]-relief[(y+1)%EDGE*EDGE+x]
        result.extend(max(0, min(255, round(v))) for v in
                      (128+142*dx, 128+142*dy, 137+176*h, 177-95*h+79*abs(dx)))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with args.output.open("xb") as out:
        out.write(bake())
