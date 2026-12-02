"""Original extended-cab dropside pickup. Y is up and the local nose is −Z, in metres."""
import argparse
import json
import math
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mesh_pack import Mesh

TEAL, SEAL, GLASS, STEEL, TYRE, LINER, LAMP, AMBER, RED, PALE = range(10)
MATERIALS = [
    ((.033,.182,.190),.29,.31), ((.031,.040,.042),.04,.55),
    ((.040,.104,.122),.25,.15), ((.430,.460,.445),.74,.39),
    ((.031,.029,.027),0,.89), ((.116,.136,.130),.34,.67),
    ((.770,.814,.802),.17,.23), ((.866,.373,.062),.09,.28),
    ((.46,.036,.024),.09,.29), ((.56,.59,.52),.42,.39)
]
FRONT, REAR, RADIUS = -1.54, 1.57, .369
ARCH = .437

def wheel():
    mesh = Mesh()
    # Deep-section commercial radial with a ventilated pressed rim.
    rings = [(-.104,.016),(-.108,.212),(-.116,.275),(-.089,.349),(-.062,RADIUS),
             (.062,RADIUS),(.090,.348),(.118,.276),(.110,.239),(.118,.211),
             (.078,.162),(.121,.089),(.121,.016)]
    def point(x,r,a):
        return (x,r*math.cos(a),r*math.sin(a))
    for j in range(32):
        a,b = math.tau*j/32, math.tau*(j+1)/32
        for k,((x,r),(xx,rr)) in enumerate(zip(rings,rings[1:])):
            mat = TYRE if 1<=k<=7 else SEAL if k==9 and j%4 in (1,2) else STEEL
            mesh.face([point(x,r,a),point(x,r,b),point(xx,rr,b),point(xx,rr,a)],mat)
        for x in (-.104,.121):
            mesh.face([point(x,.016,a),point(x,.016,b),(x,0,0)],STEEL,(x,0,0))
    for i in range(6):
        angle=math.tau*i/6
        y,z=.126*math.cos(angle),.126*math.sin(angle)
        mesh.face([(.120,y+.014*math.cos(j*math.pi/3),z+.014*math.sin(j*math.pi/3))
                   for j in range(6)],STEEL,(1,0,0))
    return mesh

