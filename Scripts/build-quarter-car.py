"""Original unbranded compact hatch and a wheel, in metres (+Y up, nose toward -Z)."""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]/"Assets/District"
PAINT, TRIM, GLASS, LAMP, RED, ALLOY, SEAT, LINER = range(8)
palette=[([.028,.155,.166],.38,.22),([.020,.024,.025],.06,.68),
         ([.095,.19,.21],.05,.12),([.80,.83,.73],.25,.17),
         ([.44,.022,.014],.16,.19),([.40,.43,.42],.82,.29),
         ([.105,.09,.071],0,.89),([.04,.047,.049],0,.83)]

class Shell:
    def __init__(self):
        self.vertices=[]; self.faces={}
    def face(self,points,mat):
        a,b,c=points[:3]
        u=[b[i]-a[i] for i in range(3)];v=[c[i]-a[i] for i in range(3)]
        n=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]
        length=math.sqrt(sum(t*t for t in n))
        if length<.000012:return
        normal=[round(t/length,6) for t in n]
        start=len(self.vertices)
        self.vertices.extend([[*map(lambda t:round(t,5),p),*normal,0,0] for p in points])
        faces=self.faces.setdefault(mat,[])
        for i in range(1,len(points)-1):faces.extend([start,start+i,start+i+1])
    def box(self,x,y,z,w,h,d,mat):
        p=[(x+i*w/2,y+j*h/2,z+k*d/2) for k in [-1,1] for j in [-1,1] for i in [-1,1]]
        for f in [[0,2,3,1],[4,5,7,6],[0,4,6,2],[1,3,7,5],[2,6,7,3],[0,1,5,4]]:
            self.face([p[i] for i in f],mat)
    def save(self,name):
        materials=[];subs=[];idx=[]
        for i,fs in self.faces.items():
            color,metal,rough=palette[i]
            materials.append(dict(id=i,linearColor=color,metallicRoughness=dict(metallic=metal,roughness=rough)))
            subs.append(dict(indexStart=len(idx),indexCount=len(fs),material=i));idx.extend(fs)
        assert len(self.vertices)<=4096 and len(idx)<=12288
        (ROOT/(name+".mesh.json")).write_text(json.dumps(dict(version=5,vertices=self.vertices,
            indices=idx,materials=materials,submeshes=subs),separators=(',',':'))+'\n')

