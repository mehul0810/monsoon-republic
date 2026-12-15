"""Private local export. Use Blender background mode, factory settings and disabled autoexec."""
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
files = []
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
            if not (-.0001 <= u <= 1.0001 and -.0001 <= v <= 1.0001) and material!=6:
                raise ValueError("Unexpected texture tile")
            if material==6:
                u,v = .5,.5
            # Local centimetres preserve small eyelid triangles under the
            # mesh conditioning check. The uploader restores metres once.
            key = tuple(round(x,7) for x in (100*p.x,100*(p.z-1.65728),-100*p.y,n.x,n.z,-n.y,
                                             min(1,max(0,u)),min(1,max(0,v))))
            if key not in lookup:
                lookup[key]=len(vertices)
                vertices.append(key)
            indices.append(lookup[key])
    flush()

emit(head,{1,2},1)
emit(head,{6,10,11},6)
emit(bpy.data.objects[' Eyelashes'],{0},7)
emit(bpy.data.objects[' Hair Mesh'],{0},2)
emit(bpy.data.objects[' Hair Mesh'],{1},3)

def pixels(name, size):
    image = bpy.data.images[name]
    if not image.packed_file or max(image.size)>4096:
        raise ValueError(name)
    raw = subprocess.run(['ffmpeg','-v','error','-i','pipe:0','-vf',
        f'scale={size}:{size}:flags=lanczos,vflip','-frames:v','1','-pix_fmt','rgba',
        '-f','rawvideo','pipe:1'],input=image.packed_file.data,stdout=subprocess.PIPE,check=True).stdout
    if len(raw)!=4*size*size:
        raise ValueError(name)
    return bytearray(raw)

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
(target/'count.bin').write_bytes(bytes([77,82,6,len(files)]))
