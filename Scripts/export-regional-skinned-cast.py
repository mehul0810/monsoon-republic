"""Cook the authorized private cast source into bounded, dressed game assets.

Blender --background --factory-startup --disable-autoexec SOURCE.blend --python
Scripts/export-regional-skinned-cast.py -- OUTPUT_DIRECTORY [actor ...]
Source must match the verified owner-supplied digest; never copy source/sidecars.
For the isolated hero experiment, supply kavya --hero-fine-detail --anatomy-base /path/to/verified/CC0.blend.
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
from mathutils.bvhtree import BVHTree

NAMES = ('root','pelvis','lumbar','chest','neck','head','collar.L','upper_arm.L','forearm.L','hand.L',
         'collar.R','upper_arm.R','forearm.R','hand.R','thigh.L','shin.L','foot.L','toe.L',
         'thigh.R','shin.R','foot.R','toe.R')
ACTORS = {'kavya':'Kavya','idris':'Idris','dev':'Aman','mei':'Avni','amara':'Rhea','ritu':'Mira',
          'elena':'Leena','mahesh':'Neel','lin':'Kabir','bisi':'Arjun','omar':'Zain','sofia':'Tara'}
FEMALE = {'Kavya','Avni','Rhea','Mira','Leena','Tara'}
IDS = {name:i for i,name in enumerate(NAMES)}
DIGITS = ('thumb','index','middle','ring','little')
DIGIT_NAMES = tuple(f'{digit}.{part}{side}' for side in ('.L','.R')
                    for digit in DIGITS for part in range(1,4))
DIGIT_IDS = {name:len(NAMES)+i for i,name in enumerate(DIGIT_NAMES)}
RUNTIME_JOINT_COUNT = len(NAMES)+len(DIGIT_NAMES)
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

def admissible_triangle(points, fine_detail=False):
    a,b,c=points
    u=b-a;v=c-a;w=c-b
    if not fine_detail:
        return u.cross(v).length>.0000101
    edge2=max(u.length_squared,v.length_squared,w.length_squared)
    area2=u.cross(v).length_squared
    return edge2>=1e-10 and area2>edge2*edge2*1e-12


def write_actor(actor, source, out, wardrobe, fine_detail=False, anatomy_base=None):
    scene = bpy.data.scenes['00 | Original Kavya and Idris'] if source in ('Kavya','Idris') else next(
        s for s in bpy.data.scenes if s.name.endswith(' | '+source))
    bpy.context.window.scene = scene
    rig = scene.objects[source+' | fitted study skeleton']
    body = scene.objects[source+' | continuous body surface']
    if fine_detail and actor=='kavya':
        spec=importlib.util.spec_from_file_location('hero_base_fit',Path(__file__).with_name('kavya-neutral-anatomy.py'))
        hero_base_fit=importlib.util.module_from_spec(spec);spec.loader.exec_module(hero_base_fit)
        hero_base_fit.fit_kavya(body,scene,anatomy_base)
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
    anatomy_spec=importlib.util.spec_from_file_location('regional_hand_anatomy',Path(__file__).with_name('regional-hand-anatomy.py'))
    anatomy=importlib.util.module_from_spec(anatomy_spec);anatomy_spec.loader.exec_module(anatomy)
    hand_points=[skin_point(body.matrix_world@v.co,origin) for v in body_mesh.vertices]
    hand_edges=[tuple(edge.vertices) for edge in body_mesh.edges]
    hand_rigs={}
    digit_centres={}
    for side,sign in (('.L',1),('.R',-1)):
        wrist=positions['hand'+side];elbow=positions['forearm'+side]
        axis=(wrist-elbow).normalized()
        cross=axis.cross(Vector((0,0,1))).normalized()
        normal=cross.cross(axis).normalized()
        rows=[]
        for i,p in enumerate(hand_points):
            d=p-wrist;a=d.dot(axis);x=d.dot(cross);z=d.dot(normal)
            if sign*p.x>0 and abs(p.x)>abs(wrist.x)*.73 and -.035<=a<.33 and abs(x)<.14 and abs(z)<.19:
                rows.append([i,a,x,z])
        ids={row[0] for row in rows}
        edges=[(a,b) for a,b in hand_edges if a in ids and b in ids]
        landmarks=anatomy.fit_hand_landmarks(rows,edges)
        # Store canonical actor-space centers. The existing parent/child
        # bind rotations remain world-aligned, matching the cooked rig.
        for digit in DIGITS:
            for part,p in enumerate(landmarks[digit][:3],1):
                digit_centres[f'{digit}.{part}{side}']=wrist+axis*p[0]+cross*p[1]+normal*p[2]
        hand_rigs[side]=(wrist,axis,cross,normal,landmarks)
    def anatomical_hand_weights(p,weights):
        side='.L' if p.x>=0 else '.R'
        wrist,axis,cross,normal,landmarks=hand_rigs[side]
        d=p-wrist;a=d.dot(axis);x=d.dot(cross);z=d.dot(normal)
        if abs(p.x)<abs(wrist.x)*.73 or not (-.035<=a<.33 and abs(x)<.14 and abs(z)<.19):
            return weights
        weighted=anatomy.finger_influence((a,x,z),landmarks)
        if not any(name!='palm' for name in weighted): return weights
        return normalized([(IDS['hand'+side] if name=='palm' else DIGIT_IDS[name+side],value)
                           for name,value in weighted.items()])
    triangles=[]
    materials=dict(MATERIALS)
    for label,mid in [('fitted scalp density',2),('L sclera',6),('L iris',7),('L pupil',8)]:
        obj=scene.objects[source+' | '+label]
        mat=obj.data.materials[0]
        node=next((n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED'),None) if mat.node_tree else None
        if node:
            materials[mid]=(tuple(node.inputs['Base Color'].default_value[:3]),node.inputs['Roughness'].default_value)

    def collect(obj,mesh,mode,weight_obj=None,iris_projection=None):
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
            if not admissible_triangle(points,fine_detail): continue
            rows=[]
            for p,vi,li in zip(points,tri.vertices,tri.loops):
                v=mesh.vertices[vi]
                n=(CONVERT.to_3x3() @ (normal_matrix @ mesh.corner_normals[li].vector)).normalized()
                if iris_projection is not None:
                    centre,right,up,radius=iris_projection
                    delta=p-centre
                    uv=(min(1,max(0,.5+delta.dot(right)/(2*radius))),
                        min(1,max(0,.5+delta.dot(up)/(2*radius))))
                elif uv_layer:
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
                if mode in ('body','exposed') and mid==0:
                    weights=anatomical_hand_weights(p,weights)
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
    # Hero-only prototype preserves the authored skin topology, including
    # all eye/lip creases and small eyelid faces.
    dec.ratio=1.0 if fine_detail else .78
    # Preserve the skin edge and its one-ring so the garment return shares
    # the same positions and deformation weights after reduction.
    interior=skin_obj.vertex_groups.new(name='exposed interior')
    interior_indices=[v.index for v in skin_mesh.vertices if v.index not in protected]
    if interior_indices: interior.add(interior_indices,1.,'REPLACE')
    dec.vertex_group=interior.name
    dec.vertex_group_factor=1000
    bpy.context.view_layer.update()
    skin_eval,skin_reduced=evaluated_mesh(skin_obj)
    if not fine_detail: merge_tiny_skin_faces(skin_reduced)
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
    attachments=[(scene.objects[source+' | fitted scalp density'],'hair',100_000 if fine_detail else 900)]
    for side in ('L','R'):
        attachments.append((scene.objects[source+' | '+side+' sclera'],'sclera',100_000 if fine_detail else 80))
    # Use the actual fitted eyeball positions but a bounded iris disk with
    # a continuous radial pupil/iris texture. The previous tiny independent
    # pupil triangles were rejected by the engine's minimum-area contract,
    # leaving conspicuous white or anatomically empty eyes.
    def eye_points(label,mode):
        obj=scene.objects[source+' | '+label+' '+mode]
        return [skin_point(obj.matrix_world@v.co,origin) for v in obj.data.vertices]
    for label in ('L','R'):
        iris=eye_points(label,'iris');sclera=eye_points(label,'sclera')
        centre=sum(iris,Vector())/len(iris)
        ball=sum(sclera,Vector())/len(sclera)
        axis=(centre-ball).normalized()
        if axis.length<.5:axis=Vector((0,0,1))
        right=Vector((0,1,0)).cross(axis).normalized()
        up=axis.cross(right).normalized()
        if right.length<.5 or up.length<.5:raise ValueError('Invalid eye orientation')
        delta=[p-centre for p in iris]
        radius=max(.0048,min(.0072,max((d-axis*d.dot(axis)).length for d in delta)))
        if fine_detail:
            # Retain the full fitted curved iris source with radial pupil/iris UV.
            # The original pupil feature is represented by the existing texture.
            obj=scene.objects[source+' | '+label+' iris']
            ev,mesh=evaluated_mesh(obj)
            collect(obj,mesh,'iris',iris_projection=(centre,right,up,radius))
            ev.to_mesh_clear()
            continue
        centre+=axis*(max(d.dot(axis) for d in delta)+.00015)
        weights=normalized([(IDS['head'],1)])
        def point(angle):
            x=math.cos(angle);y=math.sin(angle)
            p=centre+(right*x+up*y)*radius
            return ([number(v) for v in (*p,*axis,(x+1)/2,(y+1)/2)],weights)
        core=([number(v) for v in (*centre,*axis,.5,.5)],weights)
        for i in range(8):
            a,b=point(i*math.tau/8),point((i+1)*math.tau/8)
            triangles.append((7,[core,a,b]))
    materials[7]=((1,1,1),.28)
    for obj,mode,target in attachments:
        temp,ev,mesh=reduced_mesh(scene,obj,target)
        if mode=='hair' and not fine_detail: merge_tiny_skin_faces(mesh)
        collect(temp,mesh,mode)
        ev.to_mesh_clear()
        copy=temp.data
        bpy.data.objects.remove(temp,do_unlink=True)
        bpy.data.meshes.remove(copy)
    # Use the authored groom rather than inventing a generic hair cap. Bounded
    # opaque strips retain strand direction without evaluating thousands of curves.
    head=positions['head']
    labels=[('side-parted swept hair' if source in FEMALE else 'short wavy hair',
             1100 if fine_detail else 200,.00042 if fine_detail else .0021)]
    if source in FEMALE:
        labels.extend([('over-shoulder braid detail',160 if fine_detail else 32,.00065 if fine_detail else .0035)])
        braid=scene.objects.get(source+' | braid interwoven core')
        if braid:
            temp,ev,mesh=reduced_mesh(scene,braid,1600 if fine_detail else 240)
            if not fine_detail: merge_tiny_skin_faces(mesh)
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
            samples=min(4,len(spline.points))
            pts=[skin_point(obj.matrix_world @ spline.points[j*(len(spline.points)-1)//(samples-1)].co.xyz,origin)
                 for j in range(samples)]
            for segment,(a,b) in enumerate(zip(pts,pts[1:])):
                tangent=b-a
                outward=(a+b)*.5-head
                across=tangent.cross(outward)
                if across.length<1e-7: continue
                across.normalize()
                # Taper the tip without turning each selected group into a
                # uniform-width polygon. Keep the authored directional flow.
                across*=width*(1.-.32*segment/max(1,len(pts)-2))
                n=tangent.cross(across).normalized()
                points=[a-across,a+across,b+across,b-across]
                if n.dot(outward)<0:
                    n=-n; faces=((0,1,2),(0,2,3))
                else: faces=((0,2,1),(0,3,2))
                for f in faces:
                    p,q,r=(points[j] for j in f)
                    if not admissible_triangle((p,q,r),fine_detail): continue
                    triangles.append((2,[([number(x) for x in (*points[j],*n,float(j in (1,2)),min(.18,.18*(segment+float(j>=2))/max(1,len(pts)-1)))],
                                          hair_weights) for j in f]))
    # The supplied brow groom contains hundreds of proper fine fibres, but
    # almost all individual faces are below the runtime mesh area contract.
    # Fit two tapered brow envelopes to the *actual* rest skin surface using
    # the authored groom's x/y span. This retains readable natural brow shapes
    # and material flow instead of discarding them at import.
    brow=scene.objects.get(source+' | Reference eyebrow groom')
    if fine_detail and brow and brow.type=='CURVE':
        surface=BVHTree.FromPolygons(hand_points,[tuple(poly.vertices) for poly in body_mesh.polygons])
        materials[8]=((.012,.006,.0035),.74)
        def ribbon(points,width,material=8):
            # Thin tapered strands following the real surface, rather than a flat brow slab.
            for k,(a,b) in enumerate(zip(points,points[1:])):
                d=b-a
                if d.length<.00003:continue
                tangent=d.normalized()
                cross=tangent.cross(Vector((0,0,1)))
                if cross.length<.01:continue
                cross.normalize()
                w=width*(1.-.70*k/max(1,len(points)-2))
                corners=(a-cross*w,a+cross*w,b+cross*w*.70,b-cross*w*.70)
                normal=Vector((0,0,1))
                for ids in ((0,2,1),(0,3,2)):
                    tri=[corners[i] for i in ids]
                    if not admissible_triangle(tri,True):continue
                    triangles.append((material,[([number(t) for t in (*q,*normal,float(i in (1,2)),float(i>=2))],hair_weights) for i,q in enumerate(tri)]))
        fibres=0
        for side in (-1,1):
            guides=[sp for sp in brow.data.splines if side*skin_point(brow.matrix_world@sp.points[0].co.xyz,origin).x>0]
            for sp in guides[::max(1,len(guides)//200)]:
                points=[]
                for k,p in enumerate(sp.points):
                    q=skin_point(brow.matrix_world@p.co.xyz,origin)
                    hit,normal,_,_=surface.ray_cast(Vector((q.x,q.y,.25)),Vector((0,0,-1)),.20)
                    if hit is None or normal.z<.12:break
                    points.append(hit+normal*(.00024+.00032*k/max(1,len(sp.points)-1)))
                if len(points)==len(sp.points):
                    ribbon(points,.00013);fibres+=1
        # Place lashes at the first actual lid surface in front of the fitted
        # eyeball. Sample each side independently; invalid rays simply skip.
        lashes=0
        for label in ('L','R'):
            eyeball=scene.objects[source+' | '+label+' sclera']
            center=skin_point(eyeball.matrix_world.translation,origin)
            radius=.0114
            for side in (-1,1):
                for j in range(21):
                    dx=-.009+.018*j/20
                    edge=None
                    for k in range(1,24):
                        dy=side*k*.00045
                        if dx*dx+dy*dy>=radius*radius:break
                        front=center.z+math.sqrt(radius*radius-dx*dx-dy*dy)
                        hit,normal,_,_=surface.ray_cast(Vector((center.x+dx,center.y+dy,.25)),Vector((0,0,-1)),.20)
                        if hit is not None and normal.z>.12 and hit.z>=front-.0004:
                            edge=hit+normal*.00022;break
                    if edge is None:continue
                    length=(.0034 if side==1 else .0019)*(0.55+.45*math.sin(math.pi*j/20))
                    direction=Vector((dx*.13,side*length*.54,length*.65))
                    ribbon([edge,edge+direction*.52,edge+direction+Vector((0,side*length*.22,0))],.00010)
                    lashes+=1
        if fibres<100 or lashes<20:raise ValueError(f'Incomplete hero brow/lash fit: {fibres}/{lashes}')
        print('HERO_GROOM',fibres,lashes,flush=True)
    elif brow and brow.type=='CURVE':
        surface=BVHTree.FromPolygons(hand_points,[tuple(poly.vertices) for poly in body_mesh.polygons])
        all_brow=[skin_point(brow.matrix_world @ point.co.xyz,origin)
                  for spline in brow.data.splines for point in spline.points]
        # Slot 8 was the legacy untextured pupil; articulated packs use a
        # radial iris/pupil texture on slot 7. A separate matte brow color
        # avoids treating very fine brows as glossy scalp hair.
        materials[8]=((.095,.058,.039),.83)
        for side in (-1,1):
            samples=[v for v in all_brow if side*v.x>0]
            if len(samples)<30:raise ValueError("Missing fitted eyebrow")
            span=sorted(side*v.x for v in samples)
            lo,hi=span[int(.05*len(span))],span[int(.96*len(span))]
            rows=[]
            for i in range(7):
                u=i/6
                x=lo+(hi-lo)*u
                near=sorted(samples,key=lambda p:abs(side*p.x-x))[:max(12,len(samples)//14)]
                yy=sorted(v.y for v in near)
                mid=(yy[int(.25*len(yy))]+yy[int(.75*len(yy))])*.5
                half=max(.0018,min(.0034,(yy[int(.82*len(yy))]-yy[int(.18*len(yy))])*.5))
                if i in (0,6):half*=.63
                row=[]
                for j in (-1,1):
                    y=mid+j*half
                    z=max(v.z for v in near)+.02
                    point,normal,_,_=surface.ray_cast(Vector((side*x,y,z)),Vector((0,0,-1)),.055)
                    if point is None or normal.z<.12:raise ValueError("Brow cannot fit anterior skin")
                    point+=normal*.0014
                    row.append(([number(v) for v in (*point,*normal,u,0.)],hair_weights))
                rows.append(row)
            for left,right in zip(rows,rows[1:]):
                for tri in ((left[0],right[0],right[1]),(left[0],right[1],left[1])):
                    a,b,c=(Vector(row[0][:3]) for row in tri)
                    cross=(b-a).cross(c-a)
                    if cross.length<=.0000101:continue
                    if cross.z<0:tri=tuple(reversed(tri))
                    triangles.append((8,list(tri)))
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
    digit_centres={n:p-Vector((0,floor,0)) for n,p in digit_centres.items()}
    for name in DIGIT_NAMES:
        digit,part_side=name.split('.',1)
        part=int(part_side[0]);side=part_side[1:]
        parent='hand'+side if part==1 else f'{digit}.{part-1}{side}'
        parent_id=IDS[parent] if part==1 else DIGIT_IDS[parent]
        parent_pos=positions[parent] if part==1 else digit_centres[parent]
        base=digit_centres[name]-parent_pos
        joints.append({'id':DIGIT_IDS[name],'parent':parent_id,
                       'rest':[number(x) for x in base]+[0,0,0,1,1,1,1]})
    assert len(joints)==RUNTIME_JOINT_COUNT
    root=joints[0]['rest']
    clip={'duration':1,'tracks':[{'joint':0,'keys':[{'time':0,'local':root},{'time':1,'local':root}]}]}
    materials_used={mid for mid,_ in triangles}
    if not {0,1,2,3,4,5,6,7}.issubset(materials_used):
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
        packed_influences=[influences[i] if any(j>=len(NAMES) and w>0 for j,w in zip(influences[i]['joints'],influences[i]['weights']))
                           else skin_binding.corrected_distal_weights(vertices[i],influences[i],centres[:len(NAMES)]) for i in used]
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
            if admissible_triangle((a,b,c),fine_detail):
                indices.setdefault(mid,[]).extend(face); tri_count+=1
    flush()
    print('ACTOR',actor,source,len(parts),'triangles',len(triangles),'floor',floor,flush=True)
    return {'parts':parts,'skin':'kavya-photo' if source in FEMALE else 'idris-photo'}

def verify_actor(out, actor, entry, fine_detail=False):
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
        assert [j['id'] for j in pack['joints']]==list(range(RUNTIME_JOINT_COUNT))
        assert all(j.get('parent',-1)<j['id'] for j in pack['joints'])
        current=(pack['skeletonID'],pack['joints'])
        if skeleton is not None: assert current==skeleton
        skeleton=current
        for v,w in zip(rows,pack['influences']):
            assert len(v)==8 and all(math.isfinite(x) for x in v)
            assert .98<=sum(x*x for x in v[3:6])<=1.02
            assert all(0<=x<=1 for x in v[6:8])
            assert all(0<=j<RUNTIME_JOINT_COUNT for j in w['joints']) and len(w['weights'])==4
            assert all(0<=x<=1 for x in w['weights']) and abs(sum(w['weights'])-1)<.00001
            minimum_y=min(minimum_y,v[1])
        for i in range(0,len(idx),3):
            a,b,c=(Vector(rows[j][:3]) for j in idx[i:i+3])
            assert (admissible_triangle((a,b,c),True) if fine_detail else (b-a).cross(c-a).length>.00001)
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
    assert {0,1,2,3,4,5,6,7}.issubset(used)
    assert minimum_y>=-.00001 and minimum_y<=.001
    assert vertex_count<=64000
    print('VERIFIED',actor,'vertices',vertex_count,'triangles',tri_count,'parts',len(entry['parts']),flush=True)

def write_iris_map(directory):
    # Fictional procedural brown iris, limbal ring and pupil, 128^2 linear
    # detail encoded as sRGB. No external image or identity data is embedded.
    data=bytearray()
    for y in range(128):
        for x in range(128):
            u=(x+.5)/64-1;v=(y+.5)/64-1;r=math.hypot(u,v)
            angle=math.atan2(v,u)
            rings=.50+.14*math.sin(angle*53+4*math.sin(r*23))+.08*math.cos(angle*103-r*17)
            if r<.35:rgb=(9,8,7)
            elif r>.86:rgb=(31,23,15)
            else:
                shade=.64+.36*math.sin(math.pi*(r-.35)/.51)
                rgb=tuple(int(max(0,min(255,z*shade*rings))) for z in (156,113,78))
            data.extend((*rgb,255))
    (directory/'regional-eye-iris.rgba').write_bytes(data)

def main():
    args=sys.argv[sys.argv.index('--')+1:]
    out=Path(args[0]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    options=list(args[1:])
    fine_detail='--hero-fine-detail' in options
    anatomy_base=None
    if '--anatomy-base' in options:
        flag=options.index('--anatomy-base')
        if flag+1==len(options):raise ValueError('Missing CC0 anatomy base path')
        anatomy_base=Path(options[flag+1]).resolve()
        del options[flag:flag+2]
    actors=[a for a in options if a!='--hero-fine-detail'] or list(ACTORS)
    if fine_detail and (actors!=['kavya'] or (out/'manifest.json').exists() or anatomy_base is None):
        raise ValueError('Hero experimental export requires a fresh isolated output, only Kavya and verified anatomy base')
    if not fine_detail and anatomy_base is not None:
        raise ValueError('Anatomy base is only used by the hero experiment')
    with Path(bpy.data.filepath).open('rb') as f:
        if hashlib.file_digest(f,'sha256').hexdigest()!=SOURCE_HASH: raise ValueError('Unapproved source')
    spec=importlib.util.spec_from_file_location('regional_wardrobe',Path(__file__).with_name('regional-wardrobe.py'))
    wardrobe=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(wardrobe)
    manifest_path=out/'manifest.json'
    manifest=json.loads(manifest_path.read_bytes()) if manifest_path.exists() else {'version':1,'actors':{}}
    for actor in actors:
        entry=write_actor(actor,ACTORS[actor],out,wardrobe,fine_detail=fine_detail,anatomy_base=anatomy_base)
        verify_actor(out,actor,entry,fine_detail=fine_detail)
        manifest['actors'][actor]=entry
        manifest_path.write_bytes(compact(manifest)+b'\n')
    if hasattr(wardrobe,'write_fabric_maps'): wardrobe.write_fabric_maps(out.parent)
    write_iris_map(out.parent)
    print('CAST EXPORT COMPLETE',len(manifest['actors']),flush=True)
if __name__=='__main__':
    main()
