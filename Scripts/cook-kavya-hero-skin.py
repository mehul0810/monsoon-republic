"""Cook a rights-cleared skin-material detail transfer to Kavya's exact head UV.
Run through Blender's bundled NumPy/mathutils; never reads a private photo or modifies an input.
See Documentation/kavya-hero-experiment.md for provenance and commands.
"""
import argparse,base64,hashlib,json,sys
from pathlib import Path
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("donor_obj",type=Path)
parser.add_argument("donor_rgba",type=Path)
parser.add_argument("base_rgba",type=Path)
parser.add_argument("hero_pack",type=Path)
parser.add_argument("output_rgba",type=Path)
args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
SIZE=2048
SOURCE=2048
def verify(path,expected_hash,maximum_bytes,exact_bytes=None):
    size=path.stat().st_size
    if path.is_symlink() or size<=0 or size>maximum_bytes or (exact_bytes is not None and size!=exact_bytes):
        raise ValueError(f'Unexpected asset byte length: {path.name}')
    with path.open('rb') as f:
        if hashlib.file_digest(f,'sha256').hexdigest()!=expected_hash:
            raise ValueError(f'Unexpected asset digest: {path.name}')
verify(args.donor_obj,'8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c',10_000_000)
verify(args.donor_rgba,'3203bb1dda48c518909dc71b6a1ddd0260866e24414936a559c1954a32087744',SOURCE*SOURCE*4,SOURCE*SOURCE*4)
verify(args.base_rgba,'b912c94c1bd0bb84441d55e42305d5fef607cf77fd6d31fc55049e9e5b07dc5a',SIZE*SIZE*4,SIZE*SIZE*4)
if args.output_rgba.exists():raise ValueError('Output must not already exist')
packs=sorted(args.hero_pack.glob('kavya-*.rig.json'))
if not 1<=len(packs)<=24 or any(p.is_symlink() or not 1<=p.stat().st_size<=2*1024*1024 for p in packs):
    raise ValueError('Unexpected hero pack')
vs=[];uv=[];tri=[];ut=[];group=''
for line in args.donor_obj.open():
 p=line.split()
 if not p:continue
 if p[0]=='v':
    x,y,z=map(float,p[1:4])
    # MakeHuman units are decimetres. Align the eye plane to the
    # measured Kavya neutral eyes and preserve skull proportional spacing.
    vs.append(Vector((x*.108,y*.100+.8233,z*.100-.0012)))
 elif p[0]=='vt':uv.append(tuple(map(float,p[1:3])))
 elif p[0]=='g':group=p[1]
 elif p[0]=='f' and group=='body':
    q=[tuple(int(v)-1 for v in w.split('/')[:2]) for w in p[1:]]
    for i in range(1,len(q)-1):
        t=[q[j] for j in (0,i,i+1)]
        if min(vs[i][1] for i,_ in t)>1.35:
            tri.append(tuple(i for i,_ in t));ut.append(tuple(j for _,j in t))
bvh=BVHTree.FromPolygons(vs,tri,all_triangles=True)
def project(p,n):
 loc,normal,index,dist=bvh.find_nearest(Vector(p))
 if loc is None or dist>.022:return None
 a,b,c=(vs[i] for i in tri[index]);r=b-a;s=c-a;t=loc-a
 d00=r.dot(r);d01=r.dot(s);d11=s.dot(s);d20=t.dot(r);d21=t.dot(s)
 den=d00*d11-d01*d01
 if den<=1e-18:return None
 v=(d11*d20-d01*d21)/den;w=(d00*d21-d01*d20)/den
 weights=(1-v-w,v,w)
 q=np.array([uv[i] for i in ut[index]],dtype=np.float64)
 if np.max(np.ptp(q,axis=0))>.30:return None
 mapped=np.array(weights)@q
 # Conservative blend away from uncertain mappings, especially ear and neck.
 conf=max(0.,1-dist/.022)*max(0.,min(1.,(normal.dot(Vector(n))+.15)/.65))
 return float(mapped[0]),float(mapped[1]),float(conf)
