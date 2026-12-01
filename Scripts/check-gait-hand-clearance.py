"""Offline surface diagnostic of the shipped Kavya gait streams.

Run: Blender -b --factory-startup --disable-autoexec WORKBENCH.blend \
  --python-exit-code 1 --python Scripts/check-gait-hand-clearance.py
Tests sampled baked poses and CPU reconstruction of runtime upper-body warp.
Run the normal simulation coverage with `swift test --filter HandFitCaptureTests`.
To add fixed-step foot-fit samples, set HAND_FIT_MANIFEST to a new file path
when running that test, then append `-- MANIFEST.json` to the Blender command.
Without a manifest, foot fit is not tested. Append `-- --steering` instead
to check seated steering and lock-direction entry/exit surface samples.
Overlap reports triangle crossings, not a watertight-volume penetration depth.
"""
import json
import hashlib
import math
from pathlib import Path
import runpy
import struct
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np

approved = '106009be56edbf8358895d6bada4192a5320a85f97707e45148677f09f1ad633'
source = Path(bpy.data.filepath)
hash_source = hashlib.sha256()
with source.open('rb') as file:
    for block in iter(lambda: file.read(1024 * 1024), b''):
        hash_source.update(block)
if hash_source.hexdigest() != approved:
    raise ValueError('The diagnostic requires the original approved V14 workbench')

root = Path(__file__).resolve().parents[1]
assets = root / 'Assets' / 'District'
arguments = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
steering_mode = arguments == ['--steering']


def bounded_read(path, limit):
    with path.open('rb') as file:
        data = file.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f'Asset exceeds diagnostic budget: {path}')
    return data


def read_mesh(name):
    data = json.loads(bounded_read(assets / (name + '.mesh.json'), 4 * 1024 * 1024))
    vertices, indices = data['vertices'], data['indices']
    if not 1 <= len(vertices) <= 4096 or not 1 <= len(indices) <= 12288 or len(indices) % 3:
        raise ValueError(f'Unexpected bounded mesh size: {name}')
    if any(not isinstance(i, int) or isinstance(i, bool) or not 0 <= i < len(vertices) for i in indices):
        raise ValueError(f'Invalid mesh indices: {name}')
    values = np.asarray(vertices, dtype=np.float32)
    if values.ndim != 2 or values.shape[1] < 6 or not np.isfinite(values).all():
        raise ValueError(f'Invalid vertex data: {name}')
    return data

body = read_mesh('kavya')
cloth = read_mesh('kavya-outfit')
bind = np.asarray(body['vertices'], dtype=np.float32)[:, :3]
cloth_bind = np.asarray(cloth['vertices'], dtype=np.float32)[:, :3]
scene = bpy.data.scenes['NPC V14 | Kavya']
bpy.context.window.scene = scene
scene.frame_set(1)
skin = bpy.data.objects['NPC V14 | Kavya | Skin']
for mod in skin.modifiers:
    if mod.type == 'SUBSURF':
        mod.show_viewport = False
part = body['submeshes'][0]
tri = np.asarray(body['indices'][part['indexStart']:part['indexStart'] + part['indexCount']], dtype=np.int32).reshape(-1, 3)
body_count = int(tri.max()) + 1
weights = runpy.run_path(str(root / 'Scripts' / 'bake-kavya-motion.py'))['body_weights'](scene, skin, bind[:body_count], 3000)
hand = np.array([sum(w for n, w in entry if n.startswith('hand.')) for entry in weights])
arm = np.array([sum(w for n, w in entry if n.startswith(('hand.', 'forearm.', 'upper_arm.', 'collar.'))) for entry in weights])
# Require all corners of a face to be hand-dominated and below the wrist.
# This removes the sleeve seam and arm-body connected surface from the query.
hands = [tri[np.all((hand[tri] > .55) & (sign * bind[tri, 0] > 0) & (bind[tri, 1] < .81), axis=1)] for sign in (1, -1)]
torso = tri[np.all((arm[tri] < .10) & (bind[tri, 1] > .40) & (bind[tri, 1] < 1.45), axis=1)]
ctri = np.asarray(cloth['indices'], dtype=np.int32).reshape(-1, 3)
# The garment is a separate mesh: check every panel and sleeve against the
# hand patch. No hand triangles are included in this target.
cloth_tri = ctri
print('PATCHES hand L/R, non-arm body, garment:', *(len(x) for x in hands), len(torso), len(cloth_tri), flush=True)
if min(*(len(x) for x in hands), len(torso), len(cloth_tri)) == 0:
    raise RuntimeError('A geometry query patch is empty')

