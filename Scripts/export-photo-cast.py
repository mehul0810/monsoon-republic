"""Export an evaluated, dressed photo-cast fixture from the supplied Blender scene.

Run Blender --background --factory-startup --disable-autoexec SOURCE.blend --python
Scripts/export-photo-cast.py -- OUTPUT_DIRECTORY [Kavya|Idris]. Outputs are private.
The supplied pose is sampled at frame 1; output has no embedded 512 px textures.
"""
import hashlib
import json
import math
from pathlib import Path
import struct
import subprocess
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index('--') + 1:]
if len(args) not in (1, 2):
    raise SystemExit('Pass OUTPUT_DIRECTORY [Kavya|Idris] after --')
out = Path(args[0]).resolve()
out.mkdir(parents=True, exist_ok=True)
actors = [args[1]] if len(args) == 2 else ['Kavya', 'Idris']
if any(a not in ('Kavya', 'Idris') for a in actors):
    raise ValueError('Unsupported actor')
scene = bpy.data.scenes['00 | Original Kavya and Idris']
bpy.context.window.scene = scene
scene.frame_set(1)
source_root = Path(bpy.data.filepath).resolve().parent
expected = 'abc47223c594271421a5df083a9ab0f815731be1ce49205f361be7c540885160'
with Path(bpy.data.filepath).open('rb') as source_file:
    digest = hashlib.file_digest(source_file, 'sha256').hexdigest()
if digest != expected: raise ValueError('Unexpected photo-cast source blend')

# -90 degrees around X converts Blender Z-up / -Y-front to game Y-up / +Z-front.
conversion = Matrix.Rotation(-math.pi / 2, 4, 'X')
materials = [
    {'id': 0, 'linearColor': [1, 1, 1], 'metallicRoughness': {'metallic': 0, 'roughness': 1}},
    {'id': 1, 'linearColor': [1, 1, 1], 'metallicRoughness': {'metallic': 0, 'roughness': 1}},
    {'id': 2, 'linearColor': [.055, .033, .022], 'metallicRoughness': {'metallic': 0, 'roughness': .7}},
    {'id': 3, 'linearColor': [.30, .117, .053], 'metallicRoughness': {'metallic': 0, 'roughness': .8}},
    {'id': 4, 'linearColor': [.066, .092, .106], 'metallicRoughness': {'metallic': 0, 'roughness': .86}},
    {'id': 5, 'linearColor': [.106, .070, .045], 'metallicRoughness': {'metallic': 0, 'roughness': .54}},
    {'id': 6, 'linearColor': [.72, .65, .56], 'metallicRoughness': {'metallic': 0, 'roughness': .42}},
    {'id': 7, 'linearColor': [.09, .045, .022], 'metallicRoughness': {'metallic': 0, 'roughness': .5}},
]

def raster(actor, region, channel, output):
    label = 'Body 4096' if region == 'body' else 'Head 8K'
    folder = 'Baked 4K Body Skin' if region == 'body' else 'Baked 8K Head Skin'
    source = source_root / folder / f'{actor} - {label} - {channel}.png'
    # Blender UVs use V=0 at the image bottom. FFmpeg emits PNG rows top-down;
    # flip every channel to keep its first row at V=0 without changing UVs.
    result = subprocess.run(['ffmpeg', '-v', 'error', '-i', str(source), '-vf', 'scale=512:512:flags=lanczos,vflip',
                             '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgba', 'pipe:1'],
                            check=True, stdout=subprocess.PIPE)
    data = bytearray(result.stdout)
    if len(data) != 512 * 512 * 4: raise ValueError(f'Unexpected raster size: {source}')
    if channel == 'Roughness':
        for i in range(0, len(data), 4):
            value = data[i]; data[i:i+4] = bytes((0, value, 0, 255))
    output.write_bytes(data)

