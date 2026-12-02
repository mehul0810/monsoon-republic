"""Bake a local, bounded vertex-animation pack from the owner's Kavya blend.

Example:
  Blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    /path/to/Kavya.blend --python Scripts/export-bungalow-kavya.py \
    -- /private/tmp/monsoon-kavya-authored-pack

The loaded blend is read only. The resulting pack contains owner-provided
artwork and stays outside git.
"""
from contextlib import contextmanager
import math
import os
import struct
import sys
import tempfile

import bpy
import bmesh
import numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector

MAX_VERTICES = 12_000
MAX_INDICES = 150_000
FPS = 10
OBJECTS = (
    (' Mesh', 4_500), (' Hair Mesh', 2_200), (' Eyelashes', 180),
    ('Kavya Outfit - Top', 900), ('Kavya Outfit - Shorts', 1_500),
    ('Kavya Outfit - Shoes', 1_000), ('Kavya Outfit - Top hem', 180),
    (' Earrings', 120),
)
# ID, source action, last source frame (None = action end), playback seconds.
CLIPS = (
    ('idle', 'Idle | Relaxed breathing', None, None),
    ('walk', 'Locomotion | Walk', None, None),
    ('jog', 'Locomotion | Jog', None, None),
    ('run', 'Locomotion | Run', None, None),
    ('sprint', 'Locomotion | Sprint', None, None),
    ('back', 'Locomotion | Walk Backward', None, None),
    ('left', 'Locomotion | Strafe Left', None, None),
    ('right', 'Locomotion | Strafe Right', None, None),
    ('crouch', 'Physical | Crouch down and rise', 48, 1.0),
    ('squat', 'Physical | Squat', 40, 1.0),
    ('jump', 'Physical | Jump in place', None, None),
    ('pushDoor', 'Interactions | Push Heavy Door', None, 1.2),
    ('pullDoor', 'Interactions | Pull Door', None, 1.2),
    ('reach', 'Gestures | Reach Forward', None, 1.2),
    ('washHands', 'Hygiene | Indian squat toilet and wash hands', 413, 2.8),
)


@contextmanager
def atomic_pack(output):
    descriptor, temporary = tempfile.mkstemp(prefix='.kavya-home-', suffix='.tmp',
                                             dir=os.path.dirname(output))
    try:
        with os.fdopen(descriptor, 'wb') as file:
            yield file
            file.flush()
            os.fsync(file.fileno())
        size = os.path.getsize(temporary)
        with open(temporary, 'rb') as file:
            header = file.read(20)
            if len(header) != 20:
                raise ValueError('Incomplete pack header')
            magic, vertices, index_count, clip_count = struct.unpack('<8sIII',header)
            if magic != b'KAVYAH01' or not 0 < vertices <= MAX_VERTICES or not 0 < index_count <= MAX_INDICES or clip_count != len(CLIPS):
                raise ValueError('Invalid pack header')
            file.seek(vertices*12 + index_count*2, os.SEEK_CUR)
            for expected, _, _, _ in CLIPS:
                header = file.read(24)
                if len(header) != 24:
                    raise ValueError('Incomplete clip header')
                name, frames, duration = struct.unpack('<16sIf',header)
                if name.rstrip(b'\0').decode('ascii') != expected or not 2 <= frames <= 200 or not math.isfinite(duration) or duration <= 0:
                    raise ValueError('Invalid clip metadata')
                file.seek(frames*vertices*12, os.SEEK_CUR)
            if file.tell() != size:
                raise ValueError('Incomplete or trailing pack data')
        os.replace(temporary,output)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def source_base_mesh(obj, graph):
    # Bake shape keys into a rest mesh while preserving deform groups and UVs.
    switches = [modifier.show_viewport for modifier in obj.modifiers]
    for modifier in obj.modifiers:
        modifier.show_viewport = False
    graph.update()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph),
                                           preserve_all_data_layers=True, depsgraph=graph)
    for modifier, state in zip(obj.modifiers, switches):
        modifier.show_viewport = state
    graph.update()
    return mesh


