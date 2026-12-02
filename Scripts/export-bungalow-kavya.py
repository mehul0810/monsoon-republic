"""Bake a local, bounded vertex-animation pack from the owner's Kavya blend.

Example:
  Blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    /path/to/Kavya.blend --python Scripts/export-bungalow-kavya.py \
    -- /private/tmp/monsoon-kavya-authored-pack

The loaded blend is read only. The resulting pack contains owner-provided
artwork and stays outside git.
"""
from contextlib import contextmanager
import hashlib
import json
import math
import os
import runpy
import struct
import sys
import tempfile

import bpy
import bmesh
import numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector

RELIEF = runpy.run_path(os.path.join(os.path.dirname(__file__), 'bake-kavya-relief.py'))

MAX_VERTICES = 16_000
MAX_INDICES = 150_000
FPS = 10
OBJECTS = (
    (' Mesh', 3_500, 'body'), (' Mesh', 700, 'eyes'),
    (' Hair Mesh', 1_650, 'base'), (' Eyelashes', 160, 'base'),
    ('Kavya Outfit - Shoes', 800, 'footwear'), (' Earrings', 100, 'base'),
    ('Bra', 700, 'innerTop'), ('Panties', 650, 'innerBottom'),
    ('Kavya Outfit - Top', 800, 'outerTop'), ('Kavya Outfit - Top hem', 150, 'outerTop'),
    ('Kavya Outfit - Shorts', 1_150, 'outerBottom'),
    ('Tailored • ivory waistcoat', 1_000, 'variantWaistcoat'),
    ('Denim shorts · rigged authoring source', 1_100, 'variantDenim'),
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
    ('jumpHigh', 'Physical | Jump in place', None, None),
    ('stretch', 'Idle | Relaxed breathing', 49, 2.0),
    ('pushDoor', 'Interactions | Push Heavy Door', None, 1.2),
    ('pullDoor', 'Interactions | Pull Door', None, 1.2),
    ('reach', 'Gestures | Reach Forward', None, 1.2),
    ('washHands', 'Hygiene | Indian squat toilet and wash hands', 413, 2.8),
    ('faceBlink', 'Face | Blink', None, 0.5),
    ('faceSmile', 'Face | Small Smile', None, 3.0),
    ('faceGlance', 'Face | Glance and Refocus', None, 3.0),
    ('sitSofa', 'Physical | Sit Down', None, 1.4),
    ('sitSofaRelaxed', 'Physical | Sit Down', None, 2.0),
    ('sitBed', 'Physical | Sit Down', None, 1.4),
    ('sleepBed', 'Everyday | Bedtime wind-down', 333, 2.0),
    ('washDishes', 'Hygiene | Indian squat toilet and wash hands', 413, 2.8),
    ('eatFood', 'Gestures | Reach Forward', None, 1.2),
    ('cookFood', 'Interactions | Place Object on Counter', None, 2.0),
    ('useToilet', 'Physical | Sit Down', None, 1.4),
    ('reliefSeat', 'Physical | Sit Down', 65, 2.4),
    ('reliefSquat', 'Physical | Squat', 40, 2.4),
    ('shower', 'Hygiene | Remove robe and bathe', 409, 2.0),
    ('swim', 'Locomotion | Walk', None, 1.25),
    ('dressLower', 'Hygiene | Indian squat toilet and wash hands', 60, 2.4),
    ('dressAll', 'Hygiene | Indian squat toilet and wash hands', 60, 3.6),
    # Independent owner-authored dressing actions for the normal wardrobe.
    ('putInnerTop', 'Dressing | Put On Inner Top', None, 4.5),
    ('takeInnerTop', 'Dressing | Remove Inner Top', None, 4.5),
    ('putOuterTop', 'Dressing | Put On Outer Top', None, 4.5),
    ('takeOuterTop', 'Dressing | Remove Outer Top', None, 4.5),
    ('putInnerBottom', 'Dressing | Put On Inner Bottom', None, 3.5),
    ('takeInnerBottom', 'Dressing | Remove Inner Bottom', None, 3.5),
    ('putOuterBottom', 'Dressing | Put On Outer Bottom', None, 3.5),
    ('takeOuterBottom', 'Dressing | Remove Outer Bottom', None, 3.5),
    ('giveCup', 'Gestures | Reach Forward', None, 1.6),
    ('gripCup', 'Idle | Relaxed breathing', 25, 1.0),
    ('bendForward', 'Idle | Relaxed breathing', 25, 1.5),
    ('bendBackward', 'Idle | Relaxed breathing', 25, 1.5),
    ('handsKnees', 'Physical | Squat', 40, 1.5),
    ('bookReach', 'Physical | Squat', 40, 1.8),
)

# Cycle travel and planted fraction must match BungalowCharacterPerformance.
GAITS = {
    'walk': (1.22,0.62,0.32,0.10), 'jog': (1.65,0.54,0.38,0.15),
    'run': (2.06,0.45,0.41,0.20),
    'back': (1.10,0.62,0.29,0.08), 'left': (1.00,0.62,0.26,0.07),
    'right': (1.00,0.62,0.26,0.07),
}


def gait_foot(phase, travel, support, strike, clearance):
    """A planted foot moves opposite body travel; the free foot recovers."""
    if phase < support:
        return strike-travel*phase, 0.0
    swing = (phase-support)/(1-support)
    ease = swing*swing*(3-2*swing)
    backward = strike-travel*support
    forward = strike+travel*(1-support)
    position = backward+(forward-backward)*ease-travel*(1-support)*swing
    return position, clearance*math.sin(math.pi*swing)**2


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
    original_hidden = obj.hide_viewport
    obj.hide_viewport = False
    if obj.name in bpy.context.view_layer.objects:
        obj.hide_set(False)
    switches = [modifier.show_viewport for modifier in obj.modifiers]
    for modifier in obj.modifiers:
        modifier.show_viewport = False
    graph.update()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph),
                                           preserve_all_data_layers=True, depsgraph=graph)
    for modifier, state in zip(obj.modifiers, switches):
        modifier.show_viewport = state
    obj.hide_viewport = original_hidden
    graph.update()
    return mesh


