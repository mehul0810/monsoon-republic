"""Assemble the two baked V14 residents and the Varsha Quarter lanes in AEGIS v5."""
import base64
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STUDY = ROOT/"Art/Characters/v14-street"
OUTPUT = ROOT/"Assets/District/varsha.mesh.json"


def build():
    original = json.loads((ROOT/"Assets/Environment/route-decoration.mesh.json").read_text())
    vertices, indices = original["vertices"], original["indices"]
    materials = [dict(id=0, linearColor=original["linearColor"], baseColor=original["baseColor"])]
    submeshes = [dict(indexStart=0, indexCount=len(indices), material=0)]

    def material(data):
        for item in materials:
            if all(item.get(k) == v for k, v in data.items()) and set(item) == set(data) | {"id"}:
                return item["id"]
        materials.append(dict(id=len(materials), **data))
        return materials[-1]["id"]

    def append_indices(items, mat):
        start = len(indices)
        indices.extend(items)
        if submeshes[-1]["material"] == mat:
            submeshes[-1]["indexCount"] += len(items)
        else:
            submeshes.append(dict(indexStart=start,indexCount=len(items),material=mat))

    for placement in json.loads((STUDY/"placements.json").read_text()):
        mesh = json.loads((STUDY/(placement["actor"]+".mesh.json")).read_text())
        angle = math.radians(placement["headingDegrees"])
        c,s = math.cos(angle),math.sin(angle)
        offset = len(vertices)
        for x,y,z,nx,ny,nz,u,v in mesh["vertices"]:
            vertices.append([round(x*c+z*s+placement["x"],5),round(y+placement["base"],5),
                             round(-x*s+z*c+placement["z"],5),round(nx*c+nz*s,5),ny,
                             round(-nx*s+nz*c,5),u,v])
        mapping = {m["id"]:material({k:v for k,v in m.items() if k != "id"}) for m in mesh["materials"]}
        for draw in mesh["submeshes"]:
            i,n = draw["indexStart"],draw["indexCount"]
            append_indices([offset+v for v in mesh["indices"][i:i+n]],mapping[draw["material"]])

    def quad(corners, normal, mat):
        i = len(vertices)
        for p,uv in zip(corners,[(0,1),(1,1),(1,0),(0,0)]):
            vertices.append([*p,*normal,*uv])
        append_indices([i,i+1,i+2,i,i+2,i+3],mat)

    def paving(x1,x2,z1,z2,h,mat):
        quad([(x1,h,z1),(x1,h,z2),(x2,h,z2),(x2,h,z1)],(0,1,0),mat)

    def surface(rgb, roughness, metallic=0):
        return material(dict(linearColor=rgb,metallicRoughness=dict(metallic=metallic,roughness=roughness)))

    asphalt = surface([.092,.094,.088],.78)
    for lo,hi in [(-120,-9.46),(9.46,120)]:
        for z in [-95,-63,26,80]:
            paving(lo,hi,z-3.2,z+3.2,.018,asphalt)
    for x in [-65,65]:
        paving(x-3.1,x+3.1,-121,121,.020,asphalt)
    stone = surface([.31,.27,.21],.91)
    for x in [-65,65]:
        for side in [-1,1]:
            edge=x+side*3.9
            for lo,hi in [(-120,-98.4),(-91.6,-66.4),(-59.6,22.6),(29.4,76.6),(83.4,121)]:
                paving(edge-.74,edge+.74,lo,hi,.035,stone)
    iron = surface([.054,.059,.054],.48,.55)
    for z in [-26,-4,5,31]:
        paving(7.17,7.51,z-.37,z+.37,.039,iron)
    slot = surface([.013,.017,.018],.85)
    for z in [-26,-4,5,31]:
        for i in range(6):
            at = z-.27+i*.107
            paving(7.205,7.475,at-.024,at+.024,.04,slot)
    # Original hand-lettered enamel nameboard facing west along the shop approach.
    letters = {
        'V':['101','101','101','101','010'],'A':['010','101','111','101','101'],
        'R':['110','101','110','101','101'],'S':['111','100','111','001','111'],
        'H':['101','101','111','101','101'],'T':['111','010','010','010','010'],
        'E':['111','100','110','100','111'],' ':['000']*5}
    w,h=128,24
    pixels=bytearray([25,57,54,255])*(w*h)
    for py in (1,h-2):
        for px in range(2,w-2):
            i=4*(py*w+px)
            pixels[i:i+4]=bytes([196,162,99,255])
    for k,ch in enumerate("VARSHA TEA"):
        for row,line in enumerate(letters[ch]):
            for col,value in enumerate(line):
                if value=="1":
                    for j in range(2):
                        for i in range(2):
                            addr=4*((7+2*row+j)*w+25+8*k+2*col+i)
                            pixels[addr:addr+4]=bytes([237,221,177,255])
    sign=material(dict(linearColor=[1,1,1],baseColor=dict(width=w,height=h,
                  srgbRGBA=base64.b64encode(pixels).decode())))
    quad([(9.46,1.68,2.05),(9.46,1.68,4.55),(9.46,2.16,4.55),(9.46,2.16,2.05)],(-1,0,0),sign)
    # Fittings stay within 0.3 m of the interior wall, outside the accessible
    # player-center area. The jamb and the approach remain clear.
    timber = surface([.18,.104,.051],.76)
    porcelain = surface([.56,.51,.39],.45)
    def facing(x, bottom, top, left, right, mat):
        quad([(x,bottom,left),(x,bottom,right),(x,top,right),(x,top,left)],(-1,0,0),mat)
    for y in [.89,1.54,2.19]:
        facing(21.46,y-.042,y,2.4,8.9,timber)
        paving(21.46,21.76,2.4,8.9,y,timber)
    # Enamel tea caddies. A rolled rim, lid and pale label pick up the room light.
    for row,height in enumerate([.89,1.54]):
        for col in range(6):
            z=3.1+col*.89+.09*(row%2)
            top=height+.27+.055*((row+col)%3)
            facing(21.50,height,top,z,z+.33,iron)
            facing(21.485,top-.034,top+.012,z-.012,z+.342,porcelain)
            facing(21.482,height+.065,top-.082,z+.044,z+.284,porcelain)
    # Flush recessed display surrounds sit on the blank portion of the street wall.
    glass = surface([.062,.12,.115],.28)
    for left,right in [(.72,1.84),(9.40,10.56)]:
        facing(9.477,.77,2.35,left-.065,right+.065,timber)
        facing(9.466,.84,2.28,left,right,glass)
        facing(9.458,.84,2.28,(left+right)/2-.023,(left+right)/2+.023,timber)
        facing(9.455,1.85,1.89,left,right,timber)
        paving(9.33,9.49,left-.10,right+.10,.79,stone)
    # Shallow irregular wet patches collect near the drains on the existing crown.
    water = surface([.068,.082,.083],.17)
    for x,z,rx,rz in [(7.20,4.85,.38,1.22),(7.24,-4.32,.24,.92),
                       (7.19,-25.8,.34,1.45),(-7.2,-22,.30,1.12)]:
        start=len(vertices)
        vertices.append([x,.038,z,0,1,0,0,0])
        for j,r in enumerate([1,.77,1,.82,.91,.64,1,.84]):
            angle=2*math.pi*j/8
            vertices.append([round(x+rx*r*math.cos(angle),4),.038,
                             round(z+rz*r*math.sin(angle),4),0,1,0,0,0])
        append_indices([idx for j in range(8) for idx in (start,start+1+(j+1)%8,start+1+j)],water)
    # All district materials are opaque. Group their index ranges offline so
    # repeated tins, kerbs and garment pieces cost just one draw per material.
    grouped = [[] for _ in materials]
    for draw in submeshes:
        start, count = draw["indexStart"], draw["indexCount"]
        grouped[draw["material"]].extend(indices[start:start+count])
    indices, submeshes = [], []
    for mat, group in enumerate(grouped):
        submeshes.append(dict(indexStart=len(indices), indexCount=len(group), material=mat))
        indices.extend(group)
    if len(indices)>12288 or len(vertices)>4096 or len(materials)>16 or len(submeshes)>64:
        raise ValueError((len(vertices),len(indices),len(materials),len(submeshes)))
    encoded=json.dumps(dict(version=5,vertices=vertices,indices=indices,materials=materials,
                            submeshes=submeshes),separators=(",",":"))+"\n"
    if len(encoded)>768*1024:
        raise ValueError("Scene pack too large")
    OUTPUT.write_text(encoded)
    print(len(vertices),"vertices",len(indices)//3,"triangles",len(materials),"materials",len(submeshes),"draws")


if __name__=="__main__":
    build()
