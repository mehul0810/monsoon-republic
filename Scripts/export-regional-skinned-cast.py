"""Cook the authorized private cast source into bounded, dressed game assets.

Blender --background --factory-startup --disable-autoexec SOURCE.blend --python
Scripts/export-regional-skinned-cast.py -- OUTPUT_DIRECTORY [actor ...]
Source must match the verified owner-supplied digest; never copy source/sidecars.
"""
import base64
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector, kdtree

NAMES = ('root','pelvis','lumbar','chest','neck','head','collar.L','upper_arm.L','forearm.L','hand.L',
         'collar.R','upper_arm.R','forearm.R','hand.R','thigh.L','shin.L','foot.L','toe.L',
         'thigh.R','shin.R','foot.R','toe.R')
ACTORS = {'kavya':'Kavya','idris':'Idris','dev':'Aman','mei':'Avni','amara':'Rhea','ritu':'Mira',
          'elena':'Leena','mahesh':'Neel','lin':'Kabir','bisi':'Arjun','omar':'Zain','sofia':'Tara'}
FEMALE = {'Kavya','Avni','Rhea','Mira','Leena','Tara'}
IDS = {name:i for i,name in enumerate(NAMES)}
CONVERT = Matrix.Rotation(-math.pi / 2,4,'X')
SOURCE_HASH = 'abc47223c594271421a5df083a9ab0f815731be1ce49205f361be7c540885160'
MAX_VERTICES = 3200
MAX_TRIANGLES = 3800
MATERIALS = {0:((1,1,1),1),1:((1,1,1),1),2:((.043,.025,.018),.68),
             3:((.055,.17,.15),.8),4:((.06,.075,.095),.86),5:((.04,.032,.027),.55),
             6:((.72,.65,.56),.42),7:((.09,.045,.022),.5),8:((.008,.006,.005),.34),
             9:((.042,.038,.035),.7)}
MODES = {'hair':2,'shirt':3,'trousers':4,'shoes':5,'sclera':6,'iris':7,'pupil':8,'seam':9}

def compact(obj):
    return json.dumps(obj, separators=(',',':'), allow_nan=False).encode()

def number(x):
    return round(float(x),6)

def normalized(pairs):
    pairs = sorted([(int(j),float(w)) for j,w in pairs if w > 0], key=lambda row:(-row[1],row[0]))[:4]
    if not pairs: raise ValueError('Unweighted vertex')
    total = sum(w for _,w in pairs)
    weights = [number(w/total) for _,w in pairs]
    weights[0] = number(1-sum(weights[1:]))
    return {'joints':[j for j,_ in pairs]+[0]*(4-len(pairs)),
            'weights':weights+[0]*(4-len(pairs))}

def group_weights(obj,vertex):
    return [(IDS[obj.vertex_groups[g.group].name],g.weight) for g in vertex.groups
            if g.group < len(obj.vertex_groups) and obj.vertex_groups[g.group].name in IDS]

def evaluated_mesh(obj):
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    return evaluated, evaluated.to_mesh(preserve_all_data_layers=True,
                                         depsgraph=bpy.context.evaluated_depsgraph_get())

def reduced_mesh(scene,obj,target):
    evaluated,mesh = evaluated_mesh(obj)
    copy = mesh.copy()
    evaluated.to_mesh_clear()
    temp = bpy.data.objects.new('cast export reduction', copy)
    scene.collection.objects.link(temp)
    temp.matrix_world = obj.matrix_world.copy()
    temp.modifiers.new('bounded reduction','DECIMATE').ratio = min(1,target/max(1,len(copy.polygons)*2))
    bpy.context.view_layer.update()
    return temp, *evaluated_mesh(temp)

def merge_tiny_skin_faces(mesh):
    # AEGIS rejects sub-5mm² triangles. Collapse short internal edges first so
    # tiny facial tessellation becomes valid larger faces rather than holes.
    # Keep garment/skin boundaries fixed; wardrobe overlap covers these seams.
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.triangulate(bm,faces=list(bm.faces))
    for _ in range(8):
        small=[f for f in bm.faces if f.calc_area()<=.0000051]
        if not small: break
        edges=[]; touched=set()
        for f in sorted(small,key=lambda f:f.calc_area()):
            for e in sorted(f.edges,key=lambda e:e.calc_length()):
                if not e.is_manifold or any(v.is_boundary or v in touched for v in e.verts):
                    continue
                if len({face.material_index for face in e.link_faces})!=1: continue
                edges.append(e); touched.update(e.verts); break
        if not edges: break
        bmesh.ops.collapse(bm,edges=edges,uvs=True)
        ngons=[f for f in bm.faces if len(f.verts)>3]
        if ngons: bmesh.ops.triangulate(bm,faces=ngons)
    bm.normal_update()
    bm.to_mesh(mesh); bm.free()
    mesh.update()