def build_lod(source, budget, role, graph, scene):
    obj = source.copy()
    obj.data = source_base_mesh(source, graph)
    obj.name = 'Export LOD · ' + source.name
    scene.collection.objects.link(obj)
    obj.hide_viewport = False
    obj.hide_render = False
    obj.hide_set(False)
    for modifier in list(obj.modifiers):
        obj.modifiers.remove(modifier)
    if source.name == ' Mesh':
        # Transparent eye shells become opaque in the simple vertex-color pass.
        # Non-visible anatomical materials are excluded from the clothed model.
        eyes = {'Sclera-3','Irises-3','Pupils-3'}
        omitted = {'EyeMoisture-4', 'Cornea-3'} | eyes
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        faces = [face for face in bm.faces
                 if face.material_index < len(obj.data.materials)
                 and obj.data.materials[face.material_index]
                 and ((obj.data.materials[face.material_index].name not in eyes) if role == 'eyes'
                      else (obj.data.materials[face.material_index].name in omitted))]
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
    if role == 'body' and obj.data.uv_layers.active:
        # A vertex on a UV or material seam needs a separate animated vertex
        # for each side. Preserve the deform weights when splitting edges.
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        uv_layer = bm.loops.layers.uv.active
        source_vertex = bm.verts.layers.int.new('skin_source_vertex')
        for index, vertex in enumerate(bm.verts):
            vertex[source_vertex] = index
        seams = []
        for edge in bm.edges:
            if len(edge.link_loops) != 2:
                continue
            a, b = edge.link_loops
            def at(loop, vertex):
                return (loop if loop.vert == vertex else loop.link_loop_next)[uv_layer].uv
            if a.face.material_index != b.face.material_index or any(
                    (at(a, vertex) - at(b, vertex)).length > 1e-5 for vertex in edge.verts):
                seams.append(edge)
        bmesh.ops.split_edges(bm, edges=seams)
        bm.to_mesh(obj.data)
        bm.free()
    armature = next((m.object for m in source.modifiers if m.type == 'ARMATURE' and m.object), None)
    if not armature:
        raise ValueError('Missing armature on ' + source.name)
    modifier = obj.modifiers.new('Authored deformation', 'ARMATURE')
    if role == 'variantDenim':
        # The owner's authoring duplicate uses an equivalent Lucia rig. Bake
        # its original shape with the active main-character animation rig.
        world = obj.matrix_world.copy()
        obj.parent = bpy.data.objects['Lucia']
        obj.matrix_world = world
        modifier.object = bpy.data.objects['Lucia']
    else:
        modifier.object = armature
    graph.update()
    return obj


def material_color(material):
    if not material:
        return (0.5, 0.5, 0.5), None
    # The source's eye shader uses a layered node graph. Preserve separate
    # opaque geometry and distinct eye-region colors in the compact format.
    eye_colors = {'Sclera-3': (0.76,0.75,0.71), 'Irises-3': (0.075,0.043,0.025),
                  'Pupils-3': (0.004,0.003,0.002)}
    if material.name in eye_colors:
        return eye_colors[material.name], None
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


def mesh_uvs(mesh):
    if not mesh.uv_layers.active:
        raise ValueError('The body has no texture coordinates')
    uv = np.empty(len(mesh.loops) * 2, dtype=np.float32)
    mesh.uv_layers.active.data.foreach_get('uv', uv)
    uv = uv.reshape((-1, 2))
    vertices = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get('vertex_index', vertices)
    result = np.zeros((len(mesh.vertices), 2), dtype=np.float32)
    selected = np.full(len(mesh.vertices), -1, dtype=np.int32)
    # The owner uses separate UDIM columns for each mapped body region.
    # Normalize by its known tile, preserving a coordinate exactly at 1.0.
    tiles = {'Face-3':0, 'Lips-3':0, 'Torso-3':1, 'Arms-3':3, 'Legs-3':2}
    for polygon in mesh.polygons:
        material = mesh.materials[polygon.material_index]
        if material is None or material.name not in tiles:
            continue
        tile = np.array([tiles[material.name],0],dtype=np.float32)
        for loop in range(polygon.loop_start,polygon.loop_start + polygon.loop_total):
            vertex = vertices[loop]
            local = uv[loop] - tile
            if selected[vertex] < 0:
                selected[vertex] = loop
                result[vertex] = local
            elif np.max(np.abs(result[vertex] - local)) > 1e-4:
                raise ValueError('Body UV seam did not split at vertex ' + str(vertex))
    if not np.all(np.isfinite(result)):
        raise ValueError('Non-finite body texture coordinates')
    if np.min(result) < -1e-4 or np.max(result) > 1.0001:
        raise ValueError('Mapped body texture coordinates exceed their UDIM tile')
    return np.clip(result, 0, 1)


def write_skin_pack(destination, body):
    """Bake source-owned linear color and bump maps into four bounded textures."""
    size = 1024
    maps = [('Face-C','Face-B'), ('Torso-C','G8FBaseTorsoMapB_1002'),
            ('Arms-C','G8FBaseArmsMapB_1004'), ('Legs-C','G8FBaseLegsMapB_1003')]
    path = os.path.join(destination, 'kavya-home-skin.bin')
    descriptor, temporary = tempfile.mkstemp(prefix='.kavya-skin-',suffix='.tmp',dir=destination)
    try:
        with os.fdopen(descriptor,'wb') as file:
            uv = mesh_uvs(body.data)
            file.write(struct.pack('<8sIII', b'KAVSKN01', len(uv), size, len(maps)))
            file.write(uv.astype('<f4').tobytes())
            for color_name, bump_name in maps:
                texture = np.empty((size,size,4),dtype=np.uint8)
                for image_name, channels in ((color_name, slice(0,3)), (bump_name, slice(3,4))):
                    image = bpy.data.images.get(image_name)
                    if image is None or not image.packed_file:
                        raise ValueError('Missing packed owner texture: ' + image_name)
                    width,height = image.size
                    if width != 4096 or height != 4096:
                        raise ValueError('Unexpected owner texture dimensions: ' + image_name)
                    pixels = np.empty(width*height*4,dtype=np.float32)
                    image.pixels.foreach_get(pixels)
                    pixels = pixels.reshape((height,width,4))
                    source = pixels[2::4,2::4,:3 if channels.stop == 3 else 1]
                    texture[:,:,channels] = np.rint(np.clip(source,0,1)*255).astype(np.uint8)
                    del pixels
                file.write(texture.tobytes())
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary,path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    with open(path,'rb') as file:
        return hashlib.file_digest(file,'sha256').hexdigest()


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
        source = obj.data.attributes.get('skin_source_vertex')
        if source:
            groups = np.empty(count,dtype=np.int32)
            source.data.foreach_get('value',groups)
            combined = np.zeros((int(groups.max())+1,3),dtype=np.float32)
            np.add.at(combined,groups,n)
            n = combined[groups]
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        return p, n
    finally:
        evaluated.to_mesh_clear()


