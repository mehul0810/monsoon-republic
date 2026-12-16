"""Bake two dressed motion loops from the local cast scene. No source art is redistributed."""
import hashlib
from pathlib import Path
import struct
import sys

import bpy
import numpy as np

out = Path(sys.argv[sys.argv.index("--") + 1])
scene = bpy.context.scene
prefix = sys.argv[sys.argv.index("--") + 2]

def actor(name):
    return bpy.data.objects[prefix + " | " + name]

rig = actor("Rig")
body = actor("Body")
# Keep the game silhouette and simulation independent of render subdivisions.
pieces = ["Body", "Hair foundation", "Chignon", "Eye.L", "Eye.R", "Iris.L",
          "Iris.R", "Pupil.L", "Pupil.R", "Earring.L", "Earring.R"]
for name in pieces:
    for modifier in actor(name).modifiers:
        if modifier.type in {"SUBSURF", "MULTIRES"}:
            modifier.show_viewport = False

def vectors(mesh, attr):
    array = np.empty((len(mesh.vertices), 3), np.float32)
    mesh.vertices.foreach_get(attr, array.ravel())
    return array

def sample(name, mesh, channel, size):
    image = bpy.data.images[prefix + " • " + name]
    w, h = image.size
    assert image.packed_file and w == h == size
    uv = np.empty((len(mesh.loops), 2), np.float32)
    mesh.uv_layers[channel].data.foreach_get("uv", uv.ravel())
    indices = np.empty(len(uv), np.int32)
    mesh.loops.foreach_get("vertex_index", indices)
    pixels = np.empty((h, w, 4), np.float32)
    image.pixels.foreach_get(pixels.ravel())
    xy = np.floor(uv * [w, h]).astype(int) % [w, h]
    values = np.zeros((len(mesh.vertices), 4), np.float32)
    if name == "Iris":
        # Radial maps are clamped. Average shared corners before quantizing.
        xy = np.floor(uv * [w, h]).astype(int).clip(0, size-1)
        np.add.at(values, indices, pixels[xy[:, 1], xy[:, 0]])
        values /= np.maximum(1, np.bincount(indices, minlength=len(values)))[:,None]
    else:
        values[indices] = pixels[xy[:, 1], xy[:, 0]]
    return values

def facial_coverage(graph, mesh, colors):
    # Bake sub-millimetre hairs at the first idle sample. Keep coverage
    # attached to the same vertices through both clips, including turns.
    from mathutils.kdtree import KDTree
    inverse = body.evaluated_get(graph).matrix_world.inverted()
    points = []
    for name in ("Brow hairs", "Lashes", "Lower lashes"):
        obj = actor(name).evaluated_get(graph)
        local = inverse @ obj.matrix_world
        if not obj.data.splines:
            raise ValueError("Missing facial strands")
        for strand in obj.data.splines:
            if strand.type != "POLY":
                raise ValueError("Expected polyline facial strands")
            for point in strand.points:
                if len(points) >= 16384:
                    raise ValueError("Facial curve budget exceeded")
                points.append(local @ point.co.xyz)
    if not points:
        raise ValueError("Missing facial curves")
    tree = KDTree(len(points))
    for i, point in enumerate(points):
        tree.insert(point, i)
    tree.balance()
    distance = np.array([tree.find(v.co)[2] for v in mesh.vertices])
    coverage = np.exp(-.5*(distance/.00125)**2) * .69
    if not np.any(coverage > .4):
        raise ValueError("Facial curves do not match the pose")
    colors[:,:3] += coverage[:,None] * (np.array([.014,.008,.006]) - colors[:,:3])
    print("Facial coverage", int((coverage > .4).sum()), "vertices")

def wardrobe():
    # Opaque fitted indigo trousers, teal woven long-sleeve top and brass trim.
    # Classify on bind coordinates so the bands stay attached throughout motion.
    x, y, z = vectors(body.data, "co").T
    colors = sample("Pigment", body.data, "Body UV", 4096)
    colors[:, 3] = sample("Roughness", body.data, "Body UV", 4096)[:, 0].clip(.35, .78)
    hand = np.zeros(len(x), bool)
    for v in body.data.vertices:
        hand[v.index] = any(g.weight > .25 and body.vertex_groups[g.group].name.startswith(
            ("hand", "thumb", "index", "middle", "ring", "pinky")) for g in v.groups)
    top = (z >= .79) & (z < 1.355) & ~hand
    pants = (z < .79) & ~hand
    colors[pants] = [.048, .084, .15, .80]
    colors[top] = [.027, .32, .285, .71]
    fold = np.sin(94*z + 8*x + 5*np.sin(12*y)) * np.exp(-((z-.91)/.15)**2)
    pleat = np.cos(142*z + 22*x) * np.exp(-((z-.43)/.095)**2)
    colors[top | pants,:3] *= (1 + .16*fold + .11*pleat)[top | pants,None]
    # Antialias the curved yoke in bind space across the coarse shoulder rings.
    collar = np.clip((z - 1.31 - .019*np.minimum(1, (x/.15)**2))/.025, 0, 1)
    trim = top * np.maximum(collar*collar*(3-2*collar), abs(z-.817)<.011)
    colors += trim[:,None] * (np.array([.75,.45,.12,.42]) - colors)
    colors[z < .12] = [.08, .041, .022, .5]
    # Bind-space ease and crease variation follow the same skin as the clothing.
    ease = np.where(top, .014+.004*fold, np.where(pants, .008+.003*pleat, 0))
    ease *= np.clip((z-.07)/.09,0,1)
    exposed = ~(top | pants) & (z >= .12)
    fabric = ((top | pants) & (z >= .12)) * (1-trim)
    weights = np.rint(np.column_stack((exposed, fabric))*255).astype("u1")
    if not exposed.any() or not fabric.any():
        raise ValueError("Missing body or garment layer")
    return colors, ease[:,None], weights

