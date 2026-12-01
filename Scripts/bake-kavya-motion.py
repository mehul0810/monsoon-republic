"""Offline, game-specific V14 deformation bake. Called by export-v14-street in Blender."""
import array
import math
import struct
import bpy
from mathutils import Matrix, Vector, kdtree


def body_weights(scene, body, vertices, triangle_budget=3000):
    # Read the actual reduced surface's interpolated groups. In the bind pose
    # a fingertip can be closer to the thigh than to its pre-decimation vertex.
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(body.evaluated_get(graph), depsgraph=graph,
                                         preserve_all_data_layers=True)
    lod = bpy.data.objects.new("Kavya binding LOD", mesh)
    scene.collection.objects.link(lod)
    try:
        mesh.calc_loop_triangles()
        dec = lod.modifiers.new("Street LOD", "DECIMATE")
        dec.ratio = min(1, triangle_budget / len(mesh.loop_triangles))
        dec.use_collapse_triangulate = True
        graph.update()
        reduced = lod.evaluated_get(graph).data
        floor = min(round((body.matrix_world @ v.co).z, 5) for v in reduced.vertices)
        tree = kdtree.KDTree(len(reduced.vertices))
        for v in reduced.vertices:
            p = body.matrix_world @ v.co
            tree.insert((p.x, p.z-floor, -p.y), v.index)
        tree.balance()
        result = []
        for v in vertices:
            _, index, distance = tree.find(v[:3])
            if distance > .000025:
                raise ValueError("Binding LOD differs from the exported body")
            result.append([(lod.vertex_groups[g.group].name, g.weight)
                           for g in reduced.vertices[index].groups if g.weight > .001])
        return result
    finally:
        bpy.data.objects.remove(lod, do_unlink=True)
        bpy.data.meshes.remove(mesh)


