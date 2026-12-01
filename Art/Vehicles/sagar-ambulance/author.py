"""Original Sagar Harbour response van. Game space is metres, +Y up and -Z forward."""
import argparse
import base64
import json
import math
from pathlib import Path

WHITE, BLUE, ORANGE, SEAL, RUBBER, GLASS, STEEL, LENS, RED, BEACON, LETTERS = range(11)
# Linear pigment, metalness, perceptual roughness.
SURFACES = [
    ((.79,.80,.75),.12,.31), ((.014,.30,.29),.13,.34), ((.89,.215,.025),.08,.32),
    ((.022,.028,.032),.02,.53), ((.028,.030,.031),0,.87), ((.062,.134,.155),.12,.13),
    ((.43,.47,.46),.83,.30), ((.74,.81,.82),.14,.20), ((.48,.026,.016),.05,.20),
    ((.018,.18,.50),.08,.19), ((1,1,1),0,.57)]
FRONT, REAR, AXLE_X, TYRE = -1.57, 1.68, .90, .375
STATIONS = [(-2.72,.83,1.01),(-2.63,.929,1.09),(-2.42,.985,1.17),(-1.87,1.012,1.33),
            (-1.78,1.014,1.39),(-.97,1.018,2.20),(-.88,1.018,2.28),(-.58,1.018,2.48),
            (-.33,1.018,2.51),(2.32,1.018,2.51),(2.52,1.008,2.47),(2.64,.972,2.39)]

def profile(z, index):
    for a,b in zip(STATIONS,STATIONS[1:]):
        if z <= b[0]:
            return a[index]+(b[index]-a[index])*(z-a[0])/(b[0]-a[0])
    return STATIONS[-1][index]

def unit(v):
    length=math.sqrt(sum(q*q for q in v))
    return tuple(q/length for q in v)

def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])

def glyph_texture():
    # Original hand-lettered wordmark, neutral cream backing, no protected medical symbol.
    glyphs={'S':'01111 10000 01110 00001 11110','A':'01110 10001 11111 10001 10001',
            'G':'01111 10000 10111 10001 01110','R':'11110 10001 11110 10100 10010',
            'M':'10001 11011 10101 10001 10001','E':'11111 10000 11110 10000 11111',
            'D':'11110 10001 10001 10001 11110','I':'111 010 010 010 111',
            'C':'01111 10000 10000 10000 01111','L':'10000 10000 10000 10000 11111'}
    w,h=128,24
    data=bytearray(bytes((230,231,223,255))*(w*h))
    for word,y in [('SAGAR',14),('MEDICAL',2)]:
        left=6
        for ch in word:
            rows=glyphs[ch].split()
            for j,row in enumerate(reversed(rows)):
                for i,bit in enumerate(row):
                    if bit=='1':
                        for dy in range(2):
                            for dx in range(2):
                                k=4*((y+2*j+dy)*w+left+2*i+dx)
                                data[k:k+4]=bytes((19,70,74,255))
            left+=2*(len(rows[0])+1)
    return dict(width=w,height=h,srgbRGBA=base64.b64encode(data).decode())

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
    def save(self,path):
        indices=[];groups=[];materials=[]
        for m,faces in sorted(self.faces.items()):
            groups.append(dict(indexStart=len(indices),indexCount=len(faces),material=m));indices.extend(faces)
            color,metal,rough=SURFACES[m]
            surface=dict(id=m,linearColor=color,metallicRoughness=dict(metallic=metal,roughness=rough))
            if m==LETTERS: surface['baseColor']=glyph_texture()
            materials.append(surface)
        assert len(self.vertices)<=4096 and len(indices)<=12288
        path.write_text(json.dumps(dict(version=5,vertices=self.vertices,indices=indices,
                                        materials=materials,submeshes=groups),separators=(',',':'))+'\n')

def sill(z):
    r=.429
    return max([.375]+[.375+math.sqrt(max(0,r*r-(z-axle)**2))
                         for axle in (FRONT,REAR) if abs(z-axle)<r])

def side(z,y,sign,offset=0):
    w=profile(z,1);h=profile(z,2)
    return (sign*(w-.065*max(0,y-1.25)+offset),y,z)