for actor in actors:
    rig = bpy.data.objects[f'{actor} | fitted study skeleton']
    body = bpy.data.objects[f'{actor} | continuous body surface']
    origin = rig.matrix_world.translation.copy()
    group_names = {g.index:g.name for g in body.vertex_groups}
    size = 1.0 if actor == 'Kavya' else 1.075
    underarm_height = (1.23 if actor == 'Kavya' else 1.17) * size
    arm_names = ('collar.', 'upper_arm.', 'forearm.', 'hand.')
    leg_names = ('thigh.', 'shin.', 'foot.', 'toe.')
    torso_names = ('pelvis', 'lumbar', 'chest', 'neck', 'head')
    vertices, influences = [], []
    indices = {i:[] for i in range(8)}
    source_counts = {}

    def game_point(p):
        return conversion @ (p - origin)
    def game_dir(v):
        return (conversion.to_3x3() @ v).normalized()
    def arm_surface(p):
        # In this source's A pose the empty gap between the flank and either
        # sleeve widens toward the hand. Filter auto-weights across that gap.
        edge = .235 - .16 * max(0., min(.24, p.y / size - 1.06))
        return abs(p.x) > edge * size and p.y > .62 * size

    def dressed(poly, p, arm):
        y = p.y / size
        if poly.material_index == 1:
            return 1
        if arm:
            return 3 if y > 1.13 else 0
        if y < .155:
            return 5
        if y < .94:
            return 4
        # A rounded crew neck reaches higher across the shoulder than at its centre.
        collar = 1.327 + min(.115, abs(p.x / size) * .72)
        return 3 if y < collar else 0

    def smooth_band(value, half_width):
        t = min(1., max(0., .5 + .5 * value / half_width))
        return t*t*(3.-2.*t)

    arm_joints = {name:game_point(rig.matrix_world @ rig.data.bones[name].head_local)
                  for name in group_names.values() if name.startswith(arm_names)}

    def bind_skin(vertex, p, arm):
        side = '.L' if p.x > 0 else '.R'
        if arm:
            # The wrist and elbow bend over a short band on the actual limb
            # axis. Distant influences in the source fit pull a bent forearm
            # out into a wedge when the palm turns to meet the wheel.
            if p.y < underarm_height:
                shoulder, elbow, wrist = (arm_joints[bone+side] for bone in ('upper_arm','forearm','hand'))
                upper_axis = (elbow-shoulder).normalized()
                lower_axis = (wrist-elbow).normalized()
                below_elbow = smooth_band((p-elbow).dot((upper_axis+lower_axis).normalized()), .063*size)
                below_wrist = smooth_band((p-wrist).dot(lower_axis), .035*size)
                return [[bone+side, w] for bone,w in (
                    ('upper_arm',1.-below_elbow),
                    ('forearm',below_elbow*(1.-below_wrist)),
                    ('hand',below_elbow*below_wrist)) if w > 0]
            allowed = lambda n: n.startswith(arm_names) and n.endswith(side)
        elif p.y < .84 * size:
            allowed = lambda n: (
                n.startswith(leg_names) and (n.endswith(side) or abs(p.x) < .04 * size)
            ) or (n == 'pelvis' and p.y > .78 * size)
        else:
            allowed = lambda n: n in torso_names or (
                p.y >= underarm_height and n.startswith(arm_names[:3]) and n.endswith(side)
            ) or (p.y < 1.04 * size and n.startswith('thigh.'))
        pairs = [(group_names[g.group], float(g.weight)) for g in vertex.groups
                 if g.group in group_names and g.weight > 0 and allowed(group_names[g.group])]
        pairs.sort(key=lambda pair: -pair[1])
        pairs = pairs[:4]
        total = sum(w for _,w in pairs)
        if total <= 0:
            raise ValueError(f'Unweighted body vertex: {actor} at {tuple(p)}')
        return [[name,weight/total] for name,weight in pairs]

    def collect(obj, maximum_triangles, mode, force_bone=None):
        # The approved shape keys are evaluated; deformation and costly subdivision
        # are excluded for a neutral bind before a bounded decimation pass.
        original_flags = [(m,m.show_viewport) for m in obj.modifiers]
        for modifier in obj.modifiers:
            if modifier.type in ('ARMATURE','MULTIRES','SUBSURF'): modifier.show_viewport = False
        bpy.context.view_layer.update()
        evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        mesh = bpy.data.meshes.new_from_object(evaluated, preserve_all_data_layers=True,
                                                depsgraph=bpy.context.evaluated_depsgraph_get())
        temp = bpy.data.objects.new('temporary cast reduction', mesh)
        scene.collection.objects.link(temp)
        temp.matrix_world = obj.matrix_world.copy()
        dec = temp.modifiers.new('bounded triangles', 'DECIMATE')
        dec.ratio = min(1.0, maximum_triangles / max(1, len(mesh.polygons) * 2))
        bpy.context.view_layer.update()
        evaluated = temp.evaluated_get(bpy.context.evaluated_depsgraph_get())
        reduced = evaluated.to_mesh(preserve_all_data_layers=True, depsgraph=bpy.context.evaluated_depsgraph_get())
        if mode == 'body':
            # Cut across the reduced surface at the three garment hems before
            # assigning them. A whole-face assignment would leave sawtooth cuffs.
            fitted = bmesh.new()
            fitted.from_mesh(reduced)
            inverse = temp.matrix_world.inverted()
            up = (temp.matrix_world.to_3x3().transposed() @ Vector((0, 0, 1))).normalized()
            for height in (.155, .94, 1.13):
                cut = inverse @ (origin + Vector((0, 0, height * size)))
                bmesh.ops.bisect_plane(
                    fitted, geom=[*fitted.verts, *fitted.edges, *fitted.faces],
                    dist=.00001, plane_co=cut, plane_no=up, clear_inner=False, clear_outer=False)
            fitted.to_mesh(reduced)
            fitted.free()
        # Below the armpit the arms and trunk are separate islands in a
        # horizontal slice. Use connected skin rather than a per-point X cutoff:
        # the inner elbow can be closer to the centre than the side of the shirt.
        arm_vertices = {}
        if mode == 'body':
            points = [game_point(temp.matrix_world @ v.co) for v in reduced.vertices]
            neighbours = {i: [] for i,p in enumerate(points) if p.y < underarm_height}
            for edge in reduced.edges:
                a,b = edge.vertices
                if a in neighbours and b in neighbours:
                    neighbours[a].append(b)
                    neighbours[b].append(a)
            for seed in neighbours:
                if seed in arm_vertices:
                    continue
                island = {seed}
                queue = [seed]
                while queue:
                    for i in neighbours[queue.pop()]:
                        if i not in island:
                            island.add(i)
                            queue.append(i)
                is_arm = any(abs(points[i].x) > .32*size and points[i].y < .96*size for i in island)
                if is_arm and any(points[i].y < .5*size for i in island):
                    raise ValueError(f'Arm connects to the legs in the {actor} bind pose')
                arm_vertices.update(dict.fromkeys(island, is_arm))
        reduced.calc_loop_triangles()
        normal_matrix = temp.matrix_world.to_3x3().inverted().transposed()
        uv_body = reduced.uv_layers.get('MR_Body_4K')
        uv_head = reduced.uv_layers.get('MR_Head_8K')
        if mode == 'body' and (uv_body is None or uv_head is None): raise ValueError('Missing body/head UV')
        before = len(vertices)
        clothing_edges = {}
        for tri in reduced.loop_triangles:
            poly = reduced.polygons[tri.polygon_index]
            world = [temp.matrix_world @ reduced.vertices[i].co for i in tri.vertices]
            points = [game_point(p) for p in world]
            centroid = sum(points, Vector()) / 3
            if mode == 'body':
                arm = sum(arm_vertices.get(i, arm_surface(p)) for i,p in zip(tri.vertices,points)) >= 2
                mat = dressed(poly, centroid, arm)
            elif mode == 'hair': mat = 2
            else: mat = 6 if 'sclera' in obj.name else 7
            normals = [game_dir(normal_matrix @ reduced.corner_normals[l].vector) for l in tri.loops]
            if mode == 'body' and mat in (3,4,5):
                offset = {3:.018,4:.013,5:.016}[mat]
                points = [p + n * offset for p,n in zip(points,normals)]
            if (points[1]-points[0]).cross(points[2]-points[0]).length <= .0000101: continue
            rows=[]
            for i, loop_index in enumerate(tri.loops):
                point, normal = points[i], normals[i]
                if mode == 'body':
                    uv = (uv_head if mat == 1 else uv_body).data[loop_index].uv
                    uv = [min(1,max(0,float(uv.x))),min(1,max(0,float(uv.y)))]
                    index = tri.vertices[i]
                    source_point = game_point(world[i])
                    pairs = bind_skin(reduced.vertices[index], source_point,
                                      arm_vertices.get(index, arm_surface(source_point)))
                else:
                    # Curves and eyes are authored head attachments. The root is
                    # rigid; braid tips carry a normalized motion mask in UV.y.
                    uv=[0, 0]
                    if 'braid' in obj.name.lower(): uv[1]=min(1,max(0,(1.43-point.y)/.23))
                    pairs=[[force_bone or 'head',1]]
                values=[*point,*normal,*uv]
                if not all(math.isfinite(float(v)) for v in values): raise ValueError('Non-finite geometry')
                rows.append((values,pairs))
            # Dedup full attributes and weights, preserving per-material UV seams.
            face_indices=[]
            for row, pairs in rows:
                key=tuple(round(float(v),6) for v in row)+tuple((n,round(w,6)) for n,w in pairs)
                if key not in vertex_lookup:
                    vertex_lookup[key]=len(vertices); vertices.append([float(v) for v in row]); influences.append(pairs)
                face_indices.append(vertex_lookup[key]); indices[mat].append(vertex_lookup[key])
            if mode == 'body':
                for i,j in ((0,1),(1,2),(2,0)):
                    a,b = tri.vertices[i],tri.vertices[j]
                    key=tuple(sorted((a,b)))
                    edge=clothing_edges.setdefault(key,[])
                    edge.append((mat,{a:face_indices[i],b:face_indices[j]}))
        if mode == 'body':
            # Close material boundaries where the raised clothing surface meets
            # the body or another garment. Per-loop weights follow both sides.
            for edge, faces in clothing_edges.items():
                if len(faces) != 2: continue
                (first,one),(second,two)=faces
                heights={0:0,1:0,3:.018,4:.013,5:.016}
                if first not in heights or second not in heights or heights[first] == heights[second]: continue
                material = first if heights[first]>heights[second] else second
                a,b=edge
                for ids in ((one[a],one[b],two[b]),(one[a],two[b],two[a])):
                    p,q,r=(Vector(vertices[i][:3]) for i in ids)
                    cross=(q-p).cross(r-p)
                    if cross.length <= .0000101: continue
                    normal=cross.normalized()
                    for old in ids:
                        row=vertices[old][:3]+list(normal)+vertices[old][6:8]
                        pairs=influences[old]
                        key=tuple(round(float(v),6) for v in row)+tuple((n,round(w,6)) for n,w in pairs)
                        if key not in vertex_lookup:
                            vertex_lookup[key]=len(vertices); vertices.append(row); influences.append(pairs)
                        indices[material].append(vertex_lookup[key])
        source_counts[obj.name]=len(vertices)-before
        evaluated.to_mesh_clear()
        bpy.data.objects.remove(temp,do_unlink=True)
        bpy.data.meshes.remove(mesh)
        for m,enabled in original_flags: m.show_viewport=enabled

    vertex_lookup={}
    materials[3]['linearColor'] = [.044,.17,.15] if actor == 'Kavya' else [.185,.143,.087]
    materials[4]['linearColor'] = [.073,.081,.11] if actor == 'Kavya' else [.055,.075,.093]
    materials[5]['linearColor'] = [.036,.030,.027]
    collect(body, 2300, 'body')
    collect(bpy.data.objects[f'{actor} | fitted scalp density'], 350, 'hair', 'head')
    # Sample original groom polylines into a small opaque ribbon set; do not
    # materialize millions of source curve vertices. Scalp ribbons remain rigid.
    groom = bpy.data.objects['Kavya | side-parted swept hair' if actor == 'Kavya' else 'Idris | short wavy hair']
    splines = groom.data.splines
    head_world = rig.matrix_world @ rig.data.bones['head'].head_local
    for chosen in range(80):
        spline = splines[(chosen * len(splines)) // 80]
        if len(spline.points) < 3: continue
        source = [groom.matrix_world @ spline.points[i].co.xyz for i in (0, len(spline.points)//2, len(spline.points)-1)]
        for j in range(2):
            a,b = source[j],source[j+1]
            tangent = b-a
            outward = (a+b)*.5-head_world
            across = tangent.cross(outward)
            if across.length < .000001: continue
            across.normalize(); across *= .0025
            normal = tangent.cross(across).normalized()
            if normal.dot(outward)<0: normal = -normal
            points = [game_point(p) for p in (a-across,a+across,b+across,b-across)]
            n = game_dir(normal)
            for face in ((0,1,2),(0,2,3)):
                p,q,r = (points[i] for i in face)
                if (q-p).cross(r-p).length <= .0000101: continue
                for i in face:
                    # Short groom hairs respond by millimetres, with anchored roots.
                    tip = .24 if actor == 'Idris' else .18
                    mobility = tip * (j + (i in (2,3))) / 2
                    row=[*points[i],*n,float(i in (1,2)),mobility]
                    key=tuple(round(float(v),6) for v in row)+(('head',1.0),)
                    if key not in vertex_lookup:
                        vertex_lookup[key]=len(vertices); vertices.append([float(v) for v in row]); influences.append([['head',1]])
                    indices[2].append(vertex_lookup[key])
    if actor == 'Kavya':
        collect(bpy.data.objects['Kavya | braid interwoven core'], 160, 'hair', 'head')
    for side in ('L','R'):
        for part in ('sclera','iris','pupil'):
            collect(bpy.data.objects[f'{actor} | {side} {part}'], 70, 'eye', 'head')
    all_indices=[]; submeshes=[]
    for mid, values in indices.items():
        if values:
            submeshes.append({'indexStart':len(all_indices),'indexCount':len(values),'material':mid})
            all_indices.extend(values)
    if len(vertices)>4096 or len(all_indices)//3>4096: raise ValueError(f'Aggregate budget {actor}: {len(vertices)} vertices {len(all_indices)//3} triangles')
    # Apply the same floor translation to geometry and all rig joints.
    floor = min(row[1] for row in vertices)
    for row in vertices: row[1] -= floor
    for a,b,c in zip(all_indices[::3],all_indices[1::3],all_indices[2::3]):
        p,q,r=(Vector(vertices[i][:3]) for i in (a,b,c))
        if (q-p).cross(r-p).length <= .00001: raise ValueError('Degenerate output')
    for row in vertices:
        n=Vector(row[3:6])
        if abs(n.length-1)>0.01: raise ValueError('Invalid normal')
    used={s['material'] for s in submeshes}
    mesh={'version':5,'vertices':vertices,'indices':all_indices,'materials':[m for m in materials if m['id'] in used], 'submeshes':submeshes}
    stem=actor.lower()+'-photo'
    mesh_bytes = (json.dumps(mesh, separators=(',', ':')) + '\n').encode('utf-8')
    (out/(stem+'.mesh.json')).write_bytes(mesh_bytes)
    joints={b.name:list(game_point(rig.matrix_world @ b.head_local) - Vector((0,floor,0))) for b in rig.data.bones}
    (out/(stem+'-bind.json')).write_text(json.dumps({'schemaVersion':1,'actor':actor,'vertices':influences,
        'joints':joints,'meshSHA256':hashlib.sha256(mesh_bytes).hexdigest(),'coordinates':'metres, +Y up, +Z front; minimum mesh Y is zero',
        'hairUV':'V is mobility 0 root to 1 braid tip', 'imageRows':'bottom-up, Blender UV V=0 is first row'},separators=(',',':'))+'\n')
    for region in ('body','head'):
        for channel,name in [('BaseColor','base'),('Normal','normal'),('Roughness','roughness')]:
            raster(actor,region,channel,out/f'{stem}-{region}-{name}.rgba')
    print('PHOTO_CAST',actor,'vertices',len(vertices),'triangles',len(all_indices)//3,'materials',sorted(used),'parts',source_counts,flush=True)