def bake(scene, body, vertices, body_count, floor, destination, shop_resident=False, pedestrian=False):
    rig = body.parent
    skin = body_weights(scene, body, vertices[:body_count], 1150 if pedestrian else 2450 if shop_resident else 3000)
    bones = list(rig.pose.bones)
    names = [b.name for b in bones]
    parents = [names.index(b.parent.name) if b.parent else -1 for b in bones]
    conv = Matrix.Translation((0,-floor,0)) @ Matrix.Rotation(-math.pi/2,4,'X')
    bind = [conv @ rig.matrix_world @ b.matrix for b in bones]
    pos = [Vector(v[:3]) for v in vertices]
    norm = [Vector(v[3:6]) for v in vertices]
    weights = []
    for i, v in enumerate(pos):
        if i >= body_count:
            weights.append([(names.index('head'),1.)])
            continue
        w = [(names.index(name), weight) for name,weight in skin[i] if name in names]
        w = sorted(w,key=lambda x:-x[1])[:4]
        if not w:
            raise ValueError("Unweighted body vertex")
        total=sum(x[1] for x in w)
        weights.append([(j,k/total) for j,k in w])
    def actual(frame):
        scene.frame_set(frame)
        return [conv @ rig.matrix_world @ b.matrix @ ref.inverted() for b,ref in zip(bones,bind)]
    seated = actual(81)
    # The workbench bench pose has vertical shins. Extend its lower legs into
    # the car footwell around the actual posed knees, retaining level shoes.
    for suffix in (() if shop_resident else ('.L','.R')):
        shin=names.index('shin'+suffix)
        ankle=names.index('foot'+suffix)
        knee=seated[shin] @ bind[shin].translation
        extend=Matrix.Translation(knee) @ Matrix.Rotation(-1.15,4,'X') @ Matrix.Translation(-knee)
        foot=extend @ seated[ankle] @ bind[ankle].translation
        level=Matrix.Translation(foot) @ Matrix.Rotation(1.01,4,'X') @ Matrix.Translation(-foot)
        seated[shin]=extend @ seated[shin]
        for name in ['foot','toe']:
            j=names.index(name+suffix)
            seated[j]=level @ extend @ seated[j]
    scene.frame_set(1)
    def matrices(mode, phase):
        if mode == 'seat':
            return seated
        bend = mode in ('low','creep','squat','tuck')
        amp = {'idle':0,'walk':.55,'run':.92,'low':0,'creep':.32,'pour':0,'welcome':0,'squat':0,'tuck':0,'latch':0}[mode]
        a = math.sin(phase)
        angles = {'lumbar':(.30 if bend else (.13 if mode=='run' else .025))+.013*math.cos(phase),
                  'chest':-.07 if bend else .012*math.sin(phase),
                  'neck':-.19 if bend else -.022,'head':.012*math.cos(phase)}
        for sign,suffix in [(1,'.L'),(-1,'.R')]:
            swing=sign*a
            angles['thigh'+suffix]=(-.92 if bend else -.07)-amp*swing
            angles['shin'+suffix]=(1.75 if bend else .16)+amp*.72*max(0,-sign*math.cos(phase))
            angles['foot'+suffix]=-(angles['thigh'+suffix]+angles['shin'+suffix])*.82
            angles['upper_arm'+suffix]=(-.28 if bend else 0)+amp*.77*swing
            angles['forearm'+suffix]=-.28-(.75 if mode=='run' else .08)-amp*.11*swing
        if mode in ('squat','tuck'):
            angles['lumbar']=.40
            for side in ('.L','.R'):
                angles['thigh'+side]=-1.32 if mode=='squat' else -.95
                angles['shin'+side]=2.08 if mode=='squat' else 1.48
                angles['foot'+side]=-.69
                angles['upper_arm'+side]=-.85 if mode=='squat' else -.42
                angles['forearm'+side]=-.60
        if mode == 'latch':
            angles.update({'lumbar':.18,'chest':.09,'neck':-.09,
                           'upper_arm.R':-.64,'forearm.R':-.36,'hand.R':-.06})
            for side in ('.L','.R'):
                angles['thigh'+side]=-.36
                angles['shin'+side]=.68
                angles['foot'+side]=-.29
        if mode == 'welcome':
            angles.update({'upper_arm.R':-.52,'forearm.R':-.91,'neck':.16,'head':.11})
        if mode == 'pour':
            # Right hand reaches to Varsha Tea's low service lever while both feet stay planted.
            angles.update({'lumbar':-.065, 'chest':-.045, 'upper_arm.R':-.92,
                           'forearm.R':-.79, 'hand.R':.14, 'neck':.18, 'head':.085})
        palette=[]
        for i,b in enumerate(bones):
            pivot=bind[i].translation
            local=Matrix.Translation(pivot) @ Matrix.Rotation(angles.get(b.name,0),4,'X') @ Matrix.Translation(-pivot)
            # Dev's doorway gait was fitted before the pavement walk's counter-rotation.
            if not shop_resident and mode in ('walk','run') and b.name in ('pelvis','chest'):
                twist=(.065 if mode=='walk' else .102)*a*(1 if b.name=='pelvis' else -1.65)
                local=local @ Matrix.Translation(pivot) @ Matrix.Rotation(twist,4,'Y') @ Matrix.Translation(-pivot)
            # For the playable lead, load the stance-side waist and let the upper chest
            # counterbalance it. Neither leg nor the grounded simulation root is displaced.
            if not shop_resident and not pedestrian and mode in ('walk','run') and b.name in ('lumbar','chest','neck'):
                lean = math.cos(phase-.30)*(.052 if mode=='walk' else .075)
                lean *= {'lumbar':1.,'chest':-.58,'neck':-.36}[b.name]
                local = local @ Matrix.Translation(pivot) @ Matrix.Rotation(lean,4,'Z') @ Matrix.Translation(-pivot)
            if shop_resident and mode=='welcome' and b.name in ('head','chest'):
                glance=(.12+.065*math.sin(phase))*(1 if b.name=='head' else -.30)
                local = local @ Matrix.Translation(pivot) @ Matrix.Rotation(glance,4,'Y') @ Matrix.Translation(-pivot)
            palette.append(palette[parents[i]] @ local if parents[i]>=0 else local)
        return palette
    # Absolute positions in millimetres and unit normals in signed 16-bit storage.
    # Cyclic phase samples are blended in the playable render path.
    modes=['idle','walk','run','low','creep','seat','pour','squat','tuck','latch']
    if shop_resident:
        modes=['idle','walk','seat','welcome']
    if pedestrian:
        modes=['idle','walk']
    samples=12
    with destination.open('wb') as out:
        out.write(struct.pack('<4sIII',b'KVP1',len(vertices),len(modes),samples))
        for mode in modes:
            heights=[]
            for f in range(samples):
                mats=matrices(mode,2*math.pi*f/samples)
                normals=[m.to_3x3().inverted().transposed() for m in mats]
                pp=[]; nn=[]
                phase = 2*math.pi*f/samples
                sway = (.21 if mode=='run' else .14)*math.sin(phase-.65)
                hair_pivot = Vector((0.,1.505,-.16))
                for index,(v,n,w) in enumerate(zip(pos,norm,weights)):
                    if (not shop_resident and not pedestrian and mode in ('walk','run')
                            and index>=body_count and v.y<hair_pivot.y and v.z<-.13):
                        # Bend the shell and the raised strands together in bind space.
                        # Ease from the nape into the free length, before head motion.
                        fall = min(1., (hair_pivot.y-v.y)/.16)
                        curl = Matrix.Rotation(sway*fall*fall,3,'Z')
                        v = hair_pivot + curl @ (v-hair_pivot)
                        n = curl @ n
                    vp=Vector((0,0,0)); vn=Vector((0,0,0))
                    for j,weight in w:
                        vp+=(mats[j] @ v)*weight
                        vn+=(normals[j] @ n)*weight
                    pp.append(vp);nn.append(vn.normalized())
                low=min(v.y for v in pp)
                offset=Vector((0,low,0))
                if mode=='seat' and shop_resident:
                    # Keep both shoe soles under their standing positions during the rise.
                    feet=[i for i,v in enumerate(pos) if v.y < .055]
                    offset.z=sum(pp[i].z-pos[i].z for i in feet)/len(feet)
                elif mode=='seat':
                    j=names.index('pelvis')
                    offset=mats[j] @ bind[j].translation
                packed=array.array('h')
                for v,n in zip(pp,nn):
                    packed.extend(round(x*1000) for x in v-offset)
                    packed.extend(round(max(-1,min(1,x))*32767) for x in n)
                out.write(packed.tobytes())
                heights.append(round(max(v.y for v in pp)-low,3))
            print(mode,min(heights),max(heights),flush=True)