def build_lod(source, budget, graph, scene):
    obj = source.copy()
    obj.data = source_base_mesh(source, graph)
    obj.name = 'Export LOD · ' + source.name
    scene.collection.objects.link(obj)
    for modifier in list(obj.modifiers):
        obj.modifiers.remove(modifier)
    if source.name == ' Mesh':
        # Transparent eye shells become opaque in the simple vertex-color pass.
        # Non-visible anatomical materials are excluded from the clothed model.
        omitted = {'EyeMoisture-4', 'Cornea-3', 'Genitalia-1', 'Anus-2'}
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        faces = [face for face in bm.faces
                 if face.material_index < len(obj.data.materials)
                 and obj.data.materials[face.material_index]
                 and obj.data.materials[face.material_index].name in omitted]
        bmesh.ops.delete(bm, geom=faces, context='FACES')
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
        bm.to_mesh(obj.data)
        bm.free()
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if len(obj.data.vertices) > budget:
        decimate = obj.modifiers.new('Bounded topology', 'DECIMATE')
        decimate.ratio = max(0.01, min(1.0, budget / len(obj.data.vertices) * 0.94))
        bpy.ops.object.modifier_apply(modifier=decimate.name)
    armature = next((m.object for m in source.modifiers if m.type == 'ARMATURE' and m.object), None)
    if not armature:
        raise ValueError('Missing armature on ' + source.name)
    modifier = obj.modifiers.new('Authored deformation', 'ARMATURE')
    modifier.object = armature
    graph.update()
    return obj


