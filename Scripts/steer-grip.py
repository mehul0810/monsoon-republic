"""Offline steering samples for the private driver; all positions are pelvis-relative metres."""
import numpy as np
from pathlib import Path
import runpy

lib = runpy.run_path(str(Path(__file__).with_name('seat-grip-fit.py')))
between = lib['between']
rotate_normals = lib['rotate_normals']
relax_limb = lib['relax_limb']


def rotation(axis, angle):
    axis = axis / np.linalg.norm(axis)
    x, y, z = axis
    skew = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + np.sin(angle) * skew + (1 - np.cos(angle)) * (skew @ skew)


def bone_point(source, neutral, weight, pivot):
    # Infer the fitted joint frame from the matching original influenced skin.
    selected = weight > .80
    if np.count_nonzero(selected) < 6:
        raise ValueError('Insufficient steering joint vertices')
    a, b = source[selected], neutral[selected]
    ca, cb = a.mean(0), b.mean(0)
    u, _, vh = np.linalg.svd((a - ca).T @ (b - cb))
    turn = u @ vh
    if np.linalg.det(turn) < 0:
        u[:, -1] *= -1
        turn = u @ vh
    return (pivot - ca) @ turn + cb


def fit(bind, baseline, neutral, normals, triangles, weights, pivots, angle):
    if angle == 0:
        return neutral, normals
    bind = np.asarray(bind, dtype=float)
    source = np.rint(np.asarray(baseline) * 1000) / 1000
    rest = np.asarray(neutral, dtype=float)
    original_normals = np.asarray(normals, dtype=float)
    triangles = np.asarray(triangles, dtype=int).reshape(-1, 3)
    props = [weights[part + '_' + side] for side in ('L', 'R')
             for part in ('hand', 'forearm', 'upper_arm')]
    keys = np.column_stack((bind[:, :6], source, *props))
    _, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    skin, ref, original = bind[first], rest[first], source[first]
    tris = inverse[triangles]
    fit_weights = {k: v[first] for k, v in weights.items()}
    # Wheel centre and positive axis converted from car space by DriverEntry.
    axis = np.array([0, .055, -.1735])
    center = np.array([0, .31, .365])
    turn = rotation(axis, angle)
    rigid = (ref - center) @ turn.T + center
    output = ref.copy()
    fixed = []
    for side in ('L', 'R'):
        hand, forearm, upper = (fit_weights[p + '_' + side] for p in ('hand', 'forearm', 'upper_arm'))
        shoulder = bone_point(original, ref, upper, pivots['upper_arm_'+side])
        elbow = bone_point(original, ref, forearm, pivots['forearm_'+side])
        wrist = bone_point(original, ref, hand, pivots['hand_'+side])
        desired = (wrist - center) @ turn.T + center
        vector = desired - shoulder
        distance = np.linalg.norm(vector)
        length1, length2 = np.linalg.norm(elbow - shoulder), np.linalg.norm(wrist - elbow)
        if not abs(length1 - length2) < distance < length1 + length2:
            raise ValueError(f'Steering target outside arm reach on {side}')
        axis_to_wrist = vector / distance
        along = (length1**2 - length2**2 + distance**2) / (2 * distance)
        bend = elbow - shoulder-axis_to_wrist * np.dot(elbow - shoulder,axis_to_wrist)
        bend_length = np.linalg.norm(bend)
        if bend_length < 1.e-8:
            raise ValueError(f'Undefined elbow bend on {side}')
        bend /= bend_length
        # Positive-lock elbow poles ease apart only at the end of the turn.
        # The asymmetric offsets preserve sleeve clearance around each arm.
        ease = np.clip((angle / (np.pi / 4) - .6) / .4, 0, 1)
        ease = ease * ease * (3 - 2 * ease)
        bend = rotation(axis_to_wrist, (.35 if side == 'L' else -.15) * ease) @ bend
        target_elbow = shoulder + axis_to_wrist * along + bend * np.sqrt(max(0, length1**2 - along**2))
        upper_pos = (ref - shoulder) @ between(elbow - shoulder,target_elbow - shoulder).T + shoulder
        fore_pos = (ref - elbow) @ between(wrist - elbow,desired - target_elbow).T + target_elbow
        output += (upper_pos - ref)*upper[:,None]+(fore_pos - ref)*forearm[:,None]+(rigid - ref)*hand[:,None]
        # All vertices of each hand surface are carried exactly with the wheel.
        patch = (hand > .40) & (skin[:, 1] < .81)
        if not np.any(patch):
            raise ValueError(f'Missing steering hand patch on {side}')
        fixed.append(patch)
        output[patch] = rigid[patch]
    for side, patch in zip(('L', 'R'), fixed):
        hand = fit_weights['hand_'+side]
        arm = hand+fit_weights['forearm_'+side]+fit_weights['upper_arm_'+side]
        output = relax_limb(ref, output, tris, arm, hand, strength=.45,
                            fixed=patch, avoid_wheel=False)
        output[patch] = rigid[patch]
    result = output[inverse]
    # The gaze solver owns neck and head motion, including at steering lock.
    protected = weights['neck_head'] > .001
    result[protected] = rest[protected]
    result_normals = rotate_normals(rest, result, original_normals, triangles, inverse)
    result_normals[protected] = original_normals[protected]
    # Rigid hands use the exact wheel normal rotation, not a smoothed estimate.
    mask = (fixed[0] | fixed[1])[inverse]
    result_normals[mask] = original_normals[mask] @ turn.T
    return result, result_normals
