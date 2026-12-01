"""Offline wheel-relative fit for Kavya's 12 identical seated samples.

Input and output positions are seated-pelvis-relative metres. This private
art helper consumes the original skin influences and the reduced body mesh;
it is not a runtime animation system. The wheel frame must match the game's
steering mesh and driver anchor.
"""
import numpy as np
from pathlib import Path
import runpy

limb_fit = runpy.run_path(str(Path(__file__).with_name("grip_relax.py")))
relax_limb, tube_distance = limb_fit["relax_limb"], limb_fit["tube_distance"]

# Bind-space Z coordinates of the four fingers on each original hand.
FINGER_TRACKS = {
    'L': [-.040, -.013, .012, .043],
    'R': [-.063, -.040, -.013, .017],
}


def press_grip(rest, rig_target, guide, bind, triangles, arms, *, pad_weight=16., skin=.0005, clearance=.0035):
    fitted = rig_target.copy()
    distances, normals = tube_distance(guide)
    axial = normals @ [0, .30218, -.95325]
    for side, arm, hand in arms:
        tracks = FINGER_TRACKS[side]
        track = np.argmin(np.abs(bind[:, 2, None] - tracks), axis=1)
        fingers = (hand > .55) & (abs(bind[:, 0]) > .159) & (bind[:, 1] < .755)
        pads = {}
        for index in range(4):
            eligible = np.flatnonzero(fingers & (track == index) & (axial < -.22))
            if not eligible.size:
                raise ValueError(f"Missing seated finger pad on {side} digit {index}")
            vertex = eligible[np.argmin(distances[eligible])]
            pads[vertex] = guide[vertex] - (distances[vertex]-skin)*normals[vertex]
        # The palm pad opposes the distal digits across the driver-facing quadrant.
        palm = np.flatnonzero((hand > .7) & (bind[:, 1] > .752) & (bind[:, 1] < .806)
                              & (np.abs(bind[:,0]) > .156) & (axial > .30))
        if not palm.size:
            raise ValueError(f"Missing seated palm pad on {side}")
        vertex = palm[np.argmin(distances[palm])]
        pads[vertex] = guide[vertex] - (distances[vertex]-skin)*normals[vertex]
        fitted = relax_limb(rest, fitted, triangles, arm, hand, iterations=65, pads=pads,
                            pad_weight=pad_weight, clearance=clearance)
    return fitted


def between(a, b):
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    v = np.cross(a, b)
    c = np.dot(a, b)
    skew = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + skew + skew @ skew / max(1e-8, 1 + c)