def body():
    m=Mesh()
    sections={k[0] for k in STATIONS}
    for axle in (FRONT,REAR):
        sections.update(round(axle+.429*math.cos(math.pi*i/16),6) for i in range(17))
    sections=sorted(sections)
    def roof(z,s):
        h=profile(z,2);w=abs(side(z,h-.13,1)[0])
        return (s*w,h-.13*(abs(s)**8),z)
    across=[-1,-.92,-.83,-.58,0,.58,.83,.92,1]
    for a,b in zip(sections,sections[1:]):
        for sign in (-1,1):
            def belt(z): return .90+.17*min(1,max(0,(z+.52)/.63))
            def cuts(z):
                top=profile(z,2)-.13; stripe=min(belt(z),top-.10)
                return [sill(z),sill(z)+min(.065,(stripe-.055-sill(z))*.42),stripe-.055,stripe,top]
            for j,mat in enumerate([SEAL,BLUE,ORANGE,WHITE]):
                m.face([side(a,cuts(a)[j],sign),side(b,cuts(b)[j],sign),
                        side(b,cuts(b)[j+1],sign),side(a,cuts(a)[j+1],sign)],mat,(sign,0,0))
    # Only the sill follows the arches. Upper stampings span their own stations.
    for left,right in zip(STATIONS, STATIONS[1:]):
        a,b=left[0],right[0]
        for l,r in zip(across,across[1:]):
            windshield=a>=-1.78 and b<=-.97 and l>=-.83 and r<=.83
            gasket=a>=-1.87 and b<=-.88 and l>=-.92 and r<=.92
            m.face([roof(a,l),roof(b,l),roof(b,r),roof(a,r)],GLASS if windshield else SEAL if gasket else WHITE,(0,1,0))
    for z,sign in [(sections[0],-1),(sections[-1],1)]:
        for l,r in zip(across,across[1:]):
            m.face([(l*profile(z,1),.375,z),(r*profile(z,1),.375,z),roof(z,r),roof(z,l)],WHITE,(0,0,sign))
    m.box((0,.402,-.005),(1.52,.09,5.12),SEAL)
    # Wheel tubs darken the gap and turn back to the chassis, clear of the rubber.
    for sign in (-1,1):
        for axle in (FRONT,REAR):
            for i in range(16):
                a=math.pi*i/16; b=math.pi*(i+1)/16
                def arch(angle):
                    z=axle+.429*math.cos(angle); y=TYRE+.429*math.sin(angle)
                    return side(z,y,sign)
                edge,next_edge=arch(a),arch(b)
                m.face([edge,next_edge,(sign*.75,*next_edge[1:]),(sign*.75,*edge[1:])],SEAL)
    # Blades rest on the actual curved windscreen, outside the rubber gasket.
    for sign in (-1,1):
        def blade(u,z):
            x,y,q=roof(z,u*sign)
            return (x,y+.006,q-.008)
        m.face([blade(.08,-1.70),blade(.70,-1.58),blade(.70,-1.562),blade(.08,-1.682)],SEAL,(0,1,-1))

    # Cab and patient windows sit inside a pressed reveal and continuous rubber seal.
    for sign in (-1,1):
        def panel(coords,mat,gap):
            m.face([side(z,y,sign,gap) for z,y in coords],mat,(sign,0,0))
        def window(coords):
            panel(coords,SEAL,.009)
            cz=sum(z for z,y in coords)/len(coords);cy=sum(y for z,y in coords)/len(coords)
            panel([(cz+.95*(z-cz),cy+.905*(y-cy)) for z,y in coords],GLASS,.013)
        window([(-1.61,1.38),(-.88,2.105),(-.42,2.105),(-.42,1.38)])
        for za,zb in [(-.25,.85),(.91,2.32)]:
            window([(za,1.49),(za+.025,2.147),(zb-.035,2.147),(zb,1.49)])
        for z in (-.34,1.05,2.43):
            panel([(z-.007,.48),(z-.007,2.26),(z+.007,2.26),(z+.007,.48)],SEAL,.017)
        for z in (-.52,-.10):
            m.box(side(z,1.29,sign,.032),(.048,.038,.156),SEAL)
        m.box((sign*1.055,1.42,-1.33),(.18,.054,.07),SEAL)
        m.box((sign*1.156,1.48,-1.32),(.128,.20,.155),SEAL)
        m.box((sign*1.156,1.48,-1.238),(.098,.158,.012),GLASS)
        # Readable from both sides. Outward-facing text needs reversed local Z on the right.
        zs=(1.09,2.22) if sign<0 else (2.22,1.09)
        pts=[side(z,y,sign,.022) for z,y in [(zs[0],1.135),(zs[1],1.135),(zs[1],1.39),(zs[0],1.39)]]
        m.face(pts,LETTERS,(sign,0,0),[(0,0),(1,0),(1,1),(0,1)])
        m.box((sign*.91,.297,.50),(.16,.068,.95),SEAL)
        for z in (-.45,1.39):
            m.box((sign*(profile(z,1)+.015),.845,z),(.025,.052,.085),ORANGE)
    m.box((0,.44,-2.705),(1.82,.205,.12),SEAL)
    m.box((0,.772,-2.73),(1.055,.265,.035),SEAL)
    for y in (.705,.774,.843): m.box((0,y,-2.755),(.98,.016,.018),STEEL)
    for sign in (-1,1):
        # Taper each lamp into the fender. A dark reveal separates the lenses.
        def lamp(points,z,mat):
            m.face([(sign*x,y,z+.055*(x-.48)) for x,y in points],mat,(0,0,-1))
        lamp([(.464,.826),(.835,.851),(.884,.993),(.512,.959)],-2.755,SEAL)
        lamp([(.491,.846),(.661,.858),(.677,.929),(.521,.920)],-2.762,LENS)
        lamp([(.691,.861),(.822,.869),(.848,.945),(.708,.935)],-2.763,LENS)
        lamp([(.516,.938),(.843,.963),(.853,.977),(.521,.954)],-2.763,ORANGE)
        m.box((sign*.68,.51,-2.771),(.17,.046,.014),LENS)
        m.box((sign*.85,1.28,2.652),(.132,.42,.035),SEAL)
        for y,mat in [(1.15,RED),(1.28,LENS),(1.41,RED)]:
            m.box((sign*.85,y,2.677),(.102,.111,.025),mat)
        m.box((sign*.429,1.82,2.655),(.72,.49,.02),SEAL)
        m.box((sign*.429,1.82,2.67),(.65,.414,.02),GLASS)
        m.box((sign*.436,1.035,2.655),(.83,.10,.019),ORANGE)
        m.box((sign*.436,.85,2.655),(.83,.24,.019),BLUE)
    m.box((0,1.43,2.656),(.017,1.84,.025),SEAL)
    m.box((.146,1.19,2.684),(.18,.041,.042),SEAL)
    m.box((0,.37,2.694),(1.85,.116,.185),SEAL)
    for z in (-.37,1.82):
        m.box((0,2.55,z),(1.25,.076,.222),SEAL)
        for sign in (-1,1):
            color=BEACON if sign>0 else ORANGE
            for lens in (0,1,2):
                m.box((sign*(.296+.124*lens),2.604,z),(.115,.064,.170),color)
            m.box((sign*.42,2.645,z),(.382,.030,.18),SEAL)
    m.box((0,2.565,.79),(.62,.11,.67),WHITE)
    for z in (.62,.72,.82,.92): m.box((0,2.625,z),(.46,.011,.035),SEAL)
    return m