def poses(name, count):
    data = bounded_read(assets / (name + '.poses'), 16 + count * 12 * 12 * 12)
    if len(data) < 16: raise ValueError('Truncated pose stream')
    magic, vertices, clips, frames = struct.unpack_from('<4sIII', data)
    print(name, hashlib.sha256(data).hexdigest(), flush=True)
    if (magic, vertices, clips, frames) != (b'KVP1', count, 12, 12) or len(data) != 16 + count * clips * frames * 12:
        raise ValueError('Unexpected bounded pose stream')
    return np.frombuffer(data, dtype='<i2', offset=16).reshape(12, 12, count, 6)[:, :, :, :3].astype(np.float32) * .001

bp, cp = poses('kavya', len(bind)), poses('kavya-outfit', len(cloth_bind))

def sample(stream, clip, cycle):
    phase = (cycle % 1) * 12
    k = int(phase); t = phase - k
    previous, a, b, nxt = (stream[clip, (k + n) % 12] for n in (-1, 0, 1, 2))
    def tangent(x, y):
        same = x * y > 0
        den = np.where(same, x + y, 1)
        return np.where(same, 2 * x * y / den, 0)
    d = b - a
    m0 = tangent(a - previous, d); m1 = tangent(d, nxt - b)
    return np.clip(a + t * (m0 + t * ((3*d - 2*m0 - m1) + t*(m0 + m1 - 2*d))), np.minimum(a, b), np.maximum(a, b))

def tree(vertices, triangles):
    return BVHTree.FromPolygons([Vector(p) for p in vertices], triangles.tolist(), all_triangles=True, epsilon=0)

# A surface may split one position into different indices at a UV or normal
# seam. Faces meeting at such a corner are neighbours in the original hand.
hand_corners = {side: [frozenset(tuple(bind[i]) for i in face) for face in faces]
                for side, faces in zip(('L', 'R'), hands)}
body_corners = [frozenset(tuple(bind[i]) for i in face) for face in tri]
hand_faces = {side: {tuple(face) for face in faces} for side, faces in zip(('L', 'R'), hands)}

def self_crossings(hand_tree, side):
    corners = hand_corners[side]
    return [(a, b) for a, b in hand_tree.overlap(hand_tree) if a < b and corners[a].isdisjoint(corners[b])]

def other_skin_crossings(hand_tree, skin_tree, side):
    # The complete skin includes the opposite arm and hand. Omit this hand's
    # own faces and the faces attached to it at a bind-space corner.
    return [(a, b) for a, b in hand_tree.overlap(skin_tree)
            if tuple(tri[b]) not in hand_faces[side] and hand_corners[side][a].isdisjoint(body_corners[b])]

raw_pivots = bounded_read(assets / 'kavya.look', 2608)
if len(raw_pivots) != 2608 or struct.unpack_from('<4sIII', raw_pivots) != (b'KLA2', 144, 3, 6):
    raise ValueError('Unexpected landmark stream')
pivots = np.frombuffer(raw_pivots, dtype='<i2', offset=16).reshape(12, 12, 3, 3).astype(np.float32) * .001
print('kavya.look', hashlib.sha256(raw_pivots).hexdigest(), flush=True)

def influences(name, count, frames):
    data = bounded_read(assets / (name + '.feet'), 16 + frames * 60 + count * 8)
    if len(data) < 16: raise ValueError('Truncated fit and head weight stream')
    magic, vertices, nframes, stride = struct.unpack_from('<4sIII', data)
    if (magic, vertices, nframes, stride) != (b'KFC2', count, frames, 8) or len(data) != 16 + frames * 60 + count * 8:
        raise ValueError('Unexpected fit and head weight stream')
    print(name + '.feet', hashlib.sha256(data).hexdigest(), flush=True)
    return np.frombuffer(data, dtype=np.uint8, offset=16 + frames * 60).reshape(count, 8).astype(np.float32) / 255