def rotate_normals(rest, final, normals, triangles, seam_groups):
    """Rotate each original normal by its incident edges' least-squares frame."""
    edges = np.unique(np.sort(triangles[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=1), axis=0)
    i, j = edges.T
    reference = rest[i] - rest[j]
    deformed = final[i] - final[j]
    covariance = np.zeros((len(rest), 3, 3))
    outer = deformed[:, :, None] * reference[:, None, :]
    np.add.at(covariance, i, outer)
    np.add.at(covariance, j, outer)
    # UV splits that share geometry and skinning must share one normal frame.
    group_covariance = np.zeros((int(seam_groups.max()) + 1, 3, 3))
    np.add.at(group_covariance, seam_groups, covariance)
    covariance = group_covariance[seam_groups]
    u, singular, vh = np.linalg.svd(covariance)
    u[:, :, -1] *= np.where(np.linalg.det(u @ vh) < 0, -1, 1)[:, None]
    rotations = u @ vh
    result = normals.copy()
    valid = singular[:, 1] > 1e-12
    result[valid] = np.einsum('nij,nj->ni', rotations[valid], normals[valid])
    length = np.linalg.norm(result, axis=1)
    result /= np.maximum(length[:, None], 1e-12)
    return result


def fit(bind, positions, normals, triangles, weights, pivots):
    """Fit the cached seat; keep original poses outside this operation."""
    bind = np.asarray(bind, dtype=float)
    b = bind[:, :3]
    # The original stream stores positions in millimetres; use those exact
    # starting coordinates so the calibration is reproducible on the asset.
    rest = np.rint(np.asarray(positions, dtype=float) * 1000) / 1000
    original_normals = np.asarray(normals, dtype=float)
    triangles = np.asarray(triangles, dtype=int).reshape(-1, 3)
    output = rest.copy()
    radius = .032
    for side in ('L', 'R'):
        sign = 1 if side == 'L' else -1
        tracks = np.array(FINGER_TRACKS[side])
        centers = np.array([.218, .210, .200, .184] if side == 'L' else [-.214, -.213, -.200, -.180])
        track_weights = np.exp(-((b[:, 2, None] - tracks[None, :]) / .017) ** 2)
        center = (track_weights * centers).sum(1) / np.maximum(track_weights.sum(1), 1e-100)
        nearest = np.min(np.abs(b[:, 2, None] - tracks), axis=1)
        influence = np.clip((.024 - nearest) / .012, 0, 1)
        influence = influence * influence * (3 - 2 * influence)
        thumb = np.clip((np.abs(b[:, 0]) - .145) / .025, 0, 1)
        thumb = thumb * thumb * (3 - 2 * thumb)
        fade = np.clip((.825 - b[:, 1]) / .035, 0, 1)
        fade = fade * fade * (3 - 2 * fade)
        hand, forearm, upper = (weights[part + '_' + side] for part in ('hand', 'forearm', 'upper_arm'))
        influence *= thumb * fade * hand

        # Unroll bind-space finger lengths around the canted 32×10 wheel.
        q = b[:, 2] - np.mean(tracks)
        theta0 = np.deg2rad(172 if side == 'L' else 12)
        theta = theta0 + np.sign(np.cos(theta0)) * q / .182
        cos, sin = np.cos(theta), np.sin(theta)
        wheel = np.column_stack((.365 + .1735 * cos, .87 + .1735 * sin, -.165 - .055 * sin))
        axial = np.array([0, .30218, .95325])
        outward = np.column_stack((cos, sin, np.zeros(len(cos))))
        outward -= np.outer(outward @ axial, axial)
        outward /= np.linalg.norm(outward, axis=1)[:, None]
        s = .796 - b[:, 1]
        phi = np.maximum(0, s - .044) / radius
        section = radius + sign * (b[:, 0] - center)
        radial = np.where(s <= .044, section, section * np.cos(phi))
        axial_offset = np.where(s <= .044, .044 - s, -section * np.sin(phi))
        target = wheel + outward * radial[:, None] + np.outer(axial_offset, axial)
        target = np.column_stack((.365 - target[:, 0], target[:, 1] - .56, .2 - target[:, 2]))

        # Rigid palm/knuckle fit and two-bone arm solve before the finger arc.
        anchors = (hand > .95) & (s > -.015) & (s < .04) & (nearest < .014) & (thumb > .95)
        if anchors.sum() < 6:
            raise ValueError('Insufficient hand anchors for seated grip')
        source, goal = rest[anchors], target[anchors]
        ca, cb = source.mean(0), goal.mean(0)
        u, _, vt = np.linalg.svd((source - ca).T @ (goal - cb))
        rotation = u @ vt
        if np.linalg.det(rotation) < 0:
            u[:, -1] *= -1
            rotation = u @ vt
        aligned = (rest - ca) @ rotation + cb
        shoulder, elbow, wrist = (pivots[part + '_' + side] for part in ('upper_arm', 'forearm', 'hand'))
        desired = (wrist - ca) @ rotation + cb
        vector = desired - shoulder
        distance = np.linalg.norm(vector)
        upper_len, fore_len = np.linalg.norm(elbow - shoulder), np.linalg.norm(wrist - elbow)
        if not abs(upper_len - fore_len) < distance < upper_len + fore_len:
            raise ValueError('The seated grip target is outside the arm reach')
        axis = vector / distance
        along = (upper_len ** 2 - fore_len ** 2 + distance ** 2) / (2 * distance)
        bend = elbow - shoulder - axis * np.dot(elbow - shoulder, axis)
        bend /= np.linalg.norm(bend)
        new_elbow = shoulder + axis * along + bend * np.sqrt(max(0, upper_len ** 2 - along ** 2))
        upper_rotation = between(elbow - shoulder, new_elbow - shoulder)
        fore_rotation = between(wrist - elbow, desired - new_elbow)
        upper_pos = (rest - shoulder) @ upper_rotation.T + shoulder
        fore_pos = (rest - elbow) @ fore_rotation.T + new_elbow
        output += (upper_pos - rest) * upper[:, None] + (fore_pos - rest) * forearm[:, None]
        output += (aligned - rest) * hand[:, None] + (target - aligned) * influence[:, None]

    # Treat identical UV-split render vertices as one geometry vertex during
    # both relaxation passes; their incident faces contribute to the same fit.
    props = [weights[part + '_' + side] for side in ('L', 'R')
             for part in ('hand', 'forearm', 'upper_arm')]
    keys = np.column_stack((bind[:, :6], rest, *props))
    _, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    welded_rest, welded_target = rest[first], output[first]
    welded_triangles = inverse[triangles]
    arms = []
    guide = welded_target.copy()
    for side in ('L', 'R'):
        hand = weights['hand_' + side][first]
        arm = hand + weights['forearm_' + side][first] + weights['upper_arm_' + side][first]
        arms.append((side, arm, hand))
        guide = relax_limb(welded_rest, guide, welded_triangles, arm, hand, strength=.45)
    welded = press_grip(welded_rest, welded_target, guide, bind[first], welded_triangles, arms,
                        pad_weight=16, skin=.0005, clearance=.0035)
    output = welded[inverse]
    return output, rotate_normals(rest, output, original_normals, triangles, inverse)
