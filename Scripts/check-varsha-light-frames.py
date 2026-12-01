#!/usr/bin/env python3
"""Compare matched native Varsha Tea captures; report sampled image-space changes.

Example: python3 Scripts/check-varsha-light-frames.py CONTROL CANDIDATE
Inputs must be the same district-frames route and 1024x576 render settings.
These fixed pixel regions are image checks, not world-space light-volume tests.
"""
import argparse
import json
import os
import stat
import struct
import tempfile
import subprocess
import sys
from pathlib import Path

WIDTH, HEIGHT = 1024, 576
# Coordinates use top-left image origin. Exclude moving people from the guard.
REGIONS = {
    'threshold-daylight.png': {'ceiling_lamp': (440, 35, 545, 105), 'back_counter': (310, 155, 570, 250), 'floor': (25, 390, 300, 550)},
    'threshold-evening.png': {'ceiling_lamp': (440, 35, 545, 105), 'back_counter': (310, 155, 570, 250), 'floor': (25, 390, 300, 550)},
    'pour-daylight.png': {'tile_shelf': (330, 130, 900, 255), 'counter_front': (600, 310, 950, 420), 'floor': (30, 480, 300, 555)},
    'pour-evening.png': {'tile_shelf': (330, 130, 900, 255), 'counter_front': (600, 310, 950, 420), 'floor': (30, 480, 300, 555)},
    'tea-display.png': {'interior_lamp': (380, 100, 455, 190), 'exterior_guard': (830, 115, 990, 280)},
    'tea-display-evening.png': {'interior_lamp': (380, 100, 455, 190), 'exterior_guard': (830, 115, 990, 280)},
    'door-greet-prompt.png': {'dev_face': (561, 204, 591, 241), 'amara_face': (607, 160, 639, 213)},
}


def read_frame(path):
    # Read once from an actual bounded regular file. Never pass its path to ffmpeg.
    fd = os.open(path, os.O_RDONLY | getattr(os, 'O_NOFOLLOW', 0) | getattr(os, 'O_NONBLOCK', 0))
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_size > 8 * 1024 * 1024:
            raise ValueError(f'{path}: expected regular PNG no larger than 8 MiB')
        with os.fdopen(fd, 'rb', closefd=False) as source:
            data = source.read(8 * 1024 * 1024 + 1)
    finally:
        os.close(fd)
    if len(data) > 8 * 1024 * 1024 or len(data) < 33:
        raise ValueError(f'{path}: invalid PNG size')
    if data[:8] != b'\x89PNG\r\n\x1a\n' or data[8:16] != b'\x00\x00\x00\x0dIHDR':
        raise ValueError(f'{path}: invalid PNG header')
    if struct.unpack('>II', data[16:24]) != (WIDTH, HEIGHT):
        raise ValueError(f'{path}: expected {WIDTH}x{HEIGHT}')
    # Crop fixes the output size even if a malformed decoder input disagrees with IHDR.
    with tempfile.TemporaryFile() as out:
        subprocess.run(['ffmpeg', '-v', 'error', '-f', 'image2pipe', '-vcodec', 'png',
                        '-protocol_whitelist', 'pipe', '-i', 'pipe:0', '-frames:v', '1', '-vf', 'crop=1024:576:0:0',
                        '-f', 'rawvideo', '-pix_fmt', 'rgb24', 'pipe:1'], input=data,
                       stdout=out, stderr=subprocess.DEVNULL, check=True, timeout=10)
        out.seek(0)
        decoded = out.read(WIDTH * HEIGHT * 3 + 1)
    if len(decoded) != WIDTH * HEIGHT * 3:
        raise ValueError(f'{path}: unexpected decoded size')
    return decoded


def stats(before, after, bounds):
    x0, y0, x1, y1 = bounds
    delta_hist = [0] * 256
    sums = [0, 0]
    clipping = [0, 0]
    count = (x1-x0)*(y1-y0)
    for y in range(y0, y1):
        for x in range(x0, x1):
            i = (y*WIDTH+x)*3
            # Integer approximation of Rec. 709 luma on display-encoded RGB.
            a = (54*before[i]+183*before[i+1]+19*before[i+2]) >> 8
            b = (54*after[i]+183*after[i+1]+19*after[i+2]) >> 8
            sums[0] += a; sums[1] += b
            clipping[0] += a >= 250; clipping[1] += b >= 250
            delta_hist[abs(a-b)] += 1
    acc = 0
    for p95, n in enumerate(delta_hist):
        acc += n
        if acc >= count*.95:
            break
    absolute = sum(i*n for i,n in enumerate(delta_hist)) / count
    return {'bounds': bounds, 'control_luma': round(sums[0]/count, 3), 'candidate_luma': round(sums[1]/count, 3),
            'mean_abs_luma_change': round(absolute, 3), 'p95_abs_luma_change': p95,
            'control_clipped_fraction': round(clipping[0]/count, 5), 'candidate_clipped_fraction': round(clipping[1]/count, 5)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('control', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('--neutral', action='store_true', help='Allow identical frames for baseline self-check')
    args = parser.parse_args()
    result = {}
    failures = []
    for filename, regions in REGIONS.items():
        a, b = read_frame(args.control/filename), read_frame(args.candidate/filename)
        result[filename] = {name: stats(a,b,rect) for name,rect in regions.items()}
        if 'exterior_guard' in regions:
            value = result[filename]['exterior_guard']['mean_abs_luma_change']
            if value > 1.0:
                failures.append(f'{filename}: exterior mean change {value} > 1/255')
    interior_changes = [entry['mean_abs_luma_change'] for name, regions in result.items()
                        for region, entry in regions.items() if name != 'door-greet-prompt.png' and region != 'exterior_guard']
    if not args.neutral and max(interior_changes, default=0) < 1.0:
        failures.append('candidate has no sampled interior region with mean absolute luma change >= 1/255')
    print(json.dumps({'coordinate_system':'1024x576, top-left', 'regions':result, 'failures':failures}, indent=2))
    return bool(failures)

if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        print(f'Frame check failed: {exc}', file=sys.stderr)
        sys.exit(2)
