"""Fit original outerwear to the delivered clothed street characters.
Run with background Blender, the unchanged V14 workbench, and the shipped Kavya bake.
No photo, source rig, image or third-party garment is embedded in the exports.
"""
import base64
import hashlib
import json
from pathlib import Path
import struct
import sys

import bpy
import runpy
import numpy as np

DISTRICT = Path(__file__).resolve().parents[1] / "Assets/District"
EXPECTED = "106009be56edbf8358895d6bada4192a5320a85f97707e45148677f09f1ad633"
if hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest() != EXPECTED:
    raise ValueError("Load the delivered V14 workbench before fitting the garments.")

actor = sys.argv[sys.argv.index("--")+1] if "--" in sys.argv else "Kavya"
if actor not in ("Kavya","Mei","Amara","Dev"): raise ValueError(actor)
prefix = actor.lower()
scene = bpy.data.scenes["NPC V14 | "+actor]
bpy.context.window.scene = scene
scene.frame_set(1)
body = bpy.data.objects["NPC V14 | "+actor+" | Skin"]
for modifier in body.modifiers:
    if modifier.type == "SUBSURF":
        modifier.show_viewport = False
base = json.loads((DISTRICT / (prefix+".mesh.json")).read_text())
vertices = np.array(base["vertices"], dtype=float)
skin = base["submeshes"][0]
tris = np.array(base["indices"][skin["indexStart"]:skin["indexStart"]+skin["indexCount"]]).reshape(-1,3)
body_weights = runpy.run_path(str(Path(__file__).with_name("bake-kavya-motion.py")))["body_weights"]
body_count = int(tris.max()) + 1
budget = {"Kavya": 3000, "Dev": 2450, "Mei": 1150, "Amara": 1150}[actor]
bindings = body_weights(scene, body, vertices[:body_count], budget)
arm = [sum(w for name,w in groups if name.startswith(("upper_arm", "forearm", "hand")))
       for groups in bindings] + [0.] * (len(vertices)-body_count)

# Cut the panels on the actual triangulated bind surface. Each cut point retains its
# barycentric coordinates so the same fabric follows every shipped deformation sample.
x,y,z,nx,ny,nz = vertices[:,:6].T
arm = np.asarray(arm)
if actor!="Kavya": y=y*1.65938/y.max()
hem = .816 + .152*arm + .016*(np.abs(x)/.23)**2
neckline = 1.361 - .052*np.maximum(0,nz)*np.exp(-(x/.061)**2)
if actor == "Kavya":
    # The opening follows the base of the neck rather than slicing the
    # same horizontal plane through the upper shoulder and sleeve heads.
    shoulder = np.clip((np.abs(x)-.047)/.062,0,1)
    shoulder = shoulder*shoulder*(3-2*shoulder)
    neckline = 1.373 + .047*shoulder - .052*np.maximum(0,nz)*np.exp(-(x/.057)**2)

if actor=="Amara": hem=hem-.096*(1-arm)+.045*arm
shirt = [y-hem, neckline-y]
trousers = [y-.084, .895-y, .26-arm]
shoes = [.109-y]
canvas, rib, twill, seam, leather, sole, hardware = range(7)
materials = [
    ([.30,.117,.053],.80), ([.123,.064,.042],.91), ([.066,.092,.106],.86),
    ([.108,.138,.147],.82), ([.106,.070,.045],.54), ([.054,.051,.042],.88),
    ([.39,.305,.177],.40),
]
if actor=="Mei":
    materials[canvas]=([.31,.058,.13],.84)
    materials[twill]=([.15,.16,.16],.88)
elif actor=="Amara":
    materials[canvas]=([.53,.28,.08],.77)
    materials[twill]=([.043,.088,.12],.82)
bindings, lookup = [], {}
main_edges = {}
layers = []

def layer(mat, fields, offset, label):
    layers.append((mat,fields,np.broadcast_to(offset,y.shape),label))

def fold(center,width):
    return np.exp(-((y-center)/width)**2)