def fitted_top_binding(body, rest_body, rest_top, minimum, maximum):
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
        distances[index] = min(maximum,max(minimum,distance))
    print('TOP BINDING',len(bindings),'max original distance',farthest,flush=True)
    return bindings,weights,distances


def fit_top(body_positions, body_normals, binding):
    triangles,weights,distances = binding
    positions = np.einsum('ij,ijk->ik',weights,body_positions[triangles])
    normals = np.einsum('ij,ijk->ik',weights,body_normals[triangles])
    normals /= np.maximum(np.linalg.norm(normals,axis=1,keepdims=True),1e-8)
    return positions + normals*distances[:,None],normals


def bake_hem_springs(samples, selections, seconds, loop):
    """Bake bounded tangential spring lag for outer garment hems.

    Each selected point follows its fitted surface with a damped spring. The
    tangential component is capped at 8 mm, preserving normal clearance from
    the body. Cyclic clips are pre-rolled twice before recording the loop.
    """
    frame_count = len(samples)
    interval = seconds / (frame_count-1)
    substeps = max(1,math.ceil(interval/0.01))
    step = interval/substeps
    max_offset = 0.0
    for vertices,weight in selections:
        targets = np.stack([p[vertices] for p,_ in samples])
        state = targets[0].copy()
        velocity = np.zeros_like(state)
        cycle = loop and np.max(np.abs(targets[-1]-targets[0])) < 0.003
        recorded = np.zeros_like(targets)
        for pass_index in range(3 if cycle else 1):
            if not cycle:
                recorded[0] = targets[0]
            for index in range(1,frame_count):
                previous,target = targets[index-1],targets[index]
                for substep in range(1,substeps+1):
                    goal = previous+(target-previous)*(substep/substeps)
                    velocity += ((goal-state)*320.0-velocity*28.0)*step
                    state += velocity*step
                    delta = state-goal
                    length = np.linalg.norm(delta,axis=1,keepdims=True)
                    state = goal + delta*np.minimum(1.0,0.008/np.maximum(length,1e-8))
                normal = samples[index][1][vertices]
                delta = state-target
                delta -= normal*np.sum(delta*normal,axis=1,keepdims=True)
                delta *= weight[:,None]
                recorded[index] = target+delta
                if len(delta):
                    max_offset = max(max_offset,float(np.max(np.linalg.norm(delta,axis=1))))
            if cycle:
                recorded[0] = recorded[-1]
        if cycle:
            recorded[-1] = recorded[0]
        for index,(p,_) in enumerate(samples):
            p[vertices] = recorded[index]
    return max_offset


def bake_soft_tissue_lag(samples, weights, seconds, loop):
    """Bounded inertial lag on the fitted body and corresponding garment regions.

    The same smooth field moves each layer to preserve fit. This approximates
    secondary motion, not a volumetric tissue or cloth simulation. Endpoints of
    cyclic clips are blended only when their underlying geometry already closes.
    """
    interval = seconds / (len(samples)-1)
    steps = max(1, math.ceil(interval / 0.01))
    dt = interval / steps
    max_offset = 0.0
    for field in weights:
        selected = np.flatnonzero(field > 0.02)
        if not len(selected):
            continue
        w = field[selected]
        targets = np.stack([np.average(p[selected], axis=0, weights=w) for p,_ in samples])
        state = targets[0].copy()
        velocity = np.zeros(3, dtype=np.float32)
        offsets = np.zeros_like(targets)
        closed = loop and np.max(np.abs(targets[-1]-targets[0])) < 0.003
        for _ in range(3 if closed else 1):
            for i in range(1,len(samples)):
                for substep in range(1,steps+1):
                    goal = targets[i-1] + (targets[i]-targets[i-1]) * (substep/steps)
                    velocity += ((goal-state)*180.0 - velocity*24.0)*dt
                    state += velocity*dt
                delta = state-targets[i]
                length = float(np.linalg.norm(delta))
                if length > 0.003:
                    delta *= 0.003/length
                offsets[i] = delta
            if closed:
                offsets[0] = offsets[-1]
        for i,(p,_) in enumerate(samples):
            p[selected] += w[:,None] * offsets[i]
        max_offset = max(max_offset, float(np.max(np.linalg.norm(offsets,axis=1))))
    return max_offset