def skin_point(p, origin):
    return CONVERT @ (p-origin)

def material_row(i,values):
    color, roughness = values
    return {'id':i,'linearColor':[number(v) for v in color],
            'metallicRoughness':{'metallic':0,'roughness':number(roughness)}}

def write_actor(actor, source, out, wardrobe):
    scene = bpy.data.scenes['00 | Original Kavya and Idris'] if source in ('Kavya','Idris') else next(
        s for s in bpy.data.scenes if s.name.endswith(' | '+source))
    bpy.context.window.scene = scene
    rig = scene.objects[source+' | fitted study skeleton']
    body = scene.objects[source+' | continuous body surface']
    scene.frame_set(1)
    rig.data.pose_position = 'REST'
    for m in body.modifiers:
        if m.type in ('ARMATURE','MULTIRES','SUBSURF'): m.show_viewport = False
    bpy.context.view_layer.update()
    origin = rig.matrix_world.translation.copy()
    bones = rig.data.bones
    assert set(NAMES) == set(b.name for b in bones)
    positions = {n:skin_point(rig.matrix_world @ bones[n].head_local,origin) for n in NAMES}
    garments = list(wardrobe.build_garments(actor,body,rig,scene))
    if not {'shirt','trousers','shoes'}.issubset({mode for _,mode in garments}):
        raise ValueError('Incomplete wardrobe for '+actor)
    bpy.context.view_layer.update()
    body_eval,body_mesh = evaluated_mesh(body)
    lookup = kdtree.KDTree(len(body_mesh.vertices))
    body_weights=[]
    for v in body_mesh.vertices:
        lookup.insert(body.matrix_world @ v.co,v.index)
        body_weights.append(normalized(group_weights(body,v)))
    lookup.balance()
    triangles=[]
    materials=dict(MATERIALS)
    for label,mid in [('fitted scalp density',2),('L sclera',6),('L iris',7),('L pupil',8)]:
        obj=scene.objects[source+' | '+label]
        mat=obj.data.materials[0]
        node=next((n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED'),None) if mat.node_tree else None
        if node:
            materials[mid]=(tuple(node.inputs['Base Color'].default_value[:3]),node.inputs['Roughness'].default_value)

    def collect(obj,mesh,mode,weight_obj=None):
        mesh.calc_loop_triangles()
        normal_matrix=obj.matrix_world.to_3x3().inverted().transposed()
        for tri in mesh.loop_triangles:
            poly=mesh.polygons[tri.polygon_index]
            points=[skin_point(obj.matrix_world @ mesh.vertices[i].co,origin) for i in tri.vertices]
            if mode in ('body','exposed'):
                if mode=='body' and not wardrobe.body_visible(poly,points,actor): continue
                mid=1 if poly.material_index==1 else 0
                uv_layer=mesh.uv_layers.get('MR_Head_8K' if mid==1 else 'MR_Body_4K')
                if uv_layer is None: raise ValueError('Missing authored skin UV')
            else:
                mid=MODES[mode]; uv_layer=mesh.uv_layers.active
            if (points[1]-points[0]).cross(points[2]-points[0]).length <= .0000101: continue
            rows=[]
            for p,vi,li in zip(points,tri.vertices,tri.loops):
                v=mesh.vertices[vi]
                n=(CONVERT.to_3x3() @ (normal_matrix @ mesh.corner_normals[li].vector)).normalized()
                if uv_layer:
                    uv=uv_layer.data[li].uv
                    uv=(min(1,max(0,uv.x)),min(1,max(0,uv.y)))
                else: uv=(0,0)
                if mode=='body': weights=body_weights[vi]
                elif mode=='exposed':
                    _,nearest,_=lookup.find(obj.matrix_world @ v.co)
                    weights=body_weights[nearest]
                elif mode in ('hair','sclera','iris','pupil'):
                    weights=normalized([(IDS['head'],1)])
                else:
                    pairs=group_weights(weight_obj or obj,v)
                    if pairs: weights=normalized(pairs)
                    else:
                        _,nearest,_=lookup.find(obj.matrix_world @ v.co)
                        weights=body_weights[nearest]
                rows.append(([number(x) for x in (*p,*n,*uv)],weights))
            triangles.append((mid,rows))

    # Keep the mask on the original polygons so wardrobe and exposed skin share
    # the same coverage decisions. Reduce only the resulting visible surface.
    retained=set()
    body_mesh.calc_loop_triangles()
    for t in body_mesh.loop_triangles:
        poly=body_mesh.polygons[t.polygon_index]
        points=[skin_point(body.matrix_world @ body_mesh.vertices[i].co,origin) for i in t.vertices]
        if wardrobe.body_visible(poly,points,actor): retained.add(t.polygon_index)
    skin_mesh=body_mesh.copy()
    bm=bmesh.new()
    bm.from_mesh(skin_mesh)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm,geom=[f for f in bm.faces if f.index not in retained],context='FACES')
    bm.verts.index_update()
    mask_border={v.index for v in bm.verts if v.is_boundary}
    protected=mask_border | {e.other_vert(v).index for v in bm.verts if v.index in mask_border for e in v.link_edges}
    bm.to_mesh(skin_mesh); bm.free()
    skin_obj=bpy.data.objects.new('cast exposed skin',skin_mesh)
    scene.collection.objects.link(skin_obj)
    skin_obj.matrix_world=body.matrix_world.copy()
    dec=skin_obj.modifiers.new('reduce exposed skin','DECIMATE')
    dec.ratio=.52
    # Preserve the skin edge and its one-ring so the garment return shares
    # the same positions and deformation weights after reduction.
    interior=skin_obj.vertex_groups.new(name='exposed interior')
    interior_indices=[v.index for v in skin_mesh.vertices if v.index not in protected]
    if interior_indices: interior.add(interior_indices,1.,'REPLACE')
    dec.vertex_group=interior.name
    dec.vertex_group_factor=1000
    bpy.context.view_layer.update()
    skin_eval,skin_reduced=evaluated_mesh(skin_obj)
    merge_tiny_skin_faces(skin_reduced)
    collect(skin_obj,skin_reduced,'exposed')
    skin_eval.to_mesh_clear()
    bpy.data.objects.remove(skin_obj,do_unlink=True)
    bpy.data.meshes.remove(skin_mesh)
    for obj,mode in garments:
        if mode not in MODES: raise ValueError('Unknown garment mode '+mode)
        mid=MODES[mode]
        materials[mid]=(tuple(obj.get('wardrobe_color',materials[mid][0])),obj.get('wardrobe_roughness',materials[mid][1]))
        ev,mesh=evaluated_mesh(obj)
        collect(obj,mesh,mode)
        ev.to_mesh_clear()
    attachments=[(scene.objects[source+' | fitted scalp density'],'hair',650)]
    for side in ('L','R'):
        for mode in ('sclera','iris','pupil'):
            attachments.append((scene.objects[source+' | '+side+' '+mode],mode,{'sclera':80,'iris':30,'pupil':8}[mode]))
    for obj,mode,target in attachments:
        temp,ev,mesh=reduced_mesh(scene,obj,target)
        if mode=='hair': merge_tiny_skin_faces(mesh)
        collect(temp,mesh,mode)
        ev.to_mesh_clear()
        copy=temp.data
        bpy.data.objects.remove(temp,do_unlink=True)
        bpy.data.meshes.remove(copy)
    # Use the authored groom rather than inventing a generic hair cap. Bounded
    # opaque strips retain strand direction without evaluating thousands of curves.
    head=positions['head']
    labels=[('side-parted swept hair' if source in FEMALE else 'short wavy hair',120,.0025),
            ('Reference eyebrow groom',22,.0022)]
    if source in FEMALE:
        labels.extend([('over-shoulder braid detail',32,.0035)])
        braid=scene.objects.get(source+' | braid interwoven core')
        if braid:
            temp,ev,mesh=reduced_mesh(scene,braid,240)
            merge_tiny_skin_faces(mesh)
            collect(temp,mesh,'hair')
            ev.to_mesh_clear(); copy=temp.data
            bpy.data.objects.remove(temp,do_unlink=True); bpy.data.meshes.remove(copy)
    else: labels.append(('short reference stubble',12,.0025))
    hair_weights=normalized([(IDS['head'],1)])
    for label,count,width in labels:
        obj=scene.objects.get(source+' | '+label)
        if not obj or obj.type!='CURVE': continue
        splines=obj.data.splines
        for i in range(min(count,len(splines))):
            spline=splines[i*len(splines)//min(count,len(splines))]
            if len(spline.points)<3: continue
            pts=[skin_point(obj.matrix_world @ spline.points[j].co.xyz,origin)
                 for j in (0,len(spline.points)//2,len(spline.points)-1)]
            for a,b in zip(pts,pts[1:]):
                tangent=b-a
                outward=(a+b)*.5-head
                across=tangent.cross(outward)
                if across.length<1e-7: continue
                across.normalize(); across*=width
                n=tangent.cross(across).normalized()
                points=[a-across,a+across,b+across,b-across]
                if n.dot(outward)<0:
                    n=-n; faces=((0,1,2),(0,2,3))
                else: faces=((0,2,1),(0,3,2))
                for f in faces:
                    p,q,r=(points[j] for j in f)
                    if (q-p).cross(r-p).length<=.0000101: continue
                    triangles.append((2,[([number(x) for x in (*points[j],*n,float(j in (1,2)),0)],
                                          hair_weights) for j in f]))
    body_eval.to_mesh_clear()
    floor=min(row[0][1] for _,tri in triangles for row in tri)
    positions={n:p-Vector((0,floor,0)) for n,p in positions.items()}
    joints=[]
    for n in NAMES:
        parent=bones[n].parent
        p=positions[n]-(positions[parent.name] if parent else Vector())
        # World-aligned rest axes use fitted joint centres, not Blender-specific
        # bone roll. Game-applied local rotations use this canonical convention.
        j={'id':IDS[n],'rest':[number(x) for x in p]+[0,0,0,1,1,1,1]}
        if parent:
            j['parent']=IDS[parent.name]
            assert j['parent'] < j['id']
        joints.append(j)
    root=joints[0]['rest']
    clip={'duration':1,'tracks':[{'joint':0,'keys':[{'time':0,'local':root},{'time':1,'local':root}]}]}
    materials_used={mid for mid,_ in triangles}
    if not {0,1,2,3,4,5,6,7,8}.issubset(materials_used):
        raise ValueError(f'Missing required geometry: {actor}: {materials_used}')
    parts=[]
    skin_spec=importlib.util.spec_from_file_location('regional_skin_binding',Path(__file__).with_name('regional-skin-binding.py'))
    skin_binding=importlib.util.module_from_spec(skin_spec)
    skin_spec.loader.exec_module(skin_binding)
    centres=skin_binding.global_joint_centres(joints)
    vertices=[]; influences=[]; indices={}; keys={}
    def flush():
        if not vertices: return
        flat=[]; subs=[]
        for mid,values in sorted(indices.items()):
            subs.append({'indexStart':len(flat),'indexCount':len(values),'material':mid})
            flat.extend(values)
        if not flat:
            raise ValueError('Empty mesh chunk')
        remap={old:new for new,old in enumerate(sorted(set(flat)))}
        used=sorted(remap)
        packed_vertices=[vertices[i] for i in used]
        packed_influences=[skin_binding.corrected_distal_weights(vertices[i],influences[i],centres) for i in used]
        flat=[remap[i] for i in flat]
        mesh=compact({'version':5,'vertices':packed_vertices,'indices':flat,
                      'materials':[material_row(i,materials[i]) for i in sorted(indices)],
                      'submeshes':subs})
        if len(mesh)>768*1024: raise ValueError('Mesh byte budget exceeded')
        pack=compact({'version':1,'skeletonID':12001+list(ACTORS).index(actor),
                      'mesh':base64.b64encode(mesh).decode(),'joints':joints,'influences':packed_influences,'clip':clip})
        assert len(pack)<=2*1024*1024
        name=f'{actor}-{len(parts):03}.rig.json'
        (out/name).write_bytes(pack+b'\n')
        parts.append(name)
        print('PART',actor,name,len(vertices),len(flat)//3,len(pack),flush=True)
        keys.clear(); vertices.clear(); influences.clear(); indices.clear()
    tri_count=0
    for mid,tri in sorted(triangles,key=lambda row:row[0]):
        if len(vertices)+3>MAX_VERTICES or tri_count==MAX_TRIANGLES:
            flush(); tri_count=0
        face=[]
        for row,w in tri:
            row[1]=number(row[1]-floor)
            key=tuple(row)+tuple(w['joints'])+tuple(w['weights'])
            if key not in keys:
                keys[key]=len(vertices); vertices.append(row); influences.append(w)
            face.append(keys[key])
        if len(set(face))==3:
            a,b,c=(Vector(vertices[i][:3]) for i in face)
            if (b-a).cross(c-a).length>.0000101:
                indices.setdefault(mid,[]).extend(face); tri_count+=1
    flush()
    print('ACTOR',actor,source,len(parts),'triangles',len(triangles),'floor',floor,flush=True)
    return {'parts':parts,'skin':'kavya-photo' if source in FEMALE else 'idris-photo'}

def verify_actor(out, actor, entry):
    # Validate the actual serialized bytes, including chunk boundaries, rather
    # than only the exporter’s in-memory working state.
    used=set(); vertex_count=tri_count=0; minimum_y=math.inf
    skeleton=None
    for name in entry['parts']:
        raw=(out/name).read_bytes()
        assert len(raw)<=2*1024*1024
        pack=json.loads(raw)
        assert pack['version']==1
        mesh_bytes=base64.b64decode(pack['mesh'],validate=True)
        assert len(mesh_bytes)<=768*1024
        mesh=json.loads(mesh_bytes)
        rows,idx=mesh['vertices'],mesh['indices']
        assert mesh['version']==5 and 3<=len(rows)<=4096 and len(idx)%3==0
        assert 1<=len(idx)//3<=4096 and max(idx)<len(rows) and min(idx)>=0
        assert len(pack['influences'])==len(rows)
        assert [j['id'] for j in pack['joints']]==list(range(22))
        assert all(j.get('parent',-1)<j['id'] for j in pack['joints'])
        current=(pack['skeletonID'],pack['joints'])
        if skeleton is not None: assert current==skeleton
        skeleton=current
        for v,w in zip(rows,pack['influences']):
            assert len(v)==8 and all(math.isfinite(x) for x in v)
            assert .98<=sum(x*x for x in v[3:6])<=1.02
            assert all(0<=x<=1 for x in v[6:8])
            assert all(0<=j<22 for j in w['joints']) and len(w['weights'])==4
            assert all(0<=x<=1 for x in w['weights']) and abs(sum(w['weights'])-1)<.00001
            minimum_y=min(minimum_y,v[1])
        for i in range(0,len(idx),3):
            a,b,c=(Vector(rows[j][:3]) for j in idx[i:i+3])
            assert (b-a).cross(c-a).length>.00001
        offset=0
        for sub in mesh['submeshes']:
            assert sub['indexStart']==offset and sub['indexCount']%3==0
            if sub['material']==0:
                # No exposed torso / leg core. The hands and neck remain skin;
                # trousers and shoes cover the legs. This is a static mask
                # check, not a claim that animation can never clip cloth.
                for i in range(offset,offset+sub['indexCount'],3):
                    centre=sum((Vector(rows[j][:3]) for j in idx[i:i+3]),Vector())/3
                    assert not (abs(centre.x)<.14 and .20<centre.y<1.15)
            elif sub['material']==4:
                # Distal hands are below the waist in the A-pose, but must
                # never become a trouser surface or a flared wrist seam.
                for i in set(idx[offset:offset+sub['indexCount']]):
                    w=pack['influences'][i]
                    assert sum(v for j,v in zip(w['joints'],w['weights']) if 6<=j<=13)<.50
            offset+=sub['indexCount']; used.add(sub['material'])
        assert offset==len(idx)
        vertex_count+=len(rows); tri_count+=len(idx)//3
    assert {0,1,2,3,4,5,6,7,8}.issubset(used)
    assert minimum_y>=-.00001 and minimum_y<=.001
    assert vertex_count<=64000
    print('VERIFIED',actor,'vertices',vertex_count,'triangles',tri_count,'parts',len(entry['parts']),flush=True)

def main():
    args=sys.argv[sys.argv.index('--')+1:]
    out=Path(args[0]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    actors=args[1:] or list(ACTORS)
    with Path(bpy.data.filepath).open('rb') as f:
        if hashlib.file_digest(f,'sha256').hexdigest()!=SOURCE_HASH: raise ValueError('Unapproved source')
    spec=importlib.util.spec_from_file_location('regional_wardrobe',Path(__file__).with_name('regional-wardrobe.py'))
    wardrobe=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(wardrobe)
    manifest_path=out/'manifest.json'
    manifest=json.loads(manifest_path.read_bytes()) if manifest_path.exists() else {'version':1,'actors':{}}
    for actor in actors:
        entry=write_actor(actor,ACTORS[actor],out,wardrobe)
        verify_actor(out,actor,entry)
        manifest['actors'][actor]=entry
        manifest_path.write_bytes(compact(manifest)+b'\n')
    if hasattr(wardrobe,'write_fabric_maps'): wardrobe.write_fabric_maps(out.parent)
    print('CAST EXPORT COMPLETE',len(manifest['actors']),flush=True)
if __name__=='__main__':
    main()