bw = influences('kavya', len(bind), 144)
cw = influences('kavya-outfit', len(cloth_bind), 0)

def linear(stream, clip, cycle):
    phase = (cycle % 1) * 12
    k = int(phase); t = phase - k
    return stream[clip, k] * (1-t) + stream[clip, (k+1)%12] * t

def check_steering():
    # Seat clip 5 stores signed steering keys at nine-degree steps. Half-key
    # poses check the actual linear interpolation, including both directions
    # through neutral, without interpolating between the two full locks.
    wheel = read_mesh('quarter-steering')
    wheel_pos = np.asarray(wheel['vertices'], dtype=np.float32)[:, :3]
    wheel_faces = np.asarray(wheel['indices'], dtype=np.int32).reshape(-1, 3)
    rim = np.asarray([face for face in wheel_faces if np.all(face < 320)], dtype=np.int32)
    if len(rim) != 640 or set(rim.flatten()) != set(range(320)):
        raise ValueError('Unexpected steering rim topology')
    edges = {}
    for face in rim:
        for a, b in zip(face, np.roll(face, -1)):
            key = tuple(sorted((int(a), int(b))))
            edges.setdefault(key, []).append((int(a), int(b)))
    if any(len(edge) != 2 or edge[0] == edge[1] for edge in edges.values()):
        raise ValueError('Steering rim is not closed with consistent winding')
    upper_arm = np.array([sum(w for n, w in entry if n.startswith(('forearm.', 'upper_arm.', 'collar.'))) for entry in weights])
    arm_faces = tri[np.all((upper_arm[tri] > .55) & (hand[tri] < .10), axis=1)]
    if not len(arm_faces): raise ValueError('Empty arm surface patch')
    print(f'STEERING patches hand L/R {len(hands[0])}/{len(hands[1])}, arm {len(arm_faces)}, wheel {len(wheel_faces)}', flush=True)
    axis = np.array([0., .055, .1735]); axis /= np.linalg.norm(axis)
    origin = np.array([.365, .87, -.165])
    anchor = np.array([.365, .56, .20], dtype=np.float32)
    failures = []

    def wheel_at(angle):
        points = wheel_pos - origin
        radians = math.radians(angle)
        return origin + points * math.cos(radians) + np.cross(axis, points) * math.sin(radians) + np.outer(points @ axis, axis) * (1 - math.cos(radians))

    def evaluate(angle, amount):
        phase = (angle / 9. % 12) / 12
        body = linear(bp, 5, phase)
        clothes = linear(cp, 5, phase)
        if amount < 1:
            body = linear(bp, 0, 0) * (1 - amount) + body * amount
            clothes = linear(cp, 0, 0) * (1 - amount) + clothes * amount
        skin_tree, cloth_tree = tree(body, tri), tree(clothes, cloth_tri)
        # The driver translates by the seat and turns 180 degrees in car space.
        car_body = body * np.array([-1, 1, -1], dtype=np.float32) + anchor
        wheel_tree = tree(wheel_at(angle), wheel_faces) if amount == 1 else None
        arm_cross = len(tree(body, arm_faces).overlap(cloth_tree)) if amount == 1 else 0
        totals = []
        for side, faces in zip(('L', 'R'), hands):
            hand_tree = tree(body, faces)
            rim_cross = len(tree(car_body, faces).overlap(wheel_tree)) if wheel_tree else 0
            totals.append((len(self_crossings(hand_tree, side)), len(other_skin_crossings(hand_tree, skin_tree, side)),
                           len(hand_tree.overlap(cloth_tree)), rim_cross))
        print(f'STEERING angle={angle:+.1f} seat={amount:.2f} hand L/R (self,skin,cloth,wheel)={totals} arm/cloth={arm_cross}', flush=True)
        if arm_cross or any(any(row) for row in totals): failures.append((angle, amount))

    for step in range(-10, 11): evaluate(step * 4.5, 1.)
    # The prior sleeve contact appeared near positive lock.
    for angle in range(28, 45):
        if angle != 36: evaluate(float(angle), 1.)
    # Test transition hand surfaces at both locks and neutral. Do not apply a
    # wheel test to the intermediate mesh-space blend: its driver root also
    # moves in car space. The established standing sleeve overlap is excluded
    # from the seated-only arm/cloth check.
    for angle in (-45., 0., 45.):
        for amount in (0., .25, .5, .75): evaluate(angle, amount)
    if failures: raise RuntimeError(f'Sampled steering surface crossings: {failures}')
    print('STEERING: 37 seated angles and 12 transition samples passed', flush=True)