def body():
    m=Mesh()
    # Front clip, lower door panels and sill. The bed is a separate hollow assembly.
    stations=[(-2.59,.764,.96),(-2.51,.867,1.063),(-2.35,.897,1.122),
              (-1.44,.908,1.161),(-1.255,.918,1.216),(-1.06,.921,1.233),
              (.53,.921,1.225),(.63,.900,1.215)]
    def section(z):
        for (a,w,h),(b,v,k) in zip(stations,stations[1:]):
            if z<=b:
                t=(z-a)/(b-a)
                return w+t*(v-w), h+t*(k-h)
        return stations[-1][1:]
    samples={z for z,_,_ in stations}
    samples.update(round(FRONT+ARCH*math.cos(math.pi*j/16),7) for j in range(17))
    def sill(z):
        dz=z-FRONT
        return RADIUS+math.sqrt(max(0,ARCH**2-dz**2)) if abs(dz)<=ARCH else RADIUS
    def ring(z):
        w,h=section(z)
        return [(w-.04,sill(z)),(w,.837),(w+.008,.902),(w,h-.044),(w-.062,h)]
    for a,b in zip(sorted(samples),sorted(samples)[1:]):
        for side in (-1,1):
            left=[(side*x,y,a) for x,y in ring(a)]
            right=[(side*x,y,b) for x,y in ring(b)]
            for i in range(4):
                m.face([left[i],right[i],right[i+1],left[i+1]],TEAL,(side,0,0))
        wa,ha=ring(a)[-1]; wb,hb=ring(b)[-1]
        m.face([(-wa,ha,a),(wa,ha,a),(wb,hb,b),(-wb,hb,b)],TEAL,(0,1,0))
    for z,s in [(stations[0][0],-1),(stations[-1][0],1)]:
        outline=ring(z)
        for (wa,ya),(wb,yb) in zip(outline,outline[1:]):
            m.face([(-wa,ya,z),(wa,ya,z),(wb,yb,z),(-wb,yb,z)],TEAL,(0,0,s))
    # The cab shell narrows at shoulder and roof level; panes follow these exact planes.
    levels=[(1.20,.902,-1.256,.615),(1.270,.900,-1.240,.610),
            (1.873,.787,-.749,.557),(1.937,.748,-.674,.522),(1.955,.683,-.586,.466)]
    def corners(level):
        y,w,front,rear=level
        return [(-w,y,front),(w,y,front),(w,y,rear),(-w,y,rear)]
    for lower,upper in zip(levels,levels[1:]):
        a,b=corners(lower),corners(upper)
        for j,n in enumerate([(0,0,-1),(1,0,0),(0,0,1),(-1,0,0)]):
            k=(j+1)%4
            m.face([a[j],a[k],b[k],b[j]],TEAL,n)
    m.face(corners(levels[-1]),TEAL,(0,1,0))
    def width(y):
        return .9-(y-1.27)*(.113/.603)
    def front_at(y):
        return -1.240+(y-1.270)*(.491/.603)
    def rear_at(y):
        return .610-(y-1.270)*(.053/.603)
    def glass_end(front):
        for inset,offset,mat in [(0,.006,SEAL),(.030,.011,GLASS)]:
            ys=[1.308+inset,1.841-inset]
            line=front_at if front else rear_at
            sign=-1 if front else 1
            p=[(side*(width(y)-.055-inset),y,line(y)+sign*offset)
               for side,y in [(-1,ys[0]),(1,ys[0]),(1,ys[1]),(-1,ys[1])]]
            m.face(p,mat,(0,0,sign))
    glass_end(True); glass_end(False)
    for side in (-1,1):
        def side_panel(points,offset,mat):
            m.face([(side*(width(y)+offset),y,z) for z,y in points],mat,(side,0,0))
        for front in (True,False):
            for inset,offset,mat in [(0,.008,SEAL),(.028,.014,GLASS)]:
                lo,hi=1.292+inset,1.84-inset
                a,b=(-.19-inset,-.19-inset) if front else (.496-inset,.441-inset)
                c,d=(front_at(lo)+.076+inset,front_at(hi)+.080+inset) if front else (-.115+inset,-.115+inset)
                side_panel([(c,lo),(a,lo),(b,hi),(d,hi)],offset,mat)
        m.box((side*.926,1.139,-.275),(.026,.041,.17),SEAL)
        m.box((side*.926,1.139,.401),(.026,.041,.14),SEAL)
        m.box((side*.928,.852,-.155),(.014,.63,.012),SEAL)
        m.box((side*.967,1.338,-1.039),(.18,.045,.057),SEAL)
        m.box((side*1.061,1.389,-1.039),(.095,.120,.182),TEAL)
        m.box((side*.795,.334,-.144),(.25,.078,1.43),SEAL)
        m.box((side*.885,.383,-.144),(.108,.023,1.36),STEEL)
        # Arch returns and thin replaceable edge protectors around both wheels.
        for axle in (FRONT,REAR):
            for j in range(16):
                a,b=math.pi*j/16,math.pi*(j+1)/16
                def lip(t,r,x):
                    return(side*x,RADIUS+r*math.sin(t),axle+r*math.cos(t))
                m.face([lip(a,ARCH,.933),lip(b,ARCH,.933),lip(b,ARCH+.032,.933),lip(a,ARCH+.032,.933)],SEAL,(side,0,0))
                m.face([lip(a,ARCH,.933),lip(a,ARCH,.751),lip(b,ARCH,.751),lip(b,ARCH,.933)],LINER)
        m.box((side*.502,.48,.53),(.108,.172,3.79),SEAL)
    # Open steel bed. The load floor sits below the rails, with visibly raised wheel tubs.
    lo,hi=.725,2.585
    m.box((0,.767,(lo+hi)/2),(1.75,.098,hi-lo),LINER)
    for j in range(-5,6):
        m.box((j*.14,.826,1.65),(.043,.036,1.70),LINER)
    m.box((0,1.055,lo),(1.855,.61,.083),TEAL)
    m.box((0,1.055,hi),(1.855,.61,.092),TEAL)
    for side in (-1,1):
        m.box((side*.894,1.063,1.655),(.088,.525,1.87),TEAL)
        m.box((side*.901,1.339,1.655),(.101,.047,1.90),STEEL)
        m.box((side*.685,.857,REAR),(.308,.179,.82),LINER)
        for z in (.763,1.642,2.558):
            m.box((side*.943,1.065,z),(.035,.484,.042),TEAL)
        for z in (.821,2.506):
            m.box((side*.959,1.265,z),(.035,.081,.115),STEEL)
        for y in (.904,1.186):
            m.box((side*.942,y,1.65),(.018,.025,1.70),TEAL)
        m.box((side*.686,.798,2.649),(.18,.065,.07),STEEL)
        m.box((side*.865,.94,2.652),(.139,.257,.045),SEAL)
        for y,mat in [(.866,RED),(.936,LAMP),(1.011,AMBER)]:
            m.box((side*.865,y,2.679),(.100,.061,.022),mat)
        m.box((side*.67,.834,-2.586),(.294,.162,.063),SEAL)
        m.box((side*.67,.848,-2.628),(.234,.092,.025),LAMP)
        m.box((side*.71,.771,-2.622),(.11,.029,.03),AMBER)
    for y in (.714,.780,.846,.912):
        m.box((0,y,-2.596),(.896,.032,.045),SEAL)
    m.box((0,.50,-2.553),(1.72,.185,.226),SEAL)
    m.box((0,.507,2.575),(1.742,.135,.231),SEAL)
    m.box((0,1.220,2.640),(.218,.055,.034),SEAL)
    return m

def write(out):
    out.mkdir(parents=True,exist_ok=True)
    shell=body()
    tyre=wheel()
    shell.save(out/'body.mesh.json',MATERIALS)
    tyre.save(out/'wheel.mesh.json',MATERIALS)
    low=[min(v[i] for v in shell.vertices) for i in range(3)]
    high=[max(v[i] for v in shell.vertices) for i in range(3)]
    low[1]=0
    catalog=dict(id='parcel-exchange-utility-pickup',role='parked light commercial pickup',
                 facing='east',noseAxis='-Z',parkedXZ=[-160,17.5],wheelRadius=RADIUS,
                 wheels=[[side*.806,RADIUS,z] for z in (FRONT,REAR) for side in (-1,1)],
                 body='body.mesh.json',wheel='wheel.mesh.json',
                 contactBox=dict(min=[-.978,0,low[2]],max=[.978,high[1],high[2]]),
                 clearanceBox=dict(min=low,max=high))
    (out/'catalog.json').write_text(json.dumps(catalog,indent=2)+'\n')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    write(parser.parse_args().output)
