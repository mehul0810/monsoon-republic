"""Knee-height garment poses for Kavya's seated and free-squat routines."""

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def ease(start, end, progress):
    t = max(0.0, min(1.0, (progress - start) / (end - start)))
    return t * t * (3.0 - 2.0 * t)


def source_frame(name, progress):
    lower = ease(0.14, 1.0, progress)
    return 1.0 + lower * (64.0 if name == 'reliefSeat' else 39.0)


def pose_relief(name, progress, rig, graph):
    """Track both knees with IK controls while keeping the feet supported."""
    if name == 'reliefSquat':
        squat = ease(0.31, 1.0, progress)
        hip = rig.pose.bones['hip']
        matrix = hip.matrix.copy()
        matrix.translation += Vector((0, 0.037 * squat, -0.16 * squat))
        hip.matrix = matrix
        graph.update()
        for suffix, sign in [('L', 1), ('R', -1)]:
            pole = rig.pose.bones['knee.pt.ik.' + suffix]
            matrix = pole.matrix.copy()
            matrix.translation = matrix.translation.lerp(Vector((sign * 0.26, -0.65, 0.38)), squat)
            pole.matrix = matrix
        graph.update()
    hold = ease(0.04, 0.24, progress)
    travel = ease(0.21, 0.9, progress)
    for suffix, side in [('L', 1), ('R', -1)]:
        hand = rig.pose.bones['hand.ik.' + suffix]
        hip = rig.pose.bones['hip'].matrix.translation
        knee = rig.pose.bones['shin.' + suffix].matrix.translation
        start = hip + Vector((side * 0.20, -0.055, -0.12))
        end = knee + Vector((side * 0.092, -0.045, 0.075))
        matrix = hand.matrix.copy()
        matrix.translation = matrix.translation.lerp(start.lerp(end, travel), hold)
        hand.matrix = matrix
        rig.pose.bones['fingers.' + suffix].rotation_euler.x += 0.33 * hold
        rig.pose.bones['thumb.' + suffix].rotation_euler.x += 0.14 * hold


def knee_surface(points, faces):
    return BVHTree.FromPolygons(points.tolist(), faces, all_triangles=True)


def gather_at_knees(progress, rig, resting, posed, normals, faces, surface=None, inner=False):
    """Keep the original topology while holding both hems around the knees."""
    gather = ease(0.29 if inner else 0.18, 1.0, progress)
    if gather == 0:
        return posed, normals
    knees = [rig.matrix_world @ rig.pose.bones['shin.' + side].matrix.translation
             for side in ('R', 'L')]
    right, left = (np.asarray(point, dtype=np.float32) for point in knees)
    minimum, maximum = resting.min(axis=0), resting.max(axis=0)
    center = (minimum + maximum) * 0.5
    half = np.maximum((maximum - minimum) * 0.5, 0.025)
    u = np.clip((resting - center) / half, -1.0, 1.0)
    t = np.clip(0.5 * u[:, 0] + 0.5, 0.0, 1.0)
    band = np.zeros_like(posed)
    edge = 0.082 if inner else 0.107
    band[:, 0] = right[0] - edge + (left[0] - right[0] + 2 * edge) * t
    band[:, 1] = right[1] + (left[1] - right[1]) * t + u[:, 1] * edge
    fold = 0.007 * np.sin(15.0 * u[:, 0] + 6.0 * u[:, 2])
    band[:, 2] = right[2] + (left[2] - right[2]) * t - 0.022 + 0.056 * u[:, 2] + fold
    vertices = posed + (band - posed) * gather
    if surface is not None:
        contact = ease(0.58, 0.95, progress)
        clearance = 0.004 if inner else 0.013
        for index, vertex in enumerate(vertices):
            nearest, direction, _, distance = surface.find_nearest(Vector(vertex), 0.085)
            if nearest is None:
                continue
            penetration = clearance - (Vector(vertex) - nearest).dot(direction)
            if penetration > 0:
                vertices[index] += np.asarray(direction, dtype=np.float32) * min(0.07, penetration) * contact
    a, b, c = vertices[faces[:, 0]], vertices[faces[:, 1]], vertices[faces[:, 2]]
    face_normals = np.cross(b - a, c - a)
    reshaped = np.zeros_like(vertices)
    for corner in range(3):
        np.add.at(reshaped, faces[:, corner], face_normals)
    lengths = np.linalg.norm(reshaped, axis=1, keepdims=True)
    reshaped = np.where(lengths > 1e-9, reshaped / np.maximum(lengths, 1e-9), normals)
    blend = normals + (reshaped - normals) * gather
    return vertices, blend / np.maximum(np.linalg.norm(blend, axis=1, keepdims=True), 1e-9)