def main():
    if '--' not in sys.argv or len(sys.argv) - sys.argv.index('--') != 2:
        raise ValueError('Pass exactly one output directory after --')
    destination = os.path.abspath(sys.argv[-1])
    os.makedirs(destination, exist_ok=True)
    scene = bpy.data.scenes['Scene']
    bpy.context.window.scene = scene
    retained = {name for name, _, _ in OBJECTS}
    for obj in scene.objects:
        if obj.type == 'MESH' and obj.name not in retained and obj.name in bpy.context.view_layer.objects:
            obj.hide_set(True)
    rig = bpy.data.objects['Lucia']
    if not rig.animation_data:
        raise ValueError('Lucia rig has no authored actions')
    # The source eyelid channels are keyed directly, but their constraints
    # copy from script-driven helper bones. Auto-execution remains disabled;
    # exposing the keyed controls gives the exported mesh the authored blink.
    for bone in rig.pose.bones:
        if bone.name.startswith('eyelid'):
            for constraint in bone.constraints:
                if constraint.type == 'COPY_TRANSFORMS' and '(drv)' in constraint.subtarget:
                    constraint.mute = True
    blink = bpy.data.actions['Face | Blink']
    blink_channels = []
    for layer in blink.layers:
        for strip in layer.strips:
            for slot in blink.slots:
                bag = strip.channelbag(slot)
                if bag:
                    for curve in bag.fcurves:
                        if 'pose.bones["eyelid' in curve.data_path and curve.data_path.endswith('.rotation_euler'):
                            bone_name = curve.data_path.split('"')[1]
                            blink_channels.append((bone_name,curve.array_index,float(curve.evaluate(5))))
    if not blink_channels:
        raise ValueError('The source blink has no eyelid channels')
    for track in rig.animation_data.nla_tracks:
        track.mute = True
    rig.animation_data.action = bpy.data.actions['Idle | Relaxed breathing']
    scene.frame_set(1)
    graph = bpy.context.evaluated_depsgraph_get()
    objects = [build_lod(bpy.data.objects[name], budget, role, graph, scene)
               for name,budget,role in OBJECTS]
    print('LOD', [(o.name, len(o.data.vertices), len(o.data.polygons)) for o in objects], flush=True)
    count = sum(len(o.data.vertices) for o in objects)
    if not 0 < count <= MAX_VERTICES:
        raise ValueError('vertex budget exceeded: ' + str(count))
    colors, indices = [], []
    layer_ranges = {}
    variant_ranges = []
    skin_ranges = []
    offset = 0
    for obj, (_, _, role) in zip(objects,OBJECTS):
        mesh = obj.data
        mesh.calc_loop_triangles()
        colors.append(mesh_colors(mesh))
        first_index = len(indices)
        if role == 'body':
            materials = {'Face-3':'face', 'Torso-3':'torso', 'Arms-3':'arms',
                         'Legs-3':'legs', 'Lips-3':'lips'}
            groups = {name: [] for name in ('base','face','torso','arms','legs','lips')}
            for triangle in mesh.loop_triangles:
                material = mesh.materials[triangle.material_index]
                group = materials.get(material.name if material else '', 'base')
                groups[group].extend(offset + vi for vi in triangle.vertices)
            for group, group_indices in groups.items():
                start = len(indices)
                indices.extend(group_indices)
                if group != 'base' and group_indices:
                    skin_ranges.append({'material':group,'firstIndex':start,'indexCount':len(group_indices)})
        else:
            for triangle in mesh.loop_triangles:
                indices.extend(offset + vi for vi in triangle.vertices)
        if role in {'variantWaistcoat','variantDenim'}:
            variant_id, variant_layer = (('waistcoat','outerTop') if role == 'variantWaistcoat'
                                          else ('denimShorts','outerBottom'))
            variant_ranges.append({'id':variant_id,'layer':variant_layer,'firstIndex':first_index,
                                   'indexCount':len(indices)-first_index})
        if role in {'innerTop','innerBottom','outerTop','outerBottom','footwear'}:
            if role not in layer_ranges:
                layer_ranges[role] = {'id':role,'firstIndex':first_index,'indexCount':0}
            layer_ranges[role]['indexCount'] += len(indices)-first_index
        offset += len(mesh.vertices)
    if not 0 < len(indices) <= MAX_INDICES or max(indices) >= count:
        raise ValueError('index budget exceeded or invalid')
    graph.update()
    initial = [vertex_arrays(o, graph)[0] for o in objects]
    body_relief_faces = [tuple(triangle.vertices) for triangle in objects[0].data.loop_triangles]
    lower_relief_faces = {
        index: np.asarray([triangle.vertices[:] for triangle in obj.data.loop_triangles], dtype=np.int32)
        for index, (obj, (_, _, role)) in enumerate(zip(objects, OBJECTS))
        if role in {'outerBottom', 'innerBottom', 'variantDenim'}
    }
    clearances = {6:(0.004,0.008), 7:(0.004,0.008),
                  8:(0.018,0.030), 9:(0.018,0.030), 10:(0.026,0.045)}
    bindings = {index:fitted_top_binding(objects[0],initial[0],initial[index],*clearance)
                for index,clearance in clearances.items()}
    # Keep the authored denim silhouette and seams, while fitting the small
    # central fly region clear of the body and underlying briefs. Fade the
    # correction at its boundary so it does not make a hard crease.
    denim_index = next(i for i, (_, _, role) in enumerate(OBJECTS) if role == 'variantDenim')
    denim_rest = initial[denim_index]
    denim_fly_weight = (np.clip((0.10-np.abs(denim_rest[:,0]))/0.035,0,1)
                        * np.clip((1.07-denim_rest[:,2])/0.07,0,1)
                        * np.clip((-denim_rest[:,1]-0.025)/0.04,0,1))
    denim_fly_binding = fitted_top_binding(objects[0],initial[0],denim_rest,0.025,0.045)
    hem_selections = []
    for index in (8,9,10):
        height = initial[index][:,2]
        weight = np.clip((float(np.min(height))+0.09-height)/0.07,0,1)
        local = np.flatnonzero(weight > 0)
        start = sum(len(obj.data.vertices) for obj in objects[:index])
        hem_selections.append((local+start,weight[local]))
    points = np.concatenate(initial)
    # Alternate clothing must not change the character's base origin.
    body_points = np.concatenate([positions for positions,(_,_,role) in zip(initial,OBJECTS)
                                  if not role.startswith('variant')])
    floor = float(np.min(body_points[:,2]))
    center = np.array([(body_points[:,0].min()+body_points[:,0].max())/2,
                       (body_points[:,1].min()+body_points[:,1].max())/2, floor], dtype=np.float32)
    initial_hip = np.asarray(rig.pose.bones['hip'].matrix.translation, dtype=np.float32)
    # Local rest-space weights are shared by body and clothes; smooth falloff
    # keeps seams coherent and excludes hair, eyes, footwear and jewellery.
    rest_local = (points-center)[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
    hip_local = (initial_hip-center)[[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
    eligible = np.concatenate([np.full(len(o.data.vertices), role in
        {'body','innerTop','innerBottom','outerTop','outerBottom','variantWaistcoat','variantDenim'}) for o,(_,_,role) in zip(objects,OBJECTS)])
    soft_weights = []
    for height, width, vertical in [(hip_local[1]+0.40,0.22,0.15),(hip_local[1]-0.09,0.17,0.13)]:
        field = np.exp(-0.5*((rest_local[:,0]/width)**2 + ((rest_local[:,1]-height)/vertical)**2))
        field *= eligible
        soft_weights.append(field.astype(np.float32))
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
    hand_tracks = []
    with atomic_pack(output) as file:
        file.write(struct.pack('<8sIII',b'KAVYAH01',count,len(indices),len(CLIPS)))
        file.write(np.concatenate(colors).astype('<f4').tobytes())
        file.write(np.asarray(indices,dtype='<u2').tobytes())
        foot_rest = {side:rig.pose.bones['foot.ik.'+side].matrix.translation.copy()
                     for side in ('L','R')}
        hand_rest = {side:rig.pose.bones['hand.ik.'+side].matrix.translation.copy()
                     for side in ('L','R')}
        for name, action_name, last_frame, duration in CLIPS:
            action = bpy.data.actions[action_name]
            # An action may key only part of the rig. Clear the preceding
            # action's pose so unkeyed channels cannot leak into this clip.
            rig.animation_data.action = None
            for bone in rig.pose.bones:
                bone.matrix_basis.identity()
            rig.animation_data.action = action
            if action.slots:
                rig.animation_data.action_slot = action.slots[0]
            first = 346.0 if name in {'washHands','washDishes'} else 210.0 if name == 'sleepBed' else 225.0 if name == 'shower' else float(action.frame_range[0])
            last = float(last_frame or action.frame_range[1])
            seconds = float(duration if duration is not None else (last-first)/24.0)
            frames = max(2, int(round(seconds*FPS))+1)
            file.write(struct.pack('<16sIf',name.encode('ascii'),frames,seconds))
            samples = []
            for frame_index, frame in enumerate(np.linspace(first,last,frames)):
                progress = frame_index / (frames-1)
                if name in {'dressLower','dressAll'}:
                    lower = progress if name == 'dressLower' else max(0.0,(progress-0.4)/0.6)
                    # Reuse the owner's authored shallow squat and return.
                    frame = float(np.interp(lower,[0,0.22,0.48,0.65,0.82,1],[1,20,52,100,40,1]))
                if name in {'reliefSeat','reliefSquat'}:
                    frame = RELIEF['source_frame'](name, progress)
                if name == 'handsKnees':
                    eased = progress*progress*(3-2*progress)
                    frame = 1 + 39*eased
                if name == 'bookReach':
                    envelope = math.sin(math.pi*progress)**2
                    frame = 1 + 34*envelope
                if name == 'giveCup':
                    # Ease forward, hold for a visible exchange at 0.7–1.0 s,
                    # then return to the original reach action's end pose.
                    frame = float(np.interp(progress,[0,0.44,0.63,1],[first,44,44,last]))
                whole = int(math.floor(frame))
                scene.frame_set(whole,subframe=float(frame-whole))
                progress = frame_index / (frames-1)
                if name in {'reliefSeat','reliefSquat'}:
                    RELIEF['pose_relief'](name, progress, rig, graph)
                if name == 'faceSmile':
                    smile = math.sin(math.pi*progress)**2
                    for suffix in ('L','R'):
                        rig.pose.bones['lipCorner.'+suffix].location *= 2.2
                        rig.pose.bones['cheekUpper.'+suffix].location.z -= 0.002*smile
                elif name == 'faceGlance':
                    rig.pose.bones['gaze'].location.x *= 2.0
                    rig.pose.bones['gaze'].location.z *= 1.5
                if name in {'dressLower','dressAll'}:
                    top = progress / 0.4 if name == 'dressAll' and progress < 0.4 else None
                    for suffix,side in [('L',1),('R',-1)]:
                        hand = rig.pose.bones['hand.ik.'+suffix]
                        matrix = hand.matrix.copy()
                        if top is not None:
                            key = [0,0.20,0.48,0.72,1]
                            target = Vector((side*float(np.interp(top,key,[0.31,0.19,0.16,0.34,0.31])),
                                             float(np.interp(top,key,[-0.06,-0.12,-0.14,-0.08,-0.06])),
                                             float(np.interp(top,key,[1.00,1.02,1.48,1.35,1.00]))))
                            weight = float(np.interp(top,[0,0.12,0.82,1],[0,1,1,0]))
                        else:
                            key = [0,0.20,0.48,0.65,0.82,1]
                            target = Vector((side*float(np.interp(lower,key,[0.31,0.19,0.17,0.16,0.30,0.31])),
                                             float(np.interp(lower,key,[-0.06,-0.12,-0.18,-0.23,-0.08,-0.06])),
                                             float(np.interp(lower,key,[1.00,0.98,0.55,0.22,0.84,1.00]))))
                            weight = float(np.interp(lower,[0,0.12,0.86,1],[0,1,1,0]))
                        matrix.translation = matrix.translation.lerp(target,weight)
                        hand.matrix = matrix
                        # The authored source has a wider foot stance; blend
                        # it to idle at either end to avoid a visible pop.
                        foot = rig.pose.bones['foot.ik.'+suffix]
                        matrix = foot.matrix.copy()
                        envelope = float(np.interp(lower,[0,0.15,0.85,1],[0,1,1,0]))
                        matrix.translation = foot_rest[suffix].lerp(matrix.translation,envelope)
                        foot.matrix = matrix
                if name in {'putInnerTop','takeInnerTop','putOuterTop','takeOuterTop',
                            'putInnerBottom','takeInnerBottom','putOuterBottom','takeOuterBottom'}:
                    # The authored actions start/end in their held-garment
                    # poses. Ease hands/feet to the normal idle controls so
                    # choosing or finishing an item does not snap limbs.
                    envelope = float(np.interp(progress,[0,0.12,0.88,1],[0,1,1,0]))
                    for side in ('L','R'):
                        for prefix,rest in [('hand.ik.',hand_rest),('foot.ik.',foot_rest)]:
                            control = rig.pose.bones[prefix+side]
                            matrix = control.matrix.copy()
                            matrix.translation = rest[side].lerp(matrix.translation,envelope)
                            control.matrix = matrix
                if name in {'putInnerBottom','takeInnerBottom','putOuterBottom','takeOuterBottom'}:
                    # The owner's lower-body clips initially keep the palms
                    # near the waist. Guide them toward the thighs and knees
                    # as the garment travels down, and reverse for dressing.
                    removal = progress if name.startswith('take') else 1-progress
                    travel = max(0.0,min(1.0,(removal-0.12)/0.68))
                    travel = travel*travel*(3-2*travel)
                    rise = max(0.0,min(1.0,(removal-0.10)/0.35))
                    release = max(0.0,min(1.0,(removal-0.86)/0.14))
                    rise = rise*rise*(3-2*rise)
                    release = release*release*(3-2*release)
                    bend = rise*(1-release)
                    hip = rig.pose.bones['hip']
                    matrix = hip.matrix.copy()
                    matrix.translation += Vector((0,-0.03*bend,-0.30*bend))
                    hip.matrix = matrix
                    # Re-evaluate before placing knee poles: otherwise their
                    # parent-relative transforms invert as the pelvis lowers.
                    graph.update()
                    for suffix,side in [('L',1),('R',-1)]:
                        knee = rig.pose.bones['knee.pt.ik.'+suffix]
                        matrix = knee.matrix.copy()
                        matrix.translation = Vector((side*(0.15+0.10*bend),-0.65,0.40))
                        knee.matrix = matrix
                    graph.update()
                    blend = float(np.interp(progress,[0,0.12,0.88,1],[0,1,1,0]))
                    for suffix,side in [('L',1),('R',-1)]:
                        control = rig.pose.bones['hand.ik.'+suffix]
                        matrix = control.matrix.copy()
                        target = Vector((side*(0.21-0.04*travel),-0.12-0.04*travel,1.0-0.56*travel))
                        matrix.translation = matrix.translation.lerp(target,0.9*blend)
                        control.matrix = matrix
                if name in {'giveCup','gripCup','reach','eatFood','cookFood'}:
                    # Rig's finger master drives the four digits through its
                    # existing constraints. A modest thumb curl opposes them.
                    if name == 'giveCup':
                        grip = float(np.interp(progress,[0,0.08,0.44,0.62,0.75,1],[0,0.55,0.55,0.20,0,0]))
                    elif name == 'gripCup':
                        grip = min(1.0,progress*6)*0.55
                        hand = rig.pose.bones['hand.ik.R']
                        matrix = hand.matrix.copy()
                        matrix.translation = matrix.translation.lerp(Vector((-0.25,-0.12,1.04)),min(1.0,progress*6))
                        hand.matrix = matrix
                    else:
                        grip = 0.30 * math.sin(math.pi*progress)**2
                    rig.pose.bones['fingers.R'].rotation_euler.x += grip
                    rig.pose.bones['thumb.R'].rotation_euler.x += 0.35*grip
                    if name in {'giveCup','gripCup','eatFood'}:
                        attention = min(1.0,progress*5) * (1.0 if name == 'gripCup' else min(1.0,(1-progress)*5))
                        rig.pose.bones['gaze'].location.x -= 0.015*attention
                        rig.pose.bones['gaze'].location.z -= 0.012*attention
                if name in {'bendForward','bendBackward','handsKnees','bookReach'}:
                    eased = progress*progress*(3-2*progress)
                    if name == 'bookReach': eased = math.sin(math.pi*progress)**2
                    angle = {'bendForward':math.pi/2, 'bendBackward':-math.pi/6,
                             'handsKnees':1.35, 'bookReach':1.20}[name]
                    if name == 'handsKnees':
                        hip = rig.pose.bones['hip']
                        matrix = hip.matrix.copy()
                        matrix.translation.z -= 0.29*eased
                        hip.matrix = matrix
                        for side,sign in [('L',1),('R',-1)]:
                            foot = rig.pose.bones['foot.ik.'+side]
                            matrix = foot.matrix.copy()
                            matrix.translation = matrix.translation.lerp(Vector((sign*0.14,0.34,0.04)),eased)
                            foot.matrix = matrix
                            pole = rig.pose.bones['knee.pt.ik.'+side]
                            matrix = pole.matrix.copy()
                            matrix.translation = matrix.translation.lerp(Vector((-sign*0.22,-0.48,0.08)),eased)
                            pole.matrix = matrix
                    rig.pose.bones['spine'].rotation_euler.x += angle*eased
                    graph.update()
                    for side,sign in [('L',1),('R',-1)]:
                        hand = rig.pose.bones['hand.ik.'+side]
                        matrix = hand.matrix.copy()
                        if name == 'bendForward': target = Vector((sign*0.24,-0.48,0.70))
                        elif name == 'bendBackward': target = Vector((sign*0.29,0.07,0.99))
                        elif name == 'handsKnees': target = Vector((sign*0.23,-0.48,0.05))
                        elif side == 'L': target = Vector((0.24,-0.12,0.61))
                        else:
                            # The notebook sits flat; approach its near edge
                            # with the wrist raised above the cover.
                            target = Vector((0.005,-0.453,0.504))
                        matrix.translation = matrix.translation.lerp(target,eased)
                        hand.matrix = matrix
                        if name == 'bookReach' and side == 'R':
                            # Open while approaching, close around the book at
                            # contact, then keep the grasp as the arm returns.
                            # Reverse playback releases at the tabletop.
                            grip = float(np.interp(progress,[0,0.28,0.45,0.53,1],[0,0,0.48,0.60,0.60]))
                            hand.rotation_euler.x += 0.22*eased
                            hand.rotation_euler.z -= 0.14*eased
                            rig.pose.bones['fingers.R'].rotation_euler.x += grip
                            rig.pose.bones['thumb.R'].rotation_euler.x += 0.35*grip
                if name in {'jumpHigh','stretch'}:
                    # Add a smooth arm reach and, for the high jump, a modest
                    # knee tuck to the existing authored pose. The controller
                    # supplies the actual world-space jump height.
                    envelope = math.sin(math.pi*progress)**2
                    for suffix,side in [('L',1),('R',-1)]:
                        hand = rig.pose.bones['hand.ik.'+suffix]
                        matrix = hand.matrix.copy()
                        if name == 'stretch':
                            target = Vector((side*0.24,-0.02,1.85))
                            matrix.translation = matrix.translation.lerp(target,envelope)
                        else:
                            matrix.translation += Vector((side*0.10,0,0.24))*envelope
                        hand.matrix = matrix
                        if name == 'jumpHigh':
                            foot = rig.pose.bones['foot.ik.'+suffix]
                            matrix = foot.matrix.copy()
                            matrix.translation += Vector((0,0.05,0.12))*envelope
                            foot.matrix = matrix
                if name in {'sitSofa','sitSofaRelaxed','sitBed'}:
                    spread = min(1.0,max(0.0,(progress-0.30)/0.55))
                    ease = progress*progress*(3-2*progress)
                    # Counter the matching world-space seat translation, so
                    # the planted shoes stay near their approach positions.
                    compensation = 0.42 if name == 'sitBed' else 0.25
                    outward = 0.10 if name == 'sitSofaRelaxed' else 0.04
                    for side,sign in [('L',1),('R',-1)]:
                        foot = rig.pose.bones['foot.ik.'+side]
                        matrix = foot.matrix.copy()
                        matrix.translation.y -= compensation*ease
                        matrix.translation.x += sign*outward*spread
                        foot.matrix = matrix
                    graph.update()
                    # Align the knee poles over the feet as the legs spread,
                    # keeping the lower legs from angling sharply inward.
                    for side,sign in [('L',1),('R',-1)]:
                        pole = rig.pose.bones['knee.pt.ik.'+side]
                        matrix = pole.matrix.copy()
                        pole_span = 0.34 if name == 'sitSofaRelaxed' else 0.29
                        matrix.translation.x += (sign*pole_span-matrix.translation.x)*spread
                        pole.matrix = matrix
                if name in GAITS:
                    travel,support,strike,clearance = GAITS[name]
                    for side,offset in [('L',0.0),('R',0.5)]:
                        phase = (progress+offset)%1.0
                        advance,lift = gait_foot(phase,travel,support,strike,clearance)
                        control = rig.pose.bones['foot.ik.'+side]
                        matrix = control.matrix.copy()
                        target = foot_rest[side].copy()
                        if name in {'left','right'}:
                            target.x += advance*(1 if name == 'left' else -1)
                        else:
                            target.y += advance*(1 if name == 'back' else -1)
                        target.z += lift
                        matrix.translation = target
                        control.matrix = matrix
                if name == 'sleepBed':
                    closed = min(1.0,max(0.0,(progress-0.55)/0.25))
                    for bone_name,axis,value in blink_channels:
                        rig.pose.bones[bone_name].rotation_euler[axis] = value*closed
                    hip = rig.pose.bones['hip'].matrix.translation
                    for suffix,side in [('L',1),('R',-1)]:
                        foot = rig.pose.bones['foot.ik.'+suffix]
                        matrix = foot.matrix.copy()
                        target = hip + Vector((side*0.11,-0.80,-0.02))
                        matrix.translation = matrix.translation.lerp(target,closed)
                        foot.matrix = matrix
                if name in {'swim','eatFood','cookFood'}:
                    phase = 2*math.pi*progress
                    if name == 'swim':
                        for suffix, side, offset in [('L',1,0),('R',-1,math.pi)]:
                            stroke = phase+offset
                            control = rig.pose.bones['hand.ik.'+suffix]
                            matrix = control.matrix.copy()
                            matrix.translation = Vector((side*0.20,0.02+0.10*max(0,math.sin(stroke)),
                                                         1.32+0.31*math.cos(stroke)))
                            control.matrix = matrix
                            foot = rig.pose.bones['foot.ik.'+suffix]
                            matrix = foot.matrix.copy()
                            matrix.translation += Vector((0,0.07*math.sin(stroke),0.025*math.sin(stroke)))
                            foot.matrix = matrix
                    else:
                        control = rig.pose.bones['hand.ik.R']
                        matrix = control.matrix.copy()
                        if name == 'eatFood':
                            head = rig.pose.bones['head'].matrix.translation
                            mouth = head + Vector((0.045,-0.10,0.04))
                            matrix.translation = matrix.translation.lerp(mouth,0.82*math.sin(math.pi*progress)**2)
                        else:
                            hip = rig.pose.bones['hip'].matrix.translation
                            matrix.translation = Vector((hip.x-0.18,hip.y-0.34+0.035*math.cos(phase),
                                                         1.03+0.025*math.sin(phase)))
                        control.matrix = matrix
                graph.update()
                data = [vertex_arrays(o, graph) for o in objects]
                for garment_index,binding in bindings.items():
                    data[garment_index] = fit_top(data[0][0],data[0][1],binding)
                denim_positions, denim_normals = data[denim_index]
                fitted_positions, _ = fit_top(data[0][0],data[0][1],denim_fly_binding)
                blend = denim_fly_weight[:,None]
                data[denim_index] = (denim_positions*(1-blend) + fitted_positions*blend,
                                     denim_normals)
                if name in {'reliefSeat','reliefSquat'}:
                    surface = RELIEF['knee_surface'](data[0][0], body_relief_faces) if progress > 0.58 else None
                    for index, faces in lower_relief_faces.items():
                        original, normal = data[index]
                        data[index] = RELIEF['gather_at_knees'](
                            progress, rig, initial[index], original, normal, faces, surface,
                            inner=OBJECTS[index][2] == 'innerBottom')
                if any(len(p) != len(o.data.vertices) for o,(p,n) in zip(objects,data)):
                    raise ValueError('Topology changed during ' + name)
                p = np.concatenate([d[0] for d in data])
                n = np.concatenate([d[1] for d in data])
                if name in {'washHands','washDishes','sleepBed','shower'}:
                    # The authored sink sequence moves the actor through a
                    # private room. Keep only local motion at the game sink.
                    root = np.asarray(rig.evaluated_get(graph).matrix_world, dtype=np.float32)
                    inverse = np.linalg.inv(root[:3,:3])
                    p = (p-root[:3,3]) @ inverse.T
                    n = n @ root[:3,:3]
                    n /= np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-8)
                    hip = np.asarray(rig.pose.bones['hip'].matrix.translation,dtype=np.float32)
                    p[:,:2] -= hip[:2]-initial_hip[:2]
                    if name == 'sleepBed':
                        upper = np.clip((p[:,1]-initial_hip[1]-0.03)/0.48,0,1)
                        p[:,2] -= 0.13*closed*upper
                p -= center
                if name in {'jump','jumpHigh'}:
                    hip = np.asarray(rig.pose.bones['hip'].matrix.translation,dtype=np.float32)
                    p[:,2] -= max(0.0, float(hip[2]-initial_hip[2]))
                p = p[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
                n = n[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)
                if name == 'swim':
                    # Horizontal posture, with a modest roll about the stroke
                    # axis. The water controller supplies world placement.
                    p[:,[1,2]] = np.stack((0.85-p[:,2],p[:,1]-0.85),axis=1)
                    n[:,[1,2]] = np.stack((-n[:,2],n[:,1]),axis=1)
                    roll = 0.10*math.sin(2*math.pi*progress)
                    cosine,sine = math.cos(roll),math.sin(roll)
                    px,py = p[:,0].copy(),p[:,1].copy()-0.85
                    nx,ny = n[:,0].copy(),n[:,1].copy()
                    p[:,0],p[:,1] = cosine*px-sine*py,0.85+sine*px+cosine*py
                    n[:,0],n[:,1] = cosine*nx-sine*ny,sine*nx+cosine*ny
                if name in {'reach','washHands','pushDoor','pullDoor'} and (
                    frame_index == frames//2 or name == 'washHands' and frame_index in {0,frames//4,3*frames//4,frames-1}
                ):
                    positions = {}
                    for hand, (vertices,weights) in hands.items():
                        positions[hand] = np.average(p[vertices],axis=0,weights=weights).round(4).tolist()
                    print('HAND',name,round(frame_index*seconds/(frames-1),3),positions,flush=True)
                samples.append((p,n))
            cyclic = name in {'idle','walk','jog','run','sprint','back','left','right','swim','sitSofaRelaxed'}
            soft_offset = bake_soft_tissue_lag(samples,soft_weights,seconds,cyclic) if name in {
                'idle','walk','jog','run','sprint','jump','jumpHigh','stretch','reach'
            } else 0.0
            max_hem = bake_hem_springs(samples,hem_selections,seconds,cyclic)
            if name in {'idle','walk','jog','run','sprint','back','left','right','crouch','squat','jump','jumpHigh','bookReach','reach','pushDoor','pullDoor','giveCup','gripCup',
                        'eatFood','cookFood','washDishes','dressLower','dressAll',
                        'putInnerTop','takeInnerTop','putOuterTop','takeOuterTop',
                        'putInnerBottom','takeInnerBottom','putOuterBottom','takeOuterBottom'}:
                hand_track = {'id':name,'duration':seconds,'left':[],'right':[]}
                for p,_ in samples:
                    for label,key in [('left','hand0.L'),('right','hand0.R')]:
                        vertices,weights = hands[key]
                        hand_track[label].append([round(float(v),4) for v in np.average(p[vertices],axis=0,weights=weights)])
                hand_tracks.append(hand_track)
            for p,n in samples:
                packed = np.empty((count,6),dtype='<i2')
                mm = np.rint(p*1000)
                if not np.all(np.isfinite(mm)) or np.max(np.abs(mm)) > 32767:
                    raise ValueError('Invalid positions during ' + name)
                packed[:,:3] = mm.astype(np.int16)
                packed[:,3:] = np.rint(np.clip(n,-1,1)*32767).astype(np.int16)
                file.write(packed.tobytes())
            print('CLIP',name,frames,round(seconds,3),'max hem offset mm',round(max_hem*1000,3),'soft lag mm',round(soft_offset*1000,3),flush=True)
    print('PACK', output, os.path.getsize(output), 'vertices',count,'indices',len(indices),
          'origin',center.tolist(),flush=True)
    with open(output,'rb') as file:
        digest = hashlib.file_digest(file,'sha256').hexdigest()
    skin_digest = write_skin_pack(destination,objects[0])
    sidecar = {'version':1,'vertexCount':count,'indexCount':len(indices),
               'packSHA256':digest,'layers':[layer_ranges[key] for key in
                                              ('innerTop','innerBottom','outerTop','outerBottom','footwear')],
               'variants':variant_ranges,'handTracks':hand_tracks,
               'skin':{'sha256':skin_digest,'vertexCount':len(objects[0].data.vertices),
                       'size':1024,'ranges':skin_ranges}}
    # Keep the hash-bound sidecar within the same limit enforced by the
    # runtime loader and macOS packaging script before publishing it.
    sidecar_json = json.dumps(sidecar,separators=(',',':'),allow_nan=False)
    if len(sidecar_json.encode('utf-8')) > 65_536:
        raise ValueError('Kavya clothing manifest exceeds 64 KiB')
    descriptor, temporary = tempfile.mkstemp(prefix='.kavya-layers-',suffix='.tmp',dir=destination)
    try:
        with os.fdopen(descriptor,'w',encoding='utf-8') as file:
            file.write(sidecar_json)
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary,os.path.join(destination,'kavya-home-layers.json'))
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    print('LAYERS',sidecar['layers'],'hand tracks',len(hand_tracks),flush=True)


if __name__ == '__main__':
    main()