def material_color(material):
    if not material:
        return (0.5, 0.5, 0.5), None
    if not material.use_nodes:
        return tuple(material.diffuse_color[:3]), None
    shader = next((n for n in material.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not shader:
        return tuple(material.diffuse_color[:3]), None
    socket = shader.inputs['Base Color']
    image = next((link.from_node.image for link in socket.links
                  if link.from_node.type == 'TEX_IMAGE' and link.from_node.image), None)
    return tuple(socket.default_value[:3]), image


def mesh_colors(mesh):
    colors = np.full((len(mesh.vertices), 3), 0.5, dtype=np.float32)
    if not mesh.uv_layers.active:
        if mesh.materials:
            colors[:] = material_color(mesh.materials[0])[0]
        return colors
    uv = np.empty(len(mesh.loops) * 2, dtype=np.float32)
    mesh.uv_layers.active.data.foreach_get('uv', uv)
    uv = uv.reshape((-1, 2))
    loop_vertices = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get('vertex_index', loop_vertices)
    selected = np.full(len(mesh.vertices), -1, dtype=np.int32)
    material_for_vertex = np.zeros(len(mesh.vertices), dtype=np.int32)
    for poly in mesh.polygons:
        for li in range(poly.loop_start, poly.loop_start + poly.loop_total):
            vi = loop_vertices[li]
            if selected[vi] < 0:
                selected[vi] = li
                material_for_vertex[vi] = poly.material_index
    for index, material in enumerate(mesh.materials):
        indices = np.flatnonzero((material_for_vertex == index) & (selected >= 0))
        if not len(indices):
            continue
        fallback, image = material_color(material)
        colors[indices] = fallback
        if image is None or image.size[0] == 0 or image.size[1] == 0:
            continue
        width, height = image.size
        if width * height > 16_777_216:
            raise ValueError('Texture exceeds the 4096² sample budget: ' + image.name)
        pixels = np.empty(width * height * 4, dtype=np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape((height, width, 4))
        coords = np.mod(uv[selected[indices]], 1.0)
        xs = np.minimum((coords[:, 0] * width).astype(np.int32), width - 1)
        ys = np.minimum((coords[:, 1] * height).astype(np.int32), height - 1)
        colors[indices] = pixels[ys, xs, :3]
        del pixels
    return np.clip(colors, 0, 1)


def vertex_arrays(obj, graph):
    evaluated = obj.evaluated_get(graph)
    mesh = evaluated.to_mesh(preserve_all_data_layers=False, depsgraph=graph)
    try:
        count = len(mesh.vertices)
        coordinates = np.empty(count * 3, dtype=np.float32)
        normals = np.empty(count * 3, dtype=np.float32)
        mesh.vertices.foreach_get('co', coordinates)
        mesh.vertices.foreach_get('normal', normals)
        transform = np.asarray(evaluated.matrix_world, dtype=np.float32)
        p = coordinates.reshape((-1, 3)) @ transform[:3, :3].T + transform[:3, 3]
        normal_transform = np.linalg.inv(transform[:3, :3]).T
        n = normals.reshape((-1, 3)) @ normal_transform.T
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        return p, n
    finally:
        evaluated.to_mesh_clear()


def fitted_top_binding(body, rest_body, rest_top):
    """Bind the top's vertices to nearby triangles of the complete body LOD."""
    body.data.calc_loop_triangles()
    triangles = np.asarray([tuple(t.vertices) for t in body.data.loop_triangles],dtype=np.int32)
    surface = BVHTree.FromPolygons([Vector(row) for row in rest_body],triangles.tolist(),all_triangles=True)
    bindings = np.empty((len(rest_top),3),dtype=np.int32)
    weights = np.empty((len(rest_top),3),dtype=np.float32)
    distances = np.empty(len(rest_top),dtype=np.float32)
    farthest = 0.0
    for index, point in enumerate(rest_top):
        nearest, _, triangle_index, distance = surface.find_nearest(Vector(point))
        if nearest is None or distance > 0.15:
            raise ValueError('Top vertex is too far from the body: ' + str(index))
        farthest = max(farthest, distance)
        tri = triangles[triangle_index]
        a,b,c = rest_body[tri]
        v0,v1,v2 = b-a,c-a,np.asarray(nearest,dtype=np.float32)-a
        d00,d01,d11 = np.dot(v0,v0),np.dot(v0,v1),np.dot(v1,v1)
        d20,d21 = np.dot(v2,v0),np.dot(v2,v1)
        denom = d00*d11-d01*d01
        if abs(denom) < 1e-12:
            raise ValueError('Degenerate body triangle in top binding')
        v = (d11*d20-d01*d21)/denom
        w = (d00*d21-d01*d20)/denom
        bindings[index] = tri
        weights[index] = (1-v-w,v,w)
        distances[index] = min(0.022,max(0.012,distance))
    print('TOP BINDING',len(bindings),'max original distance',farthest,flush=True)
    return bindings,weights,distances


def fit_top(body_positions, body_normals, binding):
    triangles,weights,distances = binding
    positions = np.einsum('ij,ijk->ik',weights,body_positions[triangles])
    normals = np.einsum('ij,ijk->ik',weights,body_normals[triangles])
    normals /= np.maximum(np.linalg.norm(normals,axis=1,keepdims=True),1e-8)
    return positions + normals*distances[:,None],normals


def main():
    if '--' not in sys.argv or len(sys.argv) - sys.argv.index('--') != 2:
        raise ValueError('Pass exactly one output directory after --')
    destination = os.path.abspath(sys.argv[-1])
    os.makedirs(destination, exist_ok=True)
    scene = bpy.data.scenes['Scene']
    bpy.context.window.scene = scene
    retained = {name for name, _ in OBJECTS}
    for obj in scene.objects:
        if obj.type == 'MESH' and obj.name not in retained and obj.name in bpy.context.view_layer.objects:
            obj.hide_set(True)
    rig = bpy.data.objects['Lucia']
    if not rig.animation_data:
        raise ValueError('Lucia rig has no authored actions')
    for track in rig.animation_data.nla_tracks:
        track.mute = True
    rig.animation_data.action = bpy.data.actions['Idle | Relaxed breathing']
    scene.frame_set(1)
    graph = bpy.context.evaluated_depsgraph_get()
    objects = [build_lod(bpy.data.objects[name], budget, graph, scene) for name,budget in OBJECTS]
    print('LOD', [(o.name, len(o.data.vertices), len(o.data.polygons)) for o in objects], flush=True)
    count = sum(len(o.data.vertices) for o in objects)
    if not 0 < count <= MAX_VERTICES:
        raise ValueError('vertex budget exceeded: ' + str(count))
    colors, indices = [], []
    offset = 0
    for obj in objects:
        mesh = obj.data
        mesh.calc_loop_triangles()
        colors.append(mesh_colors(mesh))
        for triangle in mesh.loop_triangles:
            indices.extend(offset + vi for vi in triangle.vertices)
        offset += len(mesh.vertices)
    if not 0 < len(indices) <= MAX_INDICES or max(indices) >= count:
        raise ValueError('index budget exceeded or invalid')
    graph.update()
    initial = [vertex_arrays(o, graph)[0] for o in objects]
    top_binding = fitted_top_binding(objects[0],initial[0],initial[3])
    points = np.concatenate(initial)
    floor = float(np.min(points[:,2]))
    center = np.array([(points[:,0].min()+points[:,0].max())/2,
                       (points[:,1].min()+points[:,1].max())/2, floor], dtype=np.float32)
    initial_hip = np.asarray(rig.pose.bones['hip'].matrix.translation, dtype=np.float32)
    hands = {}
    for name in ['hand0.L','hand0.R']:
        group = objects[0].vertex_groups[name].index
        weighted = [(v.index,next((g.weight for g in v.groups if g.group == group),0.0))
                    for v in objects[0].data.vertices]
        weighted = [(index,weight) for index,weight in weighted if weight > 0.2]
        if not weighted:
            raise ValueError('Missing hand vertex weights: ' + name)
        hands[name] = (np.asarray([item[0] for item in weighted],dtype=np.int32),
                       np.asarray([item[1] for item in weighted],dtype=np.float32))
    output = os.path.join(destination, 'kavya-home.bin')
    with atomic_pack(output) as file:
        file.write(struct.pack('<8sIII',b'KAVYAH01',count,len(indices),len(CLIPS)))
        file.write(np.concatenate(colors).astype('<f4').tobytes())
        file.write(np.asarray(indices,dtype='<u2').tobytes())
        for name, action_name, last_frame, duration in CLIPS:
            action = bpy.data.actions[action_name]
            first = 346.0 if name == 'washHands' else float(action.frame_range[0])
            last = float(last_frame or action.frame_range[1])
            seconds = float(duration if duration is not None else (last-first)/24.0)
            frames = max(2, int(round(seconds*FPS))+1)
            file.write(struct.pack('<16sIf',name.encode('ascii'),frames,seconds))
            for frame_index, frame in enumerate(np.linspace(first,last,frames)):
                whole = int(math.floor(frame))
                rig.animation_data.action = action
                if name == 'washHands' and action.slots:
                    rig.animation_data.action_slot = action.slots[0]
                scene.frame_set(whole,subframe=float(frame-whole))
                graph.update()
                data = [vertex_arrays(o, graph) for o in objects]
                data[3] = fit_top(data[0][0],data[0][1],top_binding)
                if any(len(p) != len(o.data.vertices) for o,(p,n) in zip(objects,data)):
                    raise ValueError('Topology changed during ' + name)
                p = np.concatenate([d[0] for d in data])
                n = np.concatenate([d[1] for d in data])
                if name == 'washHands':
                    # The authored sink sequence moves the actor through a
                    # private room. Keep only local motion at the game sink.
                    root = np.asarray(rig.evaluated_get(graph).matrix_world, dtype=np.float32)
                    inverse = np.linalg.inv(root[:3,:3])
                    p = (p-root[:3,3]) @ inverse.T
                    n = n @ root[:3,:3]
                    n /= np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-8)
                    hip = np.asarray(rig.pose.bones['hip'].matrix.translation,dtype=np.float32)
                    p[:,:2] -= hip[:2]-initial_hip[:2]
                p -= center
                if name == 'jump':
                    hip = np.asarray(rig.pose.bones['hip'].matrix.translation,dtype=np.float32)
                    p[:,2] -= max(0.0, float(hip[2]-initial_hip[2]))
                p = p[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
                n = n[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
                if name in {'reach','washHands','pushDoor','pullDoor'} and (
                    frame_index == frames//2 or name == 'washHands' and frame_index in {0,frames//4,3*frames//4,frames-1}
                ):
                    positions = {}
                    for hand, (vertices,weights) in hands.items():
                        positions[hand] = np.average(p[vertices],axis=0,weights=weights).round(4).tolist()
                    print('HAND',name,round(frame_index*seconds/(frames-1),3),positions,flush=True)
                packed = np.empty((count,6),dtype='<i2')
                mm = np.rint(p*1000)
                if not np.all(np.isfinite(mm)) or np.max(np.abs(mm)) > 32767:
                    raise ValueError('Invalid positions during ' + name)
                packed[:,:3] = mm.astype(np.int16)
                packed[:,3:] = np.rint(np.clip(n,-1,1)*32767).astype(np.int16)
                file.write(packed.tobytes())
            print('CLIP',name,frames,round(seconds,3),flush=True)
    print('PACK', output, os.path.getsize(output), 'vertices',count,'indices',len(indices),
          'origin',center.tolist(),flush=True)


if __name__ == '__main__':
    main()