mapped=np.zeros((SIZE,SIZE,3),np.float32);coords=np.zeros((SIZE,SIZE,4),np.float32)
mask=np.zeros((SIZE,SIZE),bool)
total=ok=0
for f in packs:
 m=json.loads(base64.b64decode(json.load(open(f))['mesh']))
 vertices=np.asarray(m['vertices'],dtype=np.float32)
 for sub in m['submeshes']:
  if sub['material']!=1:continue
  ids=np.array(m['indices'][sub['indexStart']:sub['indexStart']+sub['indexCount']]).reshape(-1,3)
  cache={}
  for vi in np.unique(ids):
   row=vertices[vi];cache[vi]=project(row[:3],row[3:6]);total+=1;ok+=cache[vi] is not None
  for face in ids:
   if any(cache[i] is None for i in face):continue
   v=vertices[face];duv=np.asarray([cache[i] for i in face],dtype=np.float32)
   if np.max(np.ptp(duv[:,:2],axis=0))>.13:continue
   a,b,c=v[:,6:8]*SIZE-.5
   low=np.maximum(0,np.ceil(np.minimum(np.minimum(a,b),c)).astype(int));high=np.minimum(SIZE-1,np.floor(np.maximum(np.maximum(a,b),c)).astype(int))
   if np.any(high<low):continue
   d=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
   if abs(d)<1e-7:continue
   xx,yy=np.meshgrid(np.arange(low[0],high[0]+1),np.arange(low[1],high[1]+1))
   w0=((b[1]-c[1])*(xx-c[0])+(c[0]-b[0])*(yy-c[1]))/d
   w1=((c[1]-a[1])*(xx-c[0])+(a[0]-c[0])*(yy-c[1]))/d
   w2=1-w0-w1;inside=(w0>=-1e-4)&(w1>=-1e-4)&(w2>=-1e-4)
   if not inside.any():continue
   weight=np.stack([w0[inside],w1[inside],w2[inside]],axis=1)
   iy,ix=yy[inside],xx[inside];mapped[iy,ix]=weight@duv
   coords[iy,ix]=weight@v[:,[0,1,2,5]];mask[iy,ix]=True
# Raw existing baked map was 1k; bilinear upscale only for original fallback.
raw=np.fromfile(args.base_rgba,np.uint8).reshape(SIZE,SIZE,4)
donor=np.fromfile(args.donor_rgba,np.uint8).reshape(SOURCE,SOURCE,4)
def lin(a):
 a=a.astype(np.float32)/255
 return np.where(a<=.04045,a/12.92,((a+.055)/1.055)**2.4)
def enc(a):return np.rint(np.clip(np.where(a<=.0031308,12.92*a,1.055*a**(1/2.4)-.055),0,1)*255).astype(np.uint8)
# Only project front-facing face/neck; remain original on ears/back/scalp.
u=np.clip(mapped[:,:,0]*(SOURCE-1),0,SOURCE-1);v=np.clip(mapped[:,:,1]*(SOURCE-1),0,SOURCE-1)
u0=u.astype(np.int32);v0=v.astype(np.int32);u1=np.minimum(u0+1,SOURCE-1);v1=np.minimum(v0+1,SOURCE-1)
fx=(u-u0)[:,:,None];fy=(v-v0)[:,:,None]
sample=(1-fy)*((1-fx)*lin(donor[v0,u0,:3])+fx*lin(donor[v0,u1,:3]))+fy*((1-fx)*lin(donor[v1,u0,:3])+fx*lin(donor[v1,u1,:3]))
def smooth(x):
 x=np.clip(x,0,1);return x*x*(3-2*x)
# Actual face geometry and confidence drive transfer, not image-space guesses.
front=smooth((coords[:,:,2]-.035)/.055)*smooth((coords[:,:,1]-1.42)/.07)
alpha=front*mask*smooth(mapped[:,:,2]/.60)*.86
# Reduce baked donor shadow/landmark mismatch while retaining naturally
# photographed micro-color detail. Smooth confidence across triangle edges.
def blur(a,r):
    def axis(v,ax):
        m=np.moveaxis(v,ax,0)
        q=np.pad(m,((r,r),)+((0,0),)*(m.ndim-1),mode='edge')
        c=np.concatenate([np.zeros_like(q[:1]),np.cumsum(q,axis=0,dtype=np.float32)],axis=0)
        return np.moveaxis((c[2*r+1:]-c[:-(2*r+1)])/(2*r+1),0,ax)
    return axis(axis(a,0),1)
a=alpha.astype(np.float32);a_s=blur(a,18)
low=blur(sample*a[:,:,None],18)/np.maximum(a_s[:,:,None],.025)
base=lin(raw[:,:,:3])
# For lip and nostril topology, do not project another person's semantic
# details. Use the measured hero geometry to locate pigmentation.
x=coords[:,:,0];y=coords[:,:,1];side=np.abs(x)
mouth=np.exp(-(x/.03)**4-((y-1.485)/.013)**4)
eye=np.exp(-((side-.033)/.021)**4-((y-1.551)/.009)**4)
safe=smooth(a_s/.42)*(1-.90*mouth)*(1-.78*eye)*front
texture_detail=np.clip(sample/np.maximum(low,.025),.78,1.22)
low_ratio=np.clip(low/np.maximum(base,.03),.78,1.15)
mix=base*(1+safe[:,:,None]*(.36*(low_ratio-1)+.58*(texture_detail-1)))
lip=np.exp(-(x/.024)**6-((y-(1.484+.0018*np.exp(-((side-.007)/.005)**2)-.003*(side/.024)**2))/.0055)**4)*front
lower_lid=np.exp(-((side-.033)/.015)**4-((y-1.543)/.0028)**2)*front
mix*=np.stack((1-.055*lip-.03*lower_lid,1-.24*lip-.095*lower_lid,1-.19*lip-.07*lower_lid),axis=2)
out=raw.copy();out[:,:,:3]=enc(mix)
with args.output_rgba.open('xb') as f:out.tofile(f)
print('TRANSFER',ok,total,int(mask.sum()),'strong',int((alpha>.6).sum()),'alpha max',float(alpha.max()))
