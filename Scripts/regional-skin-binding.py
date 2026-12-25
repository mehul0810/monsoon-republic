"""Repair distal wrist/finger influences that cross the A-pose leg silhouette.

The fitted donor's automatic weighting incorrectly assigned some fingertips
to thighs/shins. Keep fingers with the hand and smoothly blend the wrist back
to the forearm using its actual fitted axis, independent of clothing height.
This module operates on the serialized runtime coordinate convention (metres).
"""
import math


def corrected_distal_weights(vertex, influence, joints):
    """Return the original influence, or a bounded forearm/hand influence."""
    x, y, z = vertex[:3]
    lower, hand = (8, 9) if x >= 0 else (12, 13)
    wrist, elbow = joints[hand], joints[lower]
    height = max(j[1] for j in joints) * 1.10
    if not (abs(x) >= abs(wrist[0]) * .84
            and wrist[1] - height * .18 <= y <= wrist[1] + height * .025):
        return influence
    axis = tuple(w - e for w, e in zip(wrist, elbow))
    length = math.sqrt(sum(v * v for v in axis))
    if length < 1e-6:
        return influence
    along = sum((v - w) * a for v, w, a in zip((x, y, z), wrist, axis)) / length
    # The hand is a rigid distal phalanx group in this 22-joint rig. Only
    # the short wrist transition carries forearm influence.
    blend = max(0., min(1., (along + .045) / .061))
    blend = round(blend * blend * (3 - 2 * blend), 6)
    return {"joints": [hand, lower, 0, 0],
            "weights": [blend, round(1 - blend, 6), 0, 0]}


def global_joint_centres(joints):
    """Identity-oriented canonical bind transforms, ordered parents first."""
    centres = []
    for joint in joints:
        local = joint["rest"][:3]
        if "parent" in joint:
            local = [a + b for a, b in zip(local, centres[joint["parent"]])]
        centres.append(local)
    return centres
