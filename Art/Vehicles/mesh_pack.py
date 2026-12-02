"""Triangle and material pack writer for the original Sagar yard vehicles."""
import json
import math

def unit(v):
    length=math.sqrt(sum(q*q for q in v))
    return tuple(q/length for q in v)

def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])

class Mesh:
    def __init__(self):
        self.vertices=[]; self.faces={}; self.lookup={}
    def face(self,points,mat,normal=None,uv=None):
        u,v=([q-p for p,q in zip(points[0],points[i])] for i in (1,2))
        n=unit(cross(u,v))
        if normal and sum(a*b for a,b in zip(n,normal))<0:
            points=points[::-1]; uv=uv[::-1] if uv else None; n=tuple(-a for a in n)
        ids=[]
        for p,tex in zip(points,uv or [(0,0)]*len(points)):
            key=tuple(round(a,6) for a in (*p,*n,*tex))
            if key not in self.lookup:
                self.lookup[key]=len(self.vertices);self.vertices.append(key)
            ids.append(self.lookup[key])
        idx=self.faces.setdefault(mat,[])
        for i in range(1,len(ids)-1): idx.extend([ids[0],ids[i],ids[i+1]])
    def box(self,center,extent,material):
        x,y,z=center; w,h,d=[q*.5 for q in extent]
        p=[(x+i*w,y+j*h,z+k*d) for k in (-1,1) for j in (-1,1) for i in (-1,1)]
        for ids,n in [((0,2,3,1),(0,0,-1)),((4,5,7,6),(0,0,1)),((0,4,6,2),(-1,0,0)),
                      ((1,3,7,5),(1,0,0)),((2,6,7,3),(0,1,0)),((0,1,5,4),(0,-1,0))]:
            self.face([p[i] for i in ids],material,n)
    def save(self, path, surfaces, textures=None):
        indices=[];groups=[];materials=[]
        for m,faces in sorted(self.faces.items()):
            groups.append(dict(indexStart=len(indices),indexCount=len(faces),material=m));indices.extend(faces)
            color,metal,rough=surfaces[m]
            surface=dict(id=m,linearColor=color,metallicRoughness=dict(metallic=metal,roughness=rough))
            if textures and m in textures: surface['baseColor']=textures[m]
            materials.append(surface)
        assert len(self.vertices)<=4096 and len(indices)<=12288
        path.write_text(json.dumps(dict(version=5,vertices=self.vertices,indices=indices,
                                        materials=materials,submeshes=groups),separators=(',',':'))+'\n')