if steering_mode:
    check_steering()
    sys.exit(0)


def upper(points, weights, pivot, angles, head_angles, neck_roll, rib_yaw):
    p = points.copy()
    lean_x, lean_z, yaw, pitch = angles

    def rotate(u, v, angle):
        c, s = np.cos(angle), np.sin(angle)
        return c*u+s*v, c*v-s*u

    def rotate_about(points, center, weight, rotation):
        yaw, pitch, roll = rotation
        d = points - center
        d[:, 1], d[:, 2] = rotate(d[:, 1].copy(), d[:, 2].copy(), -weight*pitch)
        d[:, 0], d[:, 2] = rotate(d[:, 0].copy(), d[:, 2].copy(), weight*yaw)
        d[:, 0], d[:, 1] = rotate(d[:, 0].copy(), d[:, 1].copy(), weight*roll)
        return center + d

    p = rotate_about(p, pivot[2], weights[:, 7], head_angles)
    p = rotate_about(p, pivot[1], weights[:, 6] + weights[:, 7], (.55*yaw, .45*pitch, neck_roll))
    span = max(.12, float(pivot[1, 1]-pivot[0, 1]))
    t = np.clip((p[:, 1]-pivot[0, 1])/span, 0, 1)
    w = t*t*(3-2*t)
    dx, dz = p[:, 0]-pivot[0, 0], p[:, 2]-pivot[0, 2]
    dx, dz = rotate(dx, dz, w*rib_yaw)
    p[:, 0] = pivot[0, 0]+dx+w*span*lean_x
    p[:, 2] = pivot[0, 2]+dz+w*span*(lean_z+.12*pitch)
    return p

# Pure paces, half-pace blends, crouch-walk and idle/walk transitions. The
# neutral plus representative combined control extremes exercise triangle
# approximation after the shared nonlinear warp, not just its point mapping.
scenarios = [('walk',1,1,0,1,0), ('walk-run',1,10,.5,1,0), ('run',10,10,0,1,0),
             ('run-sprint',10,2,.5,1,0), ('sprint',2,2,0,1,0),
             ('crouch',4,4,0,1,1), ('start-25',1,1,0,.25,0), ('start-50',1,1,0,.5,0)]
# At a full side glance the lower neck can bend 0.091 rad, plus 0.055 rad
# from lateral load. Skull counter-roll, load and baked gait tilt can reach
# 0.4 * 0.146 + 0.047 + 0.034. Exercise both agreeing and opposing rolls.
neck_roll_limit, head_roll_limit = .15, .15
extremes = [((0,0,0,0), (0,0,0), 0, 0),
            ((.075,.09,.85,.32), (.45*.85,.55*.32+.07,head_roll_limit), neck_roll_limit, .196),
            ((-.075,-.09,-.85,-.26), (-.45*.85,-.55*.26-.07,-head_roll_limit), -neck_roll_limit, -.196),
            ((.075,-.09,-.85,.32), (-.45*.85,.55*.32+.07,-head_roll_limit), neck_roll_limit, .196),
            ((-.075,.09,.85,-.26), (.45*.85,-.55*.26-.07,head_roll_limit), -neck_roll_limit, -.196)]