def body():
    car=Shell(); door=Shell()
    # Longitudinal stations follow the rocker and both actual wheel openings.
    stations=sorted(set([-2.14,-2.05,-1.85,-.68,-.30,.43,.94,1.85,2.07,2.14]+[
        round(ctr+.365*math.cos(math.pi*j/10),6) for ctr in [-1.26,1.26] for j in range(11)]))
    def section(z,side):
        end=max(0,(abs(z)-1.75)/.39)
        w=.864-.12*end**1.4
        distance=min(abs(z+1.26),abs(z-1.26))
        low=.31+(math.sqrt(max(0,.365**2-distance**2)) if distance<=.365 else -.06)
        belt=.877-.16*max(0,(-z-.7)/1.44)**1.35-.045*max(0,(z-1.1)/1.04)
        return [(side*(w-.035),low,z),(side*w,max(low+.03,belt-.13),z),(side*(w-.018),belt,z),(side*(w-.065),belt+.034,z)]
    for a,b in zip(stations,stations[1:]):
        for side in [-1,1]:
            left,right=section(a,side),section(b,side)
            outer = door if side==1 and a>=-.68 and b<=.43 else car
            for i in range(3):
                outer.face([left[i],right[i],right[i+1],left[i+1]][::side],PAINT)
            car.face([left[0],(left[0][0]*.84,left[0][1],a),(right[0][0]*.84,right[0][1],b),right[0]][::side],LINER)
        if b<=-.68 or a>=1.26+.365:
            # Crown the bonnet and rear deck: the reflection changes continuously across the width.
            def deck(z, fraction):
                w, y, _ = section(z, 1)[3]
                return (w*fraction, y+.052*(1-fraction*fraction), z)
            for x, xx in zip([-1,-.82,-.52,0,.52,.82],[-.82,-.52,0,.52,.82,1]):
                car.face([deck(a,x),deck(b,x),deck(b,xx),deck(a,xx)],PAINT)
    for z in [-2.14,2.14]:
        a,b=section(z,-1),section(z,1)
        car.face([a[0],b[0],b[3],a[3]],PAINT)
    # Roof and glazed greenhouse with A/B/C pillars and body-colored roof rails.
    rings=[(-.76,.898,.80),(-.18,1.48,.68),(.02,1.52,.67),(.91,1.51,.66),(1.18,1.45,.63),(1.68,.905,.77)]
    for idx,(a,b) in enumerate(zip(rings,rings[1:])):
        za,ya,wa=a;zb,yb,wb=b
        def crown(x, w, y, z):
            return (w*x, y+.045*(1-x*x), z)
        for x, xx in zip([-1,-.84,-.50,0,.50,.84],[-.84,-.50,0,.50,.84,1]):
            car.face([crown(x,wa,ya,za),crown(x,wb,yb,zb),crown(xx,wb,yb,zb),crown(xx,wa,ya,za)],
                     GLASS if idx in (0,4) else PAINT)
    for side in [-1,1]:
        def sideface(poly,mat):
            car.face([(side*x,y,z) for z,y,x in poly][::side],mat)
        if side<0:
            sideface([rings[0],rings[1],rings[2],rings[3],rings[4],rings[5]],GLASS)
        else:
            door.face([(.80,.90,-.70),(.68,1.46,-.17),(.67,1.48,.40),(.815,.90,.40)],GLASS)
            sideface([(.46,.90,.815),(.46,1.50,.67),rings[3],rings[4],rings[5]],GLASS)
        for a,b in [(rings[0],rings[1]),(rings[4],rings[5])]:
            z,y,w=a;q,h,v=b
            sideface([(z-.032,y,w+.006),(z+.032,y,w+.006),(q+.04,h,v+.006),(q-.04,h,v+.006)],PAINT)
        sideface([(.38,.895,.815),(.46,.895,.815),(.46,1.515,.67),(.38,1.515,.67)],TRIM)
        sideface([(-.74,.877,.826),(1.66,.877,.81),(1.66,.906,.81),(-.74,.906,.826)],ALLOY)
        for z in [-.70,.43,1.15]:
            car.box(side*.868,.60,z,.008,.49,.014,TRIM)
        for z in [.29,1.03]:
            (door if side==1 and z<.4 else car).box(side*.872,.82,z,.031,.039,.155,ALLOY)
        (door if side==1 else car).box(side*.927,.95,-.48,.20,.093,.135,PAINT)
        (door if side==1 else car).box(side*.927,.95,-.403,.15,.065,.013,GLASS)
        # A rolled lip gives each opening thickness and an arc around the rolling centre.
        for center in [-1.26,1.26]:
            for k in range(16):
                def lip(t,r):
                    z=center+r*math.cos(t)
                    return (side*.866, .31+r*math.sin(t),z)
                a=math.pi*k/16
                b=math.pi*(k+1)/16
                car.face([lip(a,.363),lip(b,.363),lip(b,.385),lip(a,.385)][::side],PAINT)
        for row in range(3):
            car.box(side*.565,.56+row*.038,-2.148,.315-.022*row,.027,.03,LAMP)
            car.box(side*.57,.64+row*.041,2.147,.30,.034,.026,RED)
        for z in [.24,1.06]:
            car.box(side*.365,.425,z,.54,.15,.52,SEAT)
            car.box(side*.365,.70,z+.225,.54,.46,.13,SEAT)
            car.box(side*.365,1.00,z+.225,.26,.18,.13,SEAT)
    car.box(0,.185,.33,1.52,.055,2.4,LINER)
    # Right-hand driver. The rim is canted toward the baked hands.
    for j in range(24):
        a=j*2*math.pi/24;b=(j+1)*2*math.pi/24
        def rim(t,r):
            return (.365+math.cos(t)*r,.87+math.sin(t)*r,-.165-.055*math.sin(t))
        car.face([rim(a,.188),rim(b,.188),rim(b,.159),rim(a,.159)],TRIM)
    car.box(.365,.85,-.167,.25,.045,.042,TRIM)
    car.box(0,.775,-.58,1.48,.19,.30,TRIM)
    for y in [.38,.435,.49]:car.box(0,y,-2.152,.85,.026,.028,TRIM)
    car.box(0,.51,2.153,.42,.105,.018,LAMP)
    car.save("quarter-hatch")
    door.save("quarter-door")
    return car

def wheel():
    mesh=Shell()
    N=28
    def point(x,r,a):return (x,r*math.cos(a),r*math.sin(a))
    for j in range(N):
        a=j*2*math.pi/N;b=(j+1)*2*math.pi/N
        rings=[(-.10,.193),(-.104,.267),(-.076,.318),(.076,.318),(.104,.267),(.10,.193)]
        for (x,r),(xx,rr) in zip(rings,rings[1:]):
            mesh.face([point(x,r,a),point(x,r,b),point(xx,rr,b),point(xx,rr,a)],TRIM)
        for sign in [-1,1]:
            mesh.face([point(sign*.103,.193,a),point(sign*.103,.193,b),point(sign*.104,.162,b),point(sign*.104,.162,a)],ALLOY)
            mesh.face([point(sign*.059,.175,a),point(sign*.059,.175,b),(sign*.059,0,0)],LINER)
            if j%4==0:
                mesh.face([point(sign*.106,.18,a),point(sign*.106,.18,b),point(sign*.107,.038,b+.1),point(sign*.107,.038,a-.1)],ALLOY)
            mesh.face([point(sign*.108,.042,a),point(sign*.108,.042,b),(sign*.108,0,0)],ALLOY)
    mesh.save("quarter-wheel")

body()
wheel()