if actor=="Dev":
    # Work apron cut on Dev's torso and upper thighs. The notched hem splits
    # over the thighs during sitting. The shoulder tapes continue down the back.
    materials = [([.34,.158,.051],.83), ([.135,.078,.042],.86), ([.48,.365,.215],.77),
                 ([.175,.240,.224],.86)]
    torso = [.40-arm]
    # A work shirt underneath covers the shoulders and upper arms. Its collar
    # drops at the sternum and the short sleeves end above the bent elbow.
    cuff = .937+.178*arm
    collar = 1.394-.063*np.maximum(nz,0)*np.exp(-(x/.075)**2)
    shirt = [y-cuff,collar-y]
    layer(3,shirt,.0075,"work shirt")
    layer(3,shirt+[.022-(y-cuff),arm-.45],.010,"sleeve turn")
    top = 1.293+.027*(abs(x)/.134)**2
    hemline = .674+.081*np.exp(-(x/.032)**2)
    width = .108+.083*np.clip((1.29-y)/.26,0,1)
    apron_fields = torso+[y-hemline,top-y,width-abs(x),nz+.10]
    ease = .017+.008*np.cos(x*51+y*8)**2+.012*fold(.73,.09)
    layer(0,apron_fields,ease,"apron front")
    layer(1,apron_fields+[.023-(y-hemline)],ease+.0045,"turned hem")
    layer(2,apron_fields+[y-top+.018],ease+.004,"bib binding")
    pocket = apron_fields+[y-1.006-.32*np.abs(x-.025),1.128-y,x+.091,.126-x]
    layer(1,pocket,ease+.008,"deep tool pocket")
    layer(2,pocket+[y-1.112],ease+.011,"pocket welt")
    layer(1,torso+[y-1.003,1.039-y],ease+.005,"waist tie")
    # A broad rear bib joins both tapes above the shoulder blades. Let the
    # canvas return under the waist tie and keep the attachment off the armhole.
    back_width = .085+.037*np.clip((y-1.04)/.20,0,1)
    back = torso+[y-1.02,1.307-y,back_width-abs(x),-nz-.12]
    layer(0,back,.024,"rear bib")
    strap = .093+.018*np.clip((y-1.30)/.10,0,1)
    layer(2,[.74-arm,.020-np.abs(abs(x)-strap),y-1.282,1.48-y],.031,"shoulder tape")
