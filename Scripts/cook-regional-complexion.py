"""Bake modest anatomical pigment/roughness variation into the admitted donor UVs.

Coordinates come from the existing cooked, authorized face mesh. This is a
deterministic procedural refinement of the donor textures, not a portrait scan
or a replacement for individualized source anatomy. Use Blender's bundled
Python (NumPy); no external downloads. Run after cook-regional-skin.py.
"""
import argparse, base64, json
from pathlib import Path
import numpy as np

SIZE=1024
# Anchor the original Kavya face's authored landmarks (see the existing
# build-kavya-complexion.py), and scale Idris to his measured eye/head extent.
DONORS={"kavya":(1.552,1.,1.),"idris":(1.663,1.12,1.10)}

def rasterize(directory, donor):
    manifest=json.loads((directory/"manifest.json").read_text())
    coords=np.zeros((SIZE,SIZE,4),dtype=np.float32)
    mask=np.zeros((SIZE,SIZE),dtype=bool)
    for name in manifest["actors"][donor]["parts"]:
        pack=json.loads((directory/name).read_text())
        mesh=json.loads(base64.b64decode(pack["mesh"]))
        verts=np.asarray(mesh["vertices"],dtype=np.float32)
        for sub in mesh["submeshes"]:
            if sub["material"]!=1:continue
            ids=mesh["indices"][sub["indexStart"]:sub["indexStart"]+sub["indexCount"]]
            for vi in np.asarray(ids).reshape(-1,3):
                t=verts[vi]
                uv=t[:,6:8]*SIZE-.5
                low=np.maximum(0,np.ceil(uv.min(axis=0)).astype(int))
                high=np.minimum(SIZE-1,np.floor(uv.max(axis=0)).astype(int))
                if np.any(high<low):continue
                a,b,c=uv
                d=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
                if abs(d)<1e-7:continue
                xx,yy=np.meshgrid(np.arange(low[0],high[0]+1),np.arange(low[1],high[1]+1))
                w0=((b[1]-c[1])*(xx-c[0])+(c[0]-b[0])*(yy-c[1]))/d
                w1=((c[1]-a[1])*(xx-c[0])+(a[0]-c[0])*(yy-c[1]))/d
                w2=1-w0-w1
                inside=(w0>=-1e-4)&(w1>=-1e-4)&(w2>=-1e-4)
                if not inside.any():continue
                weights=np.stack([w0[inside],w1[inside],w2[inside]],axis=1)
                data=weights@t[:,[0,1,2,5]]
                iy,ix=yy[inside],xx[inside]
                coords[iy,ix]=data;mask[iy,ix]=True
    if int(mask.sum())<SIZE*SIZE*.10:raise ValueError("Missing head UV coverage")
    # Extend interpolated coordinates across tiny holes/padding, but never
    # bridge more than two pixels. Preserve the original atlas elsewhere.
    for _ in range(2):
        p=np.pad(coords,((1,1),(1,1),(0,0)),mode="edge")
        m=np.pad(mask,1,constant_values=False)
        accum=np.zeros_like(coords); count=np.zeros_like(mask,dtype=np.float32)
        for dy,dx in ((0,1),(2,1),(1,0),(1,2)):
            n=m[dy:dy+SIZE,dx:dx+SIZE]
            accum+=p[dy:dy+SIZE,dx:dx+SIZE]*n[:,:,None];count+=n
        fill=(~mask)&(count>0)
        coords[fill]=accum[fill]/count[fill,None];mask|=fill
    return coords,mask

def smooth(t):
    t=np.clip(t,0,1);return t*t*(3-2*t)

def bake(directory, maps, out, donor):
    coords,covered=rasterize(directory,donor)
    eye,sx,sy=DONORS[donor]
    x=coords[:,:,0]/sx;y=1.552+(coords[:,:,1]-eye)/sy
    z=coords[:,:,2]/sx; nz=coords[:,:,3];side=np.abs(x)
    front=smooth((z-.066)/.045)*(.48+.52*smooth((nz+.08)/.85))*covered
    def oval(cx,cy,rx,ry):
        return np.exp(-((side-cx)/rx)**2-((y-cy)/ry)**2)
    cheek=oval(.049,1.506,.025,.023)
    orbit=oval(.031,1.548,.020,.011)
    lower=oval(.031,1.534,.022,.0038)
    nose=oval(0.,1.509,.016,.025)
    nostril=oval(.010,1.501,.0034,.0022)
    corner=oval(.024,1.477,.0045,.0038)
    arch=1.479+.0026*np.exp(-((side-.007)/.005)**2)-.004*(side/.023)**2
    lip=np.exp(-(x/.024)**4-((y-arch)/.0062)**2)
    lip_part=np.exp(-(x/.024)**4-((y-(arch-.0018))/.0016)**2)
    philtrum=oval(.001,1.488,.003,.006)
    chin=oval(.006,1.463,.016,.0045)
    # Pigment is deliberately restrained and tied to measured face landmarks
    # rather than painted highlights. Add subtle deterministic variation in
    # linear color and roughness; this is not manufactured facial detail.
    fine=.012*np.sin(1991*x+14*np.cos(86*y))*np.cos(1649*y+221*x)
    shade=1+front*(-.18*lip_part-.20*nostril-.063*corner-.055*lower-.04*philtrum-.035*chin+fine)
    pigment=np.stack([1+front*(.11*cheek+.115*lip-.09*orbit),
                      1+front*(-.095*cheek-.245*lip-.15*orbit),
                      1+front*(-.085*cheek-.14*lip-.12*orbit)],axis=2)
    prefix="regional-"+donor+"-skin-head-"
    def load(chan):
        data=np.fromfile(maps/(prefix+chan+".rgba"),dtype=np.uint8)
        if data.size!=SIZE*SIZE*4:raise ValueError("Unexpected source map")
        return data.reshape(SIZE,SIZE,4)
    base=load("base")
    srgb=base[:,:,:3].astype(np.float32)/255
    lin=np.where(srgb<=.04045,srgb/12.92,((srgb+.055)/1.055)**2.4)
    lin=np.clip(lin*pigment*shade[:,:,None],0,1)
    encoded=np.where(lin<=.0031308,lin*12.92,1.055*lin**(1/2.4)-.055)
    result=base.copy();result[:,:,:3]=np.rint(encoded*255).astype(np.uint8)
    result[~covered]=base[~covered]
    result.tofile(out/(prefix+"base.rgba"))
    rough=load("roughness").copy()
    original=rough[:,:,1].astype(np.float32)/255
    delta=front*(-.095*nose-.065*lip-.035*cheek+.025*orbit+fine*.5)
    r=np.clip(original+delta,0,1)
    rough[:,:,1]=np.rint(r*255).astype(np.uint8)
    rough.tofile(out/(prefix+"roughness.rgba"))
    print(donor,"head UV texels",int(covered.sum()),"changed",int(np.any(result!=base,axis=2).sum()))

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("rig_directory",type=Path)
    p.add_argument("base_map_directory",type=Path)
    p.add_argument("output_directory",type=Path)
    a=p.parse_args();a.output_directory.mkdir(parents=True,exist_ok=True)
    if a.base_map_directory.resolve()==a.output_directory.resolve():
        raise SystemExit("Use a separate output directory to avoid cumulative recoloring.")
    for donor in DONORS:bake(a.rig_directory,a.base_map_directory,a.output_directory,donor)