def shoe(side):
    # Swept leather upper, rubber welt and outsole, following the ankle to ball axis.
    ankle = np.array(rig.pose.bones["foot_" + side].head)
    toe = np.array(rig.pose.bones["ball_" + side].head)
    forward = toe - ankle
    forward[2] += .037
    forward /= np.linalg.norm(forward)
    across = np.cross(forward,[0.,0.,1.])
    across /= np.linalg.norm(across)
    up = np.cross(across,forward)
    angles = np.arange(24)*np.pi/12
    vertices, colors, triangles = [], [], []
    for row,(center, length, width, height, tint) in enumerate([
        (.063,.128,.051,-.055,[.08,.058,.042,.74]),
        (.063,.133,.054,-.044,[.45,.28,.13,.62]),
        (.063,.131,.053,-.035,[.12,.052,.022,.45]),
        (.060,.124,.051,-.004,[.18,.071,.025,.40]),
        (.023,.082,.045,.019,[.12,.041,.015,.46]),
        (.003,.048,.042,.044,[.21,.093,.044,.38]),
        (.003,.038,.033,.046,[.06,.031,.013,.76])]):
        for k, theta in enumerate(angles):
            pos = ankle + forward*(center+length*np.sin(theta)) + across*(width*np.cos(theta)) + up*height
            pos[2] = max(pos[2],0)
            vertices.append(pos)
            colors.append(tint)
            if row:
                a, b = (row-1)*24+k, (row-1)*24+(k+1)%24
                triangles.extend([(a,b,b+24),(a,b+24,a+24)])
    triangles.extend((0,k+1,k) for k in range(1,23))
    xyz, tri = np.array(vertices), np.array(triangles)
    normals = np.zeros_like(xyz)
    face = np.cross(xyz[tri[:,1]]-xyz[tri[:,0]],xyz[tri[:,2]]-xyz[tri[:,0]])
    for column in tri.T:
        np.add.at(normals,column,face)
    normals /= np.linalg.norm(normals,axis=1)[:,None]
    return tri, np.array(colors), xyz, normals

def encode(p, n):
    packed = np.column_stack((p[:,0],p[:,2],-p[:,1],n[:,0],n[:,2],-n[:,1]))
    if not np.isfinite(packed).all() or np.max(abs(p)) >= 3:
        raise ValueError("Invalid local coordinates")
    return np.rint(packed * [1000,1000,1000,32767,32767,32767]).astype("<i2").tobytes()

costume, lift, layers = wardrobe()
def material(name, n):
    if name == "Body":
        return costume
    if name.startswith("Iris."):
        iris = sample("Iris", actor(name).data, "Radial", 1024)
        iris[:,3] = .21
        return iris
    rgba = {"Hair": [.026,.014,.01,.49], "Chignon": [.022,.012,.009,.43],
            "Eye": [.64,.59,.53,.29], "Pupil": [.004,.004,.004,.16],
            "Earring": [.79,.47,.11,.23]}
    return np.tile(rgba[name.split(".")[0].split(" ")[0]], (n,1))

parts = {}
for action in ("Standing idle", "Walk • AEGIS"):
    take = bpy.data.actions[prefix + " • " + action]
    rig.animation_data.action = take
    assert rig.animation_data.action_slot
    start, end = take.frame_range
    for i in range(12):
        cursor = start + (end-start)*i/12
        scene.frame_set(int(cursor), subframe=cursor-int(cursor))
        graph = bpy.context.evaluated_depsgraph_get()
        for name in pieces:
            obj = actor(name).evaluated_get(graph)
            mesh = obj.data
            xyz = vectors(mesh, "co")
            mesh.calc_loop_triangles()
            tri = np.empty((len(mesh.loop_triangles), 3), np.int32)
            mesh.loop_triangles.foreach_get("vertices", tri.ravel())
            if name not in parts:
                assert 3 <= len(xyz) <= 65535
                if name == "Body":
                    facial_coverage(graph, mesh, costume)
                parts[name] = (tri, material(name, len(xyz)), [])
            indices, colors, poses = parts[name]
            # Deformed quads may change diagonal. Keep frame one's triangulation.
            assert len(colors) == len(xyz) and tri.shape == indices.shape
            matrix = np.array(rig.matrix_world.inverted() @ obj.matrix_world)
            p = xyz @ matrix[:3,:3].T + matrix[:3,3]
            n = vectors(mesh, "normal") @ np.linalg.inv(matrix[:3,:3])
            n /= np.maximum(1e-8, np.linalg.norm(n, axis=1)[:,None])
            if name == "Body":
                p += lift*n
            if name == "Hair foundation":
                p += .002*n
            poses.append(encode(p,n))
        for side in ("l","r"):
            tri, rgba, p, n = shoe(side)
            parts.setdefault("shoe_"+side,(tri,rgba,[]))[2].append(encode(p,n))

data = bytearray(struct.pack("<4sIII", b"AVP2", len(parts), 2, 12))
for name, (indices, colors, poses) in parts.items():
    data.extend(struct.pack("<II", len(colors), indices.size))
    data.extend(indices.astype("<u2").tobytes())
    data.extend(np.rint(colors.clip(0,1)*255).astype("u1").tobytes())
    data.extend(layers.tobytes() if name == "Body" else bytes(2 * len(colors)))
    data.extend(b"".join(poses))
data.extend(hashlib.sha256(data).digest())
with out.open("xb") as stream:
    stream.write(data)
print("Cooked", len(data), hashlib.sha256(data).hexdigest())
