#!/usr/bin/env python3
"""Bake only the right-arm weights and joint origins for the photo cast."""
import hashlib
import json
import math
import struct
import sys
from pathlib import Path


BINDING_SHA256 = {
    'kavya': '783736e085b15c88d8bf913bb9d273f5eaec1da9e32cc9467fbd9c6b5acfd4fe',
    'idris': 'de16f4a646f6597835a9632412d59840f4ad5e46f8028bbacc47b3db0c81c5be',
}


def bake(actor, source, output):
    mesh = (source / (actor + '-photo.mesh.json')).read_bytes()
    binding_bytes = (source / (actor + '-photo-bind.json')).read_bytes()
    if hashlib.sha256(binding_bytes).hexdigest() != BINDING_SHA256[actor]:
        raise ValueError(f'Unexpected {actor} binding')
    binding = json.loads(binding_bytes)
    if binding.get('actor', '').lower() != actor or binding.get('meshSHA256') != hashlib.sha256(mesh).hexdigest():
        raise ValueError(f'Mismatched {actor} mesh and skin')
    vertices = json.loads(mesh)['vertices']
    weights = binding['vertices']
    if len(vertices) != len(weights) or not 0 < len(weights) <= 4096:
        raise ValueError('Unexpected vertex count')
    for name in ('upper_arm.R', 'forearm.R'):
        if len(binding['joints'][name]) != 3 or any(not math.isfinite(x) for x in binding['joints'][name]):
            raise ValueError('Invalid pivot')
    payload = bytearray(struct.pack('<4sI', b'GRT1', len(weights)))
    for name in ('upper_arm.R', 'forearm.R'):
        payload += struct.pack('<4f', *binding['joints'][name], 0)
    for row in weights:
        if any(not math.isfinite(weight) or weight < 0 or weight > 1 for _, weight in row):
            raise ValueError('Invalid weights')
        named = dict(row)
        forearm = min(1., named.get('forearm.R', 0.) + named.get('hand.R', 0.))
        shoulder = min(1., forearm + named.get('upper_arm.R', 0.))
        payload += bytes([round(shoulder * 255), round(forearm * 255)])
    output.write_bytes(payload)


if __name__ == '__main__':
    folder, dest = map(Path, sys.argv[1:3])
    for name in ('kavya', 'idris'):
        bake(name, folder, dest / (name + '-photo.greet'))
