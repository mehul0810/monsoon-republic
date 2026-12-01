"""Offline local/global shape fitting for one seated upper limb, in metres."""
import numpy as np


def tube_distance(people):
    # Return distance and gradient for the rounded steering rim in avatar space.
    car = people * [-1, 1, -1] + [.365, .56, .20]
    rel = car - [.365, .87, -.165]
    radius, tilt = .1735, .055
    height = np.hypot(radius, tilt)
    up = np.array([0, radius, -tilt]) / height
    axis = np.array([0, tilt, radius]) / height
    angle = np.arctan2(rel @ up / height, rel[:, 0] / radius)
    c, s = np.cos(angle), np.sin(angle)
    center = np.outer(radius * c, [1, 0, 0]) + np.outer(height * s, up)
    radial = np.outer(height * c, [1, 0, 0]) + np.outer(radius * s, up)
    radial /= np.linalg.norm(radial, axis=1)[:, None]
    dy = (rel-center) @ axis
    dx = np.sum((rel-center)*radial, axis=1)
    rr = np.hypot(dx, dy)
    normal = (radial*dx[:, None] + np.outer(dy, axis)) / np.maximum(rr[:, None], 1.e-9)
    # Circumscribed circular approximation includes the 0.5 mm axial flattening.
    return rr - .0145, normal * [-1, 1, -1]


def relax_limb(rest, target, triangles, arm_weight, hand_weight, strength=.45, iterations=38,
               pads=None, pad_weight=10., clearance=.002, fixed=None, avoid_wheel=True):
    all_edges = np.unique(np.sort(triangles[:, [0,1,1,2,2,0]].reshape(-1,2), axis=1), axis=0)
    touched = arm_weight > .001
    edges = all_edges[np.any(touched[all_edges], axis=1)]
    members, local = np.unique(edges, return_inverse=True)
    i, j = local.reshape(-1,2).T
    p, goals = rest[members], target[members]
    length = np.linalg.norm(p[i] - p[j], axis=1)
    edge_weight = .022 / np.maximum(length, .006)
    count = len(members)
    # A small fitting weight leaves room for each triangle fan to rotate
    # without forcing every surface sample to a different prescribed point.
    fit = np.where(hand_weight[members] > .45, strength, .28)
    goals = goals.copy()
    if pads:
        for index, point in pads.items():
            local_index = np.searchsorted(members, index)
            goals[local_index] = point
            fit[local_index] = pad_weight
    pinned = np.zeros(count, dtype=bool) if fixed is None else fixed[members]
    fit[pinned] = 1.e8
    boundary = ~touched[members]
    fit[boundary] = 5000
    regularize = .75
    system = np.diag(fit + regularize)
    np.add.at(system, (i, i), edge_weight)
    np.add.at(system, (j, j), edge_weight)
    np.add.at(system, (i, j), -edge_weight)
    np.add.at(system, (j, i), -edge_weight)
    inverse = np.linalg.inv(system)
    delta = p[i] - p[j]
    weighted_rest = delta * edge_weight[:, None]
    positions = goals.copy()
    hand = hand_weight[members] > .35
    hand_edges = hand[i] & hand[j]
    contact_i, contact_j = i[hand_edges], j[hand_edges]
    for iteration in range(iterations):
        posed_edge = positions[i] - positions[j]
        covariance = np.zeros((count,3,3))
        outer = posed_edge[:,:,None] * weighted_rest[:,None,:]
        np.add.at(covariance, i, outer)
        np.add.at(covariance, j, outer)
        u, _, vh = np.linalg.svd(covariance)
        u[:, :, -1] *= np.sign(np.linalg.det(u @ vh))[:, None]
        rotation = u @ vh
        contribution = np.einsum('nij,nj->ni', .5*(rotation[i]+rotation[j]), weighted_rest)
        rhs = fit[:, None] * goals + regularize * positions
        np.add.at(rhs, i, contribution)
        np.add.at(rhs, j, -contribution)
        if avoid_wheel and iteration >= 3:
            dist, normal = tube_distance(positions[hand])
            rhs[hand] += 2.8 * np.maximum(clearance-dist[:,None], 0)*normal
            for fraction in (.25, .50, .75):
                points = (1-fraction)*positions[contact_i] + fraction*positions[contact_j]
                dist, normal = tube_distance(points)
                push = .9 * np.maximum(clearance-.0005-dist[:,None], 0)*normal
                np.add.at(rhs, contact_i, (1-fraction)*push)
                np.add.at(rhs, contact_j, fraction*push)
        positions = inverse @ rhs
    positions[pinned] = goals[pinned]
    output = target.copy()
    output[members[~boundary]] = positions[~boundary]
    return output
