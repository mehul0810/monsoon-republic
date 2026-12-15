"""Private local export. Use Blender background mode, factory settings and disabled autoexec."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import bpy

target = Path(sys.argv[sys.argv.index('--')+1]).resolve()
if (Path(__file__).resolve().parents[1] in target.parents or
        any((p/'.git').exists() for p in target.parents)):
    raise ValueError("Choose a fresh directory outside source control")
os.umask(0o077)
target.mkdir(mode=0o700)
# V14 wardrobe uses a different bind origin from the bundled cast.
head = bpy.data.objects[' Mesh']
if len(head.data.vertices) != 18291 or head.material_slots[1].name != 'Face-3':
    raise ValueError('Expected the original wardrobe actor')
# Optional performance pack. Keep version 6 reproducible without the flag.
hero = os.environ.get("MR_HERO_EXPORT") == "1"
human = hero or os.environ.get("MR_HUMAN_EXPORT") == "1"
performance = human or os.environ.get("MR_PERFORMANCE_EXPORT") == "1"
weights = bytearray()
files = []
def muscle_weights(obj, vertex):
    # Collapse the symmetric bone pairs by function. The signed bind
    # coordinates retain the side. The last two channels drive the lids.
    channels = [0.] * 6
    prefixes = ('lipCorner', 'cheekUpper', 'brow', 'lowerJaw', 'eyelidUpper', 'eyelidLower')
    for group in vertex.groups:
        name = obj.vertex_groups[group.group].name
        for i, prefix in enumerate(prefixes):
            if name.startswith(prefix):
                channels[i] += group.weight
    return bytes(round(255*min(1.,v)) for v in channels)
if performance:
    arm = head.find_armature()
    if arm is None or any(name not in arm.data.bones for name in
            ('eye.L','eye.R','lipCorner.L','lipCorner.R','lowerJaw','eyelidUpper.L','eyelidUpper.R')):
        raise ValueError("Missing facial controls")
def midpoint(a,b):
    # Symmetric point-normal interpolation in local centimetres. Keep
    # sharp edges straight and limit silhouette movement to 0.35 mm.
    from mathutils import Vector
    x,y = a[0],b[0]
    u,v = Vector(x[:3]),Vector(y[:3])
    n,m = Vector(x[3:6]),Vector(y[3:6])
    point = (u+v)*.5
    edge = v-u
    if n.dot(m)>.4:
        delta = (m*edge.dot(m)-n*edge.dot(n))*.125
        if delta.length>0:
            point += delta*min(1.,.035/delta.length,.08*edge.length/delta.length)
    normal = n+m
    if normal.length<1.e-5:
        raise ValueError('Opposing normals')
    normal.normalize()
    values = (*point,*normal,(x[6]+y[6])*.5,(x[7]+y[7])*.5)
    return tuple(round(f,7) for f in values),bytes((l+r+1)//2 for l,r in zip(a[1],b[1]))

def sculpt(record):
    # Smooth, asymmetric cheek plane, orbital hollow and lip roll in cm.
    # Preserve shared positions at UV splits and the eye and mouth seams.
    from math import exp
    from mathutils import Vector
    x,y,z,nx,ny,nz,u,v = record
    if z<=4.:
        return record
    def displacement(x,y,z):
        t = min(1.,max(0.,(z-4.)/2.))
        def spot(cx,cy,w,h):
            return exp(-((x-cx)/w)**2-((y-cy)/h)**2)
        dz = 0.
        for side in (-1,1):
            dz += (.115 if side>0 else .096)*spot(side*4.3,-1.7,1.6,1.23)
            dz -= .058*spot(side*3.25,-.52,1.38,.43)
            dz += .047*spot(side*.72,-5.27,.78,.24)
            dz -= .052*spot(side*1.95,-4.25,.34,1.1)
        return t*t*(3.-2.*t)*dz
    # Inverse transpose of (x,y,z + displacement). Sample the gradient
    # at a fixed 0.1 mm spacing, independently of triangle splits.
    h = .01
    dx = (displacement(x+h,y,z)-displacement(x-h,y,z))/(2*h)
    dy = (displacement(x,y+h,z)-displacement(x,y-h,z))/(2*h)
    dz = (displacement(x,y,z+h)-displacement(x,y,z-h))/(2*h)
    nz /= 1.+dz
    normal = Vector((nx-dx*nz,ny-dy*nz,nz)).normalized()
    return tuple(round(q,7) for q in (x,y,z+displacement(x,y,z),*normal,u,v))

def fringe(vertices, indices):
    # Grow short tapered wisps from the front perimeter of the scalp.
    # Two segments per ribbon. Coordinates are in centimetres.
    from collections import Counter
    from mathutils import Vector
    from random import Random
    rng = Random(19)
    edges = Counter()
    for a,b,c in zip(*[iter(indices)]*3):
        for edge in ((a,b),(b,c),(c,a)):
            edges[tuple(sorted(edge))] += 1
    for (a,b), count in sorted(edges.items()):
        if count != 1 or min(vertices[a][2],vertices[b][2]) < 2.4:
            continue
        left,right = Vector(vertices[a][:3]),Vector(vertices[b][:3])
        across = (right-left).normalized()
        normal = Vector(vertices[a][3:6])
        down = normal.cross(across).normalized()
        if down.y>0: down.negate()
        if abs(down.y)<.12 or (right-left).length<.01:
            continue
        for j in range(6):
            if len(vertices)+6>4096 or len(indices)+12>12288:
                raise ValueError('Hairline exceeds part budget')
            root = left.lerp(right,(j+rng.random())/6)
            fall = down*rng.uniform(.12,.48)+across*rng.uniform(-.39,.12)
            start = len(vertices)
            for t,width,lift in ((-.22,.046,.03),(.35,.031,.081),(1.,.006,.051)):
                mid = root+fall*t+normal*lift
                for sign in (-1,1):
                    xyz = mid+across*(sign*width)
                    vertices.append(tuple(round(x,7) for x in (*xyz,*normal,.5,.5)))
            indices.extend(start+i for i in (0,1,2,2,1,3,2,3,4,4,3,5))

def emit(obj, slots, material):
    mesh = obj.data
    mesh.calc_loop_triangles()
    uv = mesh.uv_layers.active.data
    lookup, vertices, indices = {}, [], []
    def flush():
        if not indices:
            return
        if len(files) >= 16:
            raise ValueError("Too many chunks")
        packed = dict(version=5, vertices=vertices, indices=indices,
                      materials=[dict(id=material, linearColor=[1,1,1],
                                      metallicRoughness=dict(metallic=0,roughness=.54))],
                      submeshes=[dict(indexStart=0,indexCount=len(indices),material=material)])
        data = json.dumps(packed, separators=(',',':'), allow_nan=False).encode()
        if len(data)>768*1024:
            raise ValueError("Chunk exceeds budget")
        (target/f'part-{len(files)}.json').write_bytes(data)
        files.append((material,len(vertices),len(indices)//3))
        indices.clear()
        vertices.clear()
        lookup.clear()
    world = obj.matrix_world
    normals = world.to_3x3().inverted().transposed()
    for tri in mesh.loop_triangles:
        if tri.material_index not in slots:
            continue
        if len(indices)>=12288 or len(vertices)>4093:
            flush()
        for i in tri.loops:
            vertex = mesh.vertices[mesh.loops[i].vertex_index]
            p, n = world @ vertex.co, (normals @ vertex.normal).normalized()
            u,v = uv[i].uv
            if material==2:
                u += 16
                v -= 16
            if performance and material in (6,8):
                u -= 5 if material==6 else 4
            if not (-.0001 <= u <= 1.0001 and -.0001 <= v <= 1.0001) and (performance or material!=6):
                raise ValueError("Unexpected texture tile")
            if material==6 and not performance:
                u,v = .5,.5
            # Local centimetres preserve small eyelid triangles under the
            # mesh conditioning check. The uploader restores metres once.
            key = tuple(round(x,7) for x in (100*p.x,100*(p.z-1.65728),-100*p.y,n.x,n.z,-n.y,
                                             min(1,max(0,u)),min(1,max(0,v))))
            controls = muscle_weights(obj,vertex) if performance and material in (1,6,7,8) else b''
            if i == tri.loops[0]:
                corners = []
            corners.append((key,controls))
        triangles = [corners]
        if human and material == 1:
            a,b,c = corners
            ab,bc,ca = midpoint(a,b),midpoint(b,c),midpoint(c,a)
            triangles = [(a,ab,ca),(b,bc,ab),(c,ca,bc),(ab,bc,ca)]
        for triangle in triangles:
            if len(indices)>=12288 or len(vertices)>4093:
                flush()
            for record, controls in triangle:
                key = (record,controls)
                if key not in lookup:
                    weights.extend(controls)
                    lookup[key]=len(vertices)
                    vertices.append(sculpt(record) if hero and material==1 else record)
                indices.append(lookup[key])
    if hero and material==3:
        fringe(vertices,indices)
    flush()

emit(head,{1,2},1)
emit(head,{6,10,11},6)
if performance:
    emit(head,{3},8)
emit(bpy.data.objects[' Eyelashes'],{0},7)
emit(bpy.data.objects[' Hair Mesh'],{0},2)
emit(bpy.data.objects[' Hair Mesh'],{1},3)

if sum(n for _,n,_ in files)>49152:
    raise ValueError('Portrait exceeds vertex budget')

def pixels(name, size):
    image = bpy.data.images[name]
    if not image.packed_file or max(image.size)>4096:
        raise ValueError(name)
    if name == 'Eye-1':
        # The packed eye includes trailing image data. Use Blender's
        # decoded, bottom-up linear pixels for the assigned material.
        import numpy as np
        if tuple(image.size) != (2048,2048) or size != 1024:
            raise ValueError(name)
        linear = np.empty(2048*2048*4, dtype=np.float32)
        image.pixels.foreach_get(linear)
        if not np.isfinite(linear).all():
            raise ValueError(name)
        rgba = linear.reshape(size,2,size,2,4).mean(axis=(1,3)).clip(0,1)
        rgb = rgba[:,:,:3]
        if np.ptp(rgb) < .05:
            raise ValueError(name)
        rgb[:] = np.where(rgb<=.0031308,12.92*rgb,1.055*rgb**(1/2.4)-.055)
        return bytearray(np.rint(rgba*255).astype(np.uint8).tobytes())
    encoded = image.packed_file.data
    raw = subprocess.run(['ffmpeg','-v','error','-xerror','-i','pipe:0','-vf',
        f'scale={size}:{size}:flags=lanczos,vflip','-frames:v','1','-pix_fmt','rgba',
        '-f','rawvideo','pipe:1'],input=encoded,stdout=subprocess.PIPE,check=True).stdout
    if len(raw)!=4*size*size:
        raise ValueError(name)
    return bytearray(raw)

if human:
    # Transfer native right-hand skin groups to the existing reduced body
    # in bind space. Never assume a matching vertex order across exports.
    import struct
    from mathutils.kdtree import KDTree
    path=Path(os.environ['MONSOON_KAVYA_PACK'])/'kavya-photo.mesh.json'
    if path.stat().st_size>768*1024:
        raise ValueError('Oversize body')
    body=json.loads(path.read_bytes())['vertices']
    if not 1<=len(body)<=4096:
        raise ValueError('Unexpected body')
    tree=KDTree(len(head.data.vertices))
    for v in head.data.vertices:
        pos=head.matrix_world@v.co
        tree.insert((pos.x,pos.z-.00728,-pos.y),v.index)
    tree.balance()
    grip=bytearray()
    bind=bytearray()
    digits=['thumb','f_index','f_middle','f_ring','f_pinky']
    for row in body:
        xyz=row[:3]
        bind.extend(struct.pack('<fff',*xyz))
        w=[0.]*5
        if xyz[0]<-.47:
            _,idx,dist=tree.find(xyz)
            if dist>.035:
                raise ValueError('Body and source are not aligned')
            for group in head.data.vertices[idx].groups:
                name=head.vertex_groups[group.group].name
                if name.endswith('.R') and name.split('.')[0] in digits:
                    w[digits.index(name.split('.')[0])]+=group.weight
        grip.extend(bytes(round(255*min(1.,v)) for v in w))
    coverage=[sum(v>0 for v in grip[i::5]) for i in range(5)]
    print('Grip coverage',coverage)
    if not all(coverage):
        raise ValueError('Missing digit')
    (target/'grip.bin').write_bytes(hashlib.sha256(bind+grip).digest()+grip)

if performance:
    if len(weights) != 6*sum(n for slot,n,_ in files if slot in (1,6,7,8)):
        raise ValueError("Misaligned rig")
    if not all(any(weights[i::6]) for i in range(6)):
        raise ValueError("Unweighted facial channel")
    digest = hashlib.sha256()
    for i in range(len(files)):
        digest.update((target/f'part-{i}.json').read_bytes())
    digest.update(weights)
    (target/'controls.bin').write_bytes(digest.digest()+weights)
    (target/'eye.rgba').write_bytes(pixels('Eye-1',1024))
    (target/'mouth.rgba').write_bytes(pixels('G8FBaseMouthMapD_1005',512))
    height = pixels('Face-B',1024)
    gloss = pixels('Face-G',1024)
    height[1::4] = gloss[0::4]
    (target/'relief.rgba').write_bytes(height)
(target/'face.rgba').write_bytes(pixels('Face-C',4096))
hair=pixels('C_BG_DEF_Default_Hair_01_Clip_C',2048)
print('Groom alpha range',min(hair[3::4]),max(hair[3::4]))
(target/'hair.rgba').write_bytes(hair)
lashes=pixels('G8_1FEyelashesO',1024)
lashes[3::4]=lashes[::4]
for c in range(3):
    lashes[c::4]=bytes([32-c*5])*1024**2
(target/'lashes.rgba').write_bytes(lashes)
print('Portrait chunks',files, 'total triangles',sum(s[2] for s in files))
(target/'count.bin').write_bytes(bytes([77,82,9 if human else 8 if performance else 6,len(files)]))
