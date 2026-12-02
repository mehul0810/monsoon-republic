"""Bake V14 neighbor arm weights; run Blender with the original workbench open."""
import hashlib
import json
import runpy
import struct
from pathlib import Path
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
SOURCE = '106009be56edbf8358895d6bada4192a5320a85f97707e45148677f09f1ad633'
if hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest() != SOURCE:
    raise ValueError('Expected the approved V14 workbench')
body_weights = runpy.run_path(str(ROOT/'Scripts'/'bake-kavya-motion.py'))['body_weights']
for name in ('Idris','Elena','Mahesh'):
    scene = bpy.data.scenes['NPC V14 | '+name]
    bpy.context.window.scene = scene
    scene.frame_set(1)
    body = bpy.data.objects['NPC V14 | '+name+' | Skin']
    for modifier in body.modifiers:
        if modifier.type == 'SUBSURF': modifier.show_render = modifier.show_viewport = False
    asset = json.loads((ROOT/'Assets'/'District'/(name.lower()+'.mesh.json')).read_text())
    vertices = asset['vertices']
    sub = asset['submeshes'][0]
    body_count = max(asset['indices'][sub['indexStart']:sub['indexStart']+sub['indexCount']])+1
    weights = body_weights(scene,body,vertices[:body_count],1150)
    # Use the same reduced-body floor convention as the original exporter.
    graph = bpy.context.evaluated_depsgraph_get()
    source_mesh = bpy.data.meshes.new_from_object(body.evaluated_get(graph),depsgraph=graph,preserve_all_data_layers=True)
    lod = bpy.data.objects.new('Neighbor floor LOD',source_mesh)
    scene.collection.objects.link(lod)
    source_mesh.calc_loop_triangles()
    dec = lod.modifiers.new('Street LOD','DECIMATE')
    dec.ratio = min(1,1150/len(source_mesh.loop_triangles)); dec.use_collapse_triangulate = True
    graph.update()
    floor = min(round((body.matrix_world @ v.co).z,5) for v in lod.evaluated_get(graph).data.vertices)
    bpy.data.objects.remove(lod,do_unlink=True); bpy.data.meshes.remove(source_mesh)
    rig = body.parent
    conv = Matrix.Translation((0,-floor,0)) @ Matrix.Rotation(-3.141592653589793/2,4,'X')
    def pivot(bone): return (conv @ rig.matrix_world @ rig.pose.bones[bone].matrix).translation
    shoulder, elbow = pivot('upper_arm.R'), pivot('forearm.R')
    weighted = [(Vector(v[:3]),dict(row).get('hand.R',0)) for v,row in zip(vertices,weights)]
    total = sum(weight for _,weight in weighted)
    if total < 1: raise ValueError('Missing hand weights for '+name)
    palm = sum((v*weight for v,weight in weighted),Vector()) / total
    payload = bytearray(struct.pack('<4sI',b'GRT1',len(vertices)))
    for p in (shoulder,elbow): payload += struct.pack('<4f',*p,0)
    for row in weights:
        named = dict(row)
        fore = min(1.,named.get('forearm.R',0)+named.get('hand.R',0))
        upper = min(1.,fore+named.get('upper_arm.R',0))
        payload += bytes((round(upper*255),round(fore*255)))
    payload += bytes((len(vertices)-body_count)*2)
    (ROOT/'Assets'/'District'/(name.lower()+'.npc.greet')).write_bytes(payload)
    def smooth(value):
        value = max(0.,min(1.,value))
        return value*value*(3-2*value)
    curl = sum(hand * min(1.,dict(row).get('forearm.R',0)+dict(row).get('hand.R',0)) *
               smooth((palm.y-v[1]-.005)/.065)
               for v,row in zip(vertices,weights) for hand in [dict(row).get('hand.R',0)]) / total
    print('NPC_HAND',name, 'shoulder',tuple(shoulder),'elbow',tuple(elbow),'palm',tuple(palm),'curl',curl,flush=True)