else:
    shirt_ease = .013 + .009*(1-arm) + .005*np.cos(x*58+z*8)**2*(1-arm)
    # Let the back hem fall away from the waist. Gentle folds converge at the armhole.
    shirt_ease += .009*fold(.86,.07) + .006*np.sin(y*82+z*22)*arm*fold(1.095,.079)
    if actor=="Kavya":
        # Keep canvas ease below the shoulder cap where the inverted pleat
        # releases. Up at the neckline and sleeve head, fit closer to the body.
        cap = np.clip((y-1.265)/.10,0,1)
        cap = cap*cap*(3-2*cap)
        shirt_ease = shirt_ease * (1-cap*.44)
        back = np.maximum(-nz,0)*(1-arm)
        length = np.clip((1.25-y)/.055,0,1)*np.clip((y-.85)/.085,0,1)
        shirt_ease += back*length*(.013*np.exp(-((np.abs(x)-.029)/.014)**2)+.005)
    pant_ease = .014 + .012*fold(.225,.13)+.004*np.sin(120*y+14*z)*fold(.126,.045) + .007*fold(.70,.15) + .005*np.cos(64*x+z*17)**2
    pant_ease += .008*(.5+.5*np.sin(121*y+32*z+19*np.abs(x)))*fold(.48,.081)
    shoe_ease = .009 + .010*(1-np.abs(ny)) + .008*np.maximum(nz,0)
    layer(twill,trousers,pant_ease,"trousers")
    layer(seam,trousers+[z+.103,-z-.079,np.abs(nx)-.53],pant_ease+.002,"outseams")
    layer(twill,trousers+[.104-y],pant_ease+.0045,"trouser hems")
    layer(canvas,shirt,shirt_ease,"overshirt")
    layer(rib,shirt+[.029-(y-hem),arm-.48],shirt_ease+.004,"rolled cuffs")
    layer(canvas,shirt+[.019-(y-hem),.52-arm],shirt_ease+.004,"hem binding")
    layer(rib,shirt+[.027-(neckline-y),.116-np.abs(x)],shirt_ease+.0045,"collar stand")
    layer(canvas,shirt+[x+.014,.014-x,nz-.30],shirt_ease+.006,"front placket")
    # A single applied chest pocket with a folded top and angled lower corners.
    pocket = [x-.033,.118-x,y-1.105-.36*np.abs(x-.076),1.229-y,nz-.33]
    layer(canvas,shirt+pocket,shirt_ease+.009,"patch pocket")
    layer(rib,shirt+pocket+[y-1.217],shirt_ease+.011,"pocket welt")
    if actor=="Kavya":
        layer(canvas,shirt+[y-1.247+.13*np.abs(x),1.253-y-.13*np.abs(x),-nz-.32,.46-arm],
              shirt_ease+.0025,"topstitched back yoke")
        layer(canvas,shirt+pocket+[y-1.197],shirt_ease+.014,"folded pocket flap")
    else:
        layer(rib,shirt+[y-1.241+.13*np.abs(x),1.257-y-.13*np.abs(x),-nz-.32,.46-arm],
              shirt_ease+.003,"back yoke seam")
    # Two collar leaves turn over from the stand at the front neckline.
    for side in (-1,1):
        along=x*side
        layer(canvas,shirt+[along-.011,.077-along,nz-.27,neckline-y-.008,
                            y-1.252-.64*np.abs(along-.046)],shirt_ease+.009,"collar leaf")
    for height in [0.91,1.02,1.13,1.24]:
        layer(hardware,shirt+[x+.006,.006-x,y-height+.006,height+.006-y,nz-.34],shirt_ease+.010,"snap")
    layer(leather,shoes,shoe_ease,"shoes")
    layer(sole,shoes+[.025-y],shoe_ease+.005,"soles")
    layer(leather,shoes+[y-.087],shoe_ease+.005,"shoe collars")
    for sign in [-1,1]:
        across=sign*x-.17
        for at in [-.074,-.053,-.032]:
            for slant in [-.32,.32]:
                stripe=z-at-slant*across
                layer(seam,shoes+[sign*x-.10,ny-.38,across+.033,.033-across,
                                  stripe+.0025,.0025-stripe],shoe_ease+.004,"woven laces")

def cut(poly, values):
    result = []
    for a,b in zip(poly,poly[1:]+poly[:1]):
        da,db = a@values,b@values
        if da>=0: result.append(a)
        if (da>=0)!=(db>=0):
            result.append(a+(b-a)*(da/(da-db)))
    return result

def vertex(tri, weights, layer_id):
    pairs=sorted((int(i),round(float(w),6)) for i,w in zip(tri,weights) if w>1e-6)
    key=(layer_id,tuple(pairs))
    if key not in lookup:
        lookup[key]=len(bindings)
        bindings.append((tri.copy(),weights.copy(),layer_id))
    return lookup[key]

indices = [[] for _ in materials]
for layer_id,(mat,fields,offset,label) in enumerate(layers):
    for tri in tris:
        if any(np.max(field[tri]) < 0 for field in fields): continue
        poly=list(np.eye(3))
        for field in fields:
            if np.min(field[tri]) < 0: poly=cut(poly,field[tri])
            if not poly: break
        for j in range(1,len(poly)-1):
            weights=np.stack([poly[0],poly[j],poly[j+1]])
            pts=weights@vertices[tri,:3]
            if np.linalg.norm(np.cross(pts[1]-pts[0],pts[2]-pts[0])) <= .000021: continue
            face=[vertex(tri,w,layer_id) for w in weights]
            indices[mat].extend(face)
            if label in ("overshirt","apron front"):
                boundary=main_edges.setdefault(layer_id,{})
                for i,j in zip(face,face[1:]+face[:1]):
                    key=tuple(sorted((i,j)))
                    if key in boundary: boundary[key]=None
                    else: boundary[key]=(i,j)

