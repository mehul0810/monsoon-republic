"""Original role equipment in the V14 derivative's metre, Y-up bind space."""
from math import cos, sin, tau
from mathutils import Vector


def fit_workwear(name, vertices, indices, materials, submeshes):
    body = list(vertices)
    height = max(v[1] for v in body)
    bindings = {}
    colors = {"canvas": (.19,.30,.26), "ochre": (.52,.32,.13), "plum": (.32,.18,.26),
              "leather": (.24,.14,.085), "webbing": (.13,.14,.125), "metal": (.48,.44,.32),
              "safety": (.79,.47,.15), "denim": (.22,.30,.38)}
    def mesh(points, faces, pigment, bone):
        first = len(indices)
        for face in faces:
            a,b,c = (Vector(points[i]) for i in face[:3])
            normal = (b-a).cross(c-a).normalized()
            base = len(vertices)
            for i in face:
                vertices.append([*points[i],*normal,0,0])
                bindings[len(vertices)-1] = bone
            indices.extend([base,base+1,base+2])
            if len(face)==4:
                indices.extend([base,base+2,base+3])
        mat = dict(linearColor=list(colors[pigment]),metallicRoughness=dict(
            metallic=.54 if pigment=="metal" else 0,roughness=.43 if pigment=="metal" else .83))
        for j, old in enumerate(materials):
            if old.get("linearColor")==mat["linearColor"] and old.get("metallicRoughness")==mat["metallicRoughness"]:
                break
        else:
            j=len(materials);mat["id"]=j;materials.append(mat)
        submeshes.append(dict(indexStart=first,indexCount=len(indices)-first,material=j))

    def envelope(y):
        section=[v for v in body if abs(v[1]-height*y)<.05 and abs(v[0])<.14]
        if not section: section=[v for v in body if abs(v[1]-height*y)<.10]
        return min(v[2] for v in section),max(v[2] for v in section)

    def pouch(x,y,z,w,h,d,pigment,bone="pelvis"):
        points=[]
        for fraction,r in [(0,.83),(.09,1),(.83,1),(1,.82)]:
            for i in range(8):
                a=tau*i/8
                points.append((x+cos(a)*w*r/2,y+h*fraction,z+sin(a)*d*r/2))
        faces=[(j*8+i,(j+1)*8+i,(j+1)*8+(i+1)%8,j*8+(i+1)%8)
               for j in range(3) for i in range(8)]
        points.append((x,y+h,z))
        faces += [(24+i,32,24+(i+1)%8) for i in range(8)]
        mesh(points,faces,pigment,bone)

    def strap(x0,y0,x1,y1,width,pigment,bone="chest"):
        points=[]
        for i in range(8):
            t=i/7
            y=y0+(y1-y0)*t
            x=x0+(x1-x0)*t
            _,front=envelope(y)
            z=front+.016
            points.extend([(x-width/2,y*height,z),(x+width/2,y*height,z)])
        mesh(points,[(i,i+1,i+3,i+2) for i in range(0,14,2)],pigment,bone)

    front=envelope(.57)[1]
    if name=="Idris":
        for x in [-.105,.105]:
            strap(x,.57,x*.79,.82,.054,"safety")
        pouch(-.12,height*.51,front,.14,.12,.07,"webbing")
    elif name=="Omar":
        rear=envelope(.69)[0]
        pouch(0,height*.55,rear-.09,.37,.43,.23,"ochre","chest")
        pouch(0,height*.60,rear-.21,.25,.14,.075,"canvas","chest")
        for x in [-.12,.12]: strap(x,.56,x*.79,.83,.046,"webbing")
    elif name=="Mahesh":
        for i in range(3):
            pouch(-.11+i*.107,height*.49,front+.012,.099,.145,.072,"leather")
        pouch(0,height*.566,front+.028,.052,.031,.038,"metal")
    elif name=="Bisi":
        strap(-.09,.57,-.068,.80,.030,"canvas");strap(.09,.57,.068,.80,.030,"canvas")
        pouch(0,height*.50,front+.018,.30,.24,.066,"canvas")
        pouch(.085,height*.52,front+.052,.082,.09,.045,"ochre")
    else:
        pigment={"Elena":"denim","Lin":"plum","Sofia":"ochre"}[name]
        strap(-.108,.82,.128,.57,.034,"webbing")
        width={"Elena":.27,"Lin":.21,"Sofia":.17}[name]
        pouch(.12,height*.48,front+.014,width,.18,.10,pigment)
        pouch(.12,height*.545,front+.067,width*.87,.035,.026,"leather")
    return bindings
