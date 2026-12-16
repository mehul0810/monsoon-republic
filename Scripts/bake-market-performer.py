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

def sample(name):
    image = bpy.data.images[prefix + " • " + name]
    w, h = image.size
    assert image.packed_file and w == h == 4096
    uv = np.empty((len(body.data.loops), 2), np.float32)
    body.data.uv_layers["Body UV"].data.foreach_get("uv", uv.ravel())
    indices = np.empty(len(uv), np.int32)
    body.data.loops.foreach_get("vertex_index", indices)
    pixels = np.empty((h, w, 4), np.float32)
    image.pixels.foreach_get(pixels.ravel())
    xy = np.floor(uv * [w, h]).astype(int) % [w, h]
    values = np.zeros((len(body.data.vertices), 4), np.float32)
    values[indices] = pixels[xy[:, 1], xy[:, 0]]
    return values

def wardrobe():
    # Opaque fitted indigo trousers, teal woven long-sleeve top and brass trim.
    # Classify on bind coordinates so the bands stay attached throughout motion.
    x, y, z = vectors(body.data, "co").T
    colors = sample("Pigment")
    colors[:, 3] = sample("Roughness")[:, 0].clip(.35, .78)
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
    colors[top & ((abs(z-.817)<.011) | (z>1.33))] = [.75, .45, .12, .42]
    colors[z < .12] = [.08, .041, .022, .5]
    # Bind-space ease and crease variation follow the same skin as the clothing.
    ease = np.where(top, .014+.004*fold, np.where(pants, .008+.003*pleat, 0))
    ease *= np.clip((z-.07)/.09,0,1)
    return colors, ease[:,None]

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

costume, lift = wardrobe()
def material(name, n):
    if name == "Body":
        return costume
    rgba = {"Hair": [.026,.014,.01,.49], "Chignon": [.022,.012,.009,.43],
            "Eye": [.64,.59,.53,.29], "Pupil": [.004,.004,.004,.16],
            "Earring": [.79,.47,.11,.23], "Iris": [.088,.039,.012,.21]}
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

data = bytearray(struct.pack("<4sIII", b"AVP1", len(parts), 2, 12))
for indices, colors, poses in parts.values():
    data.extend(struct.pack("<II", len(colors), indices.size))
    data.extend(indices.astype("<u2").tobytes())
    data.extend(np.rint(colors.clip(0,1)*255).astype("u1").tobytes())
    data.extend(b"".join(poses))
data.extend(hashlib.sha256(data).digest())
with out.open("xb") as stream:
    stream.write(data)
print("Cooked", len(data), hashlib.sha256(data).hexdigest())