# Fold exposed cut edges back toward the supporting body. A grazing view now sees
# the return on the hem and cuffs instead of the reverse side of a single sheet.
for lid,edges in main_edges.items():
    mat,fields,offset,label=layers[lid]
    inner=len(layers)
    layers.append((mat,fields,np.full_like(y,.004),label+" inside"))
    for edge in edges.values():
        if edge is None: continue
        a,b=edge
        ta,wa,_=bindings[a];tb,wb,_=bindings[b]
        if not any(abs(wa@f[ta])<.00005 and abs(wb@f[tb])<.00005 for f in fields): continue
        ia=vertex(ta,wa,inner);ib=vertex(tb,wb,inner)
        indices[mat].extend((a,b,ib,a,ib,ia))

ids=np.stack([v[0] for v in bindings])
weights=np.stack([v[1] for v in bindings])
offsets=np.array([v[1]@layers[v[2]][2][v[0]] for v in bindings])
sleeve_weight = np.einsum('ij,ij->i', weights, arm[ids])
sleeve_bind = np.einsum('ij,ijk->ik', weights, vertices[ids,:3])
is_shoe=np.array([layers[v[2]][0] in (leather,sole) for v in bindings])
faces=np.array([i for part in indices for i in part]).reshape(-1,3)
def wrap(p,n,seated=False):
    positions=np.einsum('ij,ijk->ik',weights,p[ids])
    normals=np.einsum('ij,ijk->ik',weights,n[ids])
    normals/=np.maximum(np.linalg.norm(normals,axis=1,keepdims=True),1e-8)
    delta=normals*offsets[:,None]
    if seated and actor == "Kavya":
        # Her steering pose bends the fitted sleeves across adjacent skin
        # triangles; preserve a small, smooth arm-weighted clearance.
        clearance=np.clip((sleeve_weight-.45)/.45,0,1)
        clearance=clearance*clearance*(3-2*clearance)
        # A compact easing region on the original front sleeve prevents a
        # coarse fitted panel from crossing the forearm in the driving pose.
        sleeve_delta=(sleeve_bind-np.array([-.183,1.164,-.146]))/np.array([.025,.035,.025])
        clearance*=np.exp(-np.sum(sleeve_delta*sleeve_delta,axis=1))
        delta+=normals*(.007*clearance)[:,None]
    # The upper wraps the toes and heel; preserve the parent shoe's floor contact.
    delta[is_shoe,1]=np.maximum(-.001,delta[is_shoe,1])
    pp=positions+delta
    if not seated: pp[is_shoe,1]=np.maximum(0,pp[is_shoe,1])
    # Flat floor cut, with smoothed normals from the fitted panel shared at sewn vertices.
    geo=np.zeros_like(pp)
    f=np.cross(pp[faces[:,1]]-pp[faces[:,0]],pp[faces[:,2]]-pp[faces[:,0]])
    f*=np.where(np.sum(f*normals[faces[:,0]],axis=1)<0,-1,1)[:,None]
    for col in range(3): np.add.at(geo,faces[:,col],f)
    geo/=np.maximum(np.linalg.norm(geo,axis=1,keepdims=True),1e-8)
    nn=.72*normals+.28*geo
    return pp,nn/np.maximum(np.linalg.norm(nn,axis=1,keepdims=True),1e-8)

p,n=wrap(vertices[:,:3],vertices[:,3:6])
# Clipping a narrow seam can leave sub-threshold geometry after the offset is applied.
area=np.linalg.norm(np.cross(p[faces[:,1]]-p[faces[:,0]],p[faces[:,2]]-p[faces[:,0]]),axis=1)
keep=iter(area>.000014)
for k,part in enumerate(indices):
    indices[k]=[v for tri in np.array(part,dtype=int).reshape(-1,3) if next(keep) for v in tri.tolist()]