def wheel():
    m=Mesh()
    # Closed utility wheel, shallow dish and recessed black ventilation slots.
    rings=[(-.117,.01,SEAL),(-.117,.23,STEEL),(-.118,.27,RUBBER),(-.096,.353,RUBBER),
           (-.063,TYRE,RUBBER),(.063,TYRE,RUBBER),(.096,.353,RUBBER),(.118,.27,RUBBER),
           (.117,.24,STEEL),(.124,.196,STEEL),(.101,.151,STEEL),(.133,.089,STEEL),(.133,.01,STEEL)]
    def pt(x,r,a): return (x,r*math.cos(a),r*math.sin(a))
    for j in range(32):
        a=math.tau*j/32;b=math.tau*(j+1)/32
        for k,(lo,hi) in enumerate(zip(rings,rings[1:])):
            mat=SEAL if k==9 and j%4 in (1,2) else hi[2]
            m.face([pt(lo[0],lo[1],a),pt(lo[0],lo[1],b),pt(hi[0],hi[1],b),pt(hi[0],hi[1],a)],mat)
    for j in range(6):
        angle=math.tau*j/6
        cy,cz=.112*math.cos(angle),.112*math.sin(angle)
        m.face([(.132,cy+.014*math.cos(k*math.pi/3),cz+.014*math.sin(k*math.pi/3))
                for k in range(6)],STEEL,(1,0,0))
    for x in (-.117,.133):
        for j in range(32):
            a,b=math.tau*j/32,math.tau*(j+1)/32
            m.face([pt(x,.01,a),pt(x,.01,b),(x,0,0)],STEEL,(math.copysign(1,x),0,0))
    return m

def write(out):
    out.mkdir(parents=True,exist_ok=True)
    body().save(out/'body.mesh.json'); wheel().save(out/'wheel.mesh.json')
    # Contact box includes tyres, bumpers, rear step and roof fittings. Use the
    # all-parts clearance envelope when reserving a parking bay or passing width.
    catalog=dict(id='sagar-harbour-medical-04',role='parked ambulance study',noseAxis='-Z',
                 body='body.mesh.json',wheel='wheel.mesh.json',wheelRadius=TYRE,
                 proposedParkXZ=[2165,416],
                 wheels=[[s*AXLE_X,TYRE,z] for z in (FRONT,REAR) for s in (-1,1)],
                 contactBox=dict(min=[-1.033,0,-2.778],max=[1.033,2.66,2.7865]),
                 clearanceBox=dict(min=[-1.22,0,-2.779],max=[1.22,2.66,2.787]))
    (out/'catalog.json').write_text(json.dumps(catalog,indent=2)+'\n')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    write(parser.parse_args().output)