contacts = 0
hand_contacts = 0
skin_contacts = 0
for label, first, second, blend, stride, crouch in scenarios:
    for step in range(24):
        phase = step / 24
        bp1 = sample(bp, first, phase); cp1 = sample(cp, first, phase)
        if blend:
            bp1 = bp1 * (1-blend) + sample(bp, second, phase) * blend
            cp1 = cp1 * (1-blend) + sample(cp, second, phase) * blend
        pivot = sample(pivots, first, phase)
        if blend:
            pivot = pivot * (1-blend) + sample(pivots, second, phase) * blend
        if stride < 1:
            bp1 = linear(bp, 0, 0) * (1-stride) + bp1 * stride
            cp1 = linear(cp, 0, 0) * (1-stride) + cp1 * stride
            pivot = linear(pivots, 0, 0) * (1-stride) + pivot * stride
        for angles, head_angles, neck_roll, rib_yaw in extremes:
            bpos = upper(bp1, bw, pivot, angles, head_angles, neck_roll, rib_yaw)
            cpos = upper(cp1, cw, pivot, angles, head_angles, neck_roll, rib_yaw)
            body_tree = tree(bpos, torso); cloth_tree = tree(cpos, cloth_tri)
            skin_tree = tree(bpos, tri)
            for side, faces in zip(('L','R'), hands):
                hand_tree = tree(bpos, faces)
                crossed = self_crossings(hand_tree, side)
                if crossed and hand_contacts == 0:
                    a, b = crossed[0]
                    print(f'First hand self-intersection: {label}, phase {phase}, hand {side}, rib yaw {rib_yaw}, '
                          f'vertices {faces[a].tolist()} and {faces[b].tolist()}', flush=True)
                hand_contacts += len(crossed)
                other = other_skin_crossings(hand_tree, skin_tree, side)
                if other and skin_contacts == 0:
                    a, b = other[0]
                    print(f'Hand crosses skin: {label}, phase {phase}, hand {side}, '
                          f'vertices {faces[a].tolist()} and {tri[b].tolist()}', flush=True)
                skin_contacts += len(other)
                ids = np.unique(faces)
                for label2, target in [('body',body_tree), ('clothing',cloth_tree)]:
                    crossings = hand_tree.overlap(target)
                    closest = min((target.find_nearest(Vector(bpos[i]))[3], int(i)) for i in ids)
                    contacts += len(crossings)
                    if crossings or closest[0] < .01:
                        detail = ''
                        if crossings:
                            faces2 = torso if label2 == 'body' else cloth_tri
                            positions = bind if label2 == 'body' else cloth_bind
                            face = faces2[crossings[0][1]]
                            center = np.mean(positions[face], axis=0)
                            region = 'hip/trousers' if center[1] < .88 else 'torso/overshirt'
                            detail = f' bind_target={center.round(3).tolist()} region={region}'
                        print(f'{label} phase={phase:.4f} hand={side} angles={angles} target={label2} crossings={len(crossings)} nearest={closest[0]*1000:.2f}mm vertex={closest[1]}{detail}', flush=True)