uv=np.stack([(p[:,0]+p[:,2])*.7+.5,p[:,1]*.52],axis=1).clip(0,1)
mesh_vertices=np.around(np.column_stack([p,n,uv]),6).tolist()
all_indices,subs,mats=[],[],[]
for k,(color,rough) in enumerate(materials):
    if not indices[k]: continue
    subs.append(dict(indexStart=len(all_indices),indexCount=len(indices[k]),material=k))
    all_indices.extend(indices[k])
    mats.append(dict(id=k,linearColor=color,metallicRoughness=dict(metallic=.57 if k==hardware else 0,roughness=rough)))
if len(mesh_vertices)>4096 or len(all_indices)>12288:
    raise ValueError((len(mesh_vertices),len(all_indices)//3))
# Original neutral weave, sampled repeatedly in bind-space UVs. Mip generation
# in the renderer integrates the individual yarns at ordinary walking distance.
size=64
iy,ix=np.indices((size,size))
for material in mats:
    if material["id"] not in (canvas,rib,twill,seam): continue
    diagonal=(ix+iy*2)%16
    thread=np.where(diagonal<8,np.cos(ix*np.pi/4),np.cos(iy*np.pi/4))
    if material["id"]==rib: thread=np.cos(ix*np.pi/8)
    slub=np.sin((ix+iy)*2*np.pi/size)*np.cos(iy*4*np.pi/size)
    rgb=np.clip(232+10*thread+4*slub,0,255).astype(np.uint8)
    rgba=np.stack((rgb,rgb,rgb,np.full_like(rgb,255)),axis=-1)
    material["baseColor"]=dict(width=size,height=size,srgbRGBA=base64.b64encode(rgba.tobytes()).decode())
mesh=dict(version=5,vertices=mesh_vertices,indices=all_indices,materials=mats,submeshes=subs)
garment = prefix + ("-apron" if actor=="Dev" else "-outfit")
(DISTRICT/(garment+".mesh.json")).write_text(json.dumps(mesh,separators=(',',':'))+'\n')
raw=(DISTRICT/(prefix+".poses")).read_bytes()
magic,count,clips,frames=struct.unpack_from('<4sIII',raw)
assert magic==b'KVP1' and count==len(vertices)
poses=np.frombuffer(raw,offset=16,dtype='<i2').reshape(clips,frames,count,6)
with (DISTRICT/(garment+".poses")).open('wb') as out:
    out.write(struct.pack('<4sIII',magic,len(bindings),clips,frames))
    for clip in range(clips):
        for frame in poses[clip]:
            p,n=wrap(frame[:,:3]*.001,frame[:,3:]/32767,clip==5)
            out.write(np.rint(np.column_stack([p*1000,np.clip(n,-1,1)*32767])).astype('<i2').tobytes())
print(garment,len(bindings),'vertices',len(all_indices)//3,'triangles',len(mats),'materials')

if actor == "Kavya":
    contact = (DISTRICT / "kavya.feet").read_bytes()
    magic, count, frames, pitch = struct.unpack_from('<4sIII', contact)
    if magic != b'KFC2' or count != len(vertices) or frames != clips * 12 or pitch != 8:
        raise ValueError("Kavya foot weights do not match the source motion")
    influence = np.frombuffer(contact, offset=16 + frames * 60, dtype=np.uint8).reshape(count, 8)
    # Use the garment's existing barycentric binding for the same correction as the body.
    garment_weights = np.floor(np.einsum('ij,ijk->ik', weights, influence[ids])).astype(np.uint8)
    (DISTRICT / (garment + ".feet")).write_bytes(
        struct.pack('<4sIII', magic, len(bindings), 0, pitch) + garment_weights.tobytes())