# Optional real simulation snapshots. Matrices are column-major Metal matrices;
# apply the quantized per-vertex lanes to both body and garment before upperBody.
if arguments:
    if len(arguments) != 1:
        raise ValueError('Supply exactly one hand-fit JSON manifest')
    path = Path(arguments[0])
    with path.open('rb') as file:
        manifest_bytes = file.read(4_000_001)
    if len(manifest_bytes) > 4_000_000:
        raise ValueError('Manifest exceeds diagnostic budget')
    rows = json.loads(manifest_bytes)
    if not isinstance(rows, list) or not 1 <= len(rows) <= 1000:
        raise ValueError('Unexpected manifest sample count')
    def locomotion(stream, row):
        pace, cycle, stride, crouch, breath = (row[k] for k in ('pace', 'cycle', 'stride', 'crouch', 'breath'))
        result = linear(stream, 0, breath)
        if stride > 0 and crouch < 1:
            first, second, f = (1, 10, pace) if pace <= 1 else (10, 2, pace-1)
            moving = sample(stream, first, cycle)
            if f > 0: moving = moving*(1-f) + sample(stream, second, cycle)*f
            result = result*(1-stride) + moving*stride
        if crouch > 0:
            low = linear(stream, 3, breath)
            if stride > 0: low = low*(1-stride) + sample(stream, 4, cycle)*stride
            result = result*(1-crouch) + low*crouch
        return result
    def apply_fit(points, weights, matrices, enabled):
        if not enabled: return points
        base = np.concatenate((points, np.ones((len(points), 1), dtype=np.float32)), axis=1)
        result = points.copy()
        for lane, matrix in enumerate(matrices):
            result += weights[:, lane, None] * ((base @ matrix.T)[:, :3] - points)
        return result
    by_case = {}
    minimum = float('inf')
    for row in rows:
        label = str(row['case'])
        by_case.setdefault(label, [0, 0])
        by_case[label][0] += 1
        by_case[label][1] += int(row['enabled'] > 0)
        m = np.asarray(row['fit'], dtype=np.float32)
        if m.shape != (6, 16) or not np.all(np.isfinite(m)):
            raise ValueError('Invalid fit matrices')
        matrices = [v.reshape(4,4).T for v in m]
        pivot = np.asarray([row['waist'], row['neck'], row['head']], dtype=np.float32)
        angles = row['motion']
        if 'ribYaw' not in row:
            raise ValueError('Manifest lacks ribYaw; regenerate it with HandFitCaptureTests at this revision')
        rib_yaw = row['ribYaw']
        if not isinstance(rib_yaw, (int, float)) or not np.isfinite(rib_yaw) or abs(rib_yaw) > .196:
            raise ValueError('Invalid rib yaw')
        bpos = upper(apply_fit(locomotion(bp, row), bw, matrices, row['enabled']), bw, pivot, angles, row['headAngles'], row['neckRoll'], rib_yaw)
        cpos = upper(apply_fit(locomotion(cp, row), cw, matrices, row['enabled']), cw, pivot, angles, row['headAngles'], row['neckRoll'], rib_yaw)
        body_tree, cloth_tree = tree(bpos, torso), tree(cpos, cloth_tri)
        skin_tree = tree(bpos, tri)
        for side, faces in zip(('L','R'), hands):
            hand_tree = tree(bpos, faces)
            crossed = self_crossings(hand_tree, side)
            if crossed and hand_contacts == 0:
                a, b = crossed[0]
                print(f"First hand self-intersection: {label}, tick {row['tick']}, hand {side}, "
                      f'vertices {faces[a].tolist()} and {faces[b].tolist()}', flush=True)
            hand_contacts += len(crossed)
            other = other_skin_crossings(hand_tree, skin_tree, side)
            if other and skin_contacts == 0:
                a, b = other[0]
                print(f"Hand crosses skin: {label}, tick {row['tick']}, hand {side}, "
                      f'vertices {faces[a].tolist()} and {tri[b].tolist()}', flush=True)
            skin_contacts += len(other)
            ids = np.unique(faces)
            for target_name, target in [('body', body_tree), ('clothing', cloth_tree)]:
                crossings = hand_tree.overlap(target)
                nearest = min((target.find_nearest(Vector(bpos[i]))[3], int(i)) for i in ids)
                contacts += len(crossings)
                minimum = min(minimum, nearest[0])
                if crossings or nearest[0] < .01:
                    print(f"fit case={label} tick={row['tick']} hand={side} target={target_name} crossings={len(crossings)} nearest={nearest[0]*1000:.2f}mm vertex={nearest[1]}", flush=True)
    print(f'FIXED-STEP coverage (samples, enabled): {by_case}; nearest queried hand vertex {minimum*1000:.2f}mm', flush=True)
print(f'Hand crossings with the garment and selected body surfaces: {contacts}', flush=True)
print(f'Non-neighbouring triangle crossings within the sampled hands: {hand_contacts}', flush=True)
print(f'Hand crossings with non-adjacent faces of the full skin: {skin_contacts}', flush=True)
if contacts or hand_contacts or skin_contacts:
    raise RuntimeError("Crossing triangles found in the sampled hand poses")
