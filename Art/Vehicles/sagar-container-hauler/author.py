"""Original cab-over yard tractor and skeletal trailer. All dimensions in metres."""
import argparse
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mesh_pack import Mesh

PAINT, CARGO, RAIL, RUBBER, GLASS, SEAL, ZINC, AMBER, LAMP, RED, SOLAR, DECAL = range(12)
# Linear RGB, metallic factor, perceptual roughness.
MATERIALS = [
    ((.083,.174,.223),.33,.29), ((.39,.105,.056),.18,.65),
    ((.086,.093,.086),.66,.53), ((.032,.032,.029),0,.91),
    ((.018,.048,.069),.23,.13), ((.033,.039,.038),.04,.56),
    ((.48,.49,.46),.78,.38), ((.84,.47,.071),.12,.32),
    ((.75,.81,.76),.16,.22), ((.47,.034,.022),.09,.28),
    ((.24,.067,.043),.24,.72), ((.73,.68,.51),.04,.60)
]
AXLES = (-4.28, -1.40, 2.61, 3.95)
RADIUS = .513
TRACK = 1.99


def cab(mesh):
    # Section contours describe the rake of the windscreen, the shoulders and the roof return.
    sections = [(-5.53,.99,1.96),(-5.44,1.14,2.11),(-5.32,1.17,2.17),
                (-5.03,1.19,2.99),(-4.89,1.19,3.13),(-4.67,1.19,3.20),
                (-3.39,1.19,3.20),(-3.24,1.15,3.10)]
    for j in range(13):
        z = AXLES[0] + .582 * math.cos(j * math.pi / 12)
        left, right = next((a,b) for a,b in zip(sections,sections[1:]) if a[0] <= z <= b[0])
        t = (z-left[0])/(right[0]-left[0])
        sections.append((z, left[1]+(right[1]-left[1])*t, left[2]+(right[2]-left[2])*t))
        sections.sort()

    def contour(section):
        z,w,h = section
        bottom = max(.55, RADIUS + math.sqrt(max(0,.582**2-(z-AXLES[0])**2)))
        belt = min(1.92, h-.21)
        return [(-w,bottom,z),(-w,belt,z),(-w+.085,h-.12,z),(-w+.19,h,z),
                (w-.19,h,z),(w-.085,h-.12,z),(w,belt,z),(w,bottom,z)]
    for a,b in zip(sections,sections[1:]):
        first,second=contour(a),contour(b)
        for i in range(7):
            normal = (-1,0,0) if i < 3 else (0,1,0) if i == 3 else (1,0,0)
            mesh.face([first[i],second[i],second[i+1],first[i+1]],PAINT,normal)
    # Close each end with individual quads rather than triangulating across the curved roof corners.
    for section, normal in [(sections[0],(0,0,-1)),(sections[-1],(0,0,1))]:
        ring=contour(section)
        for i in range(3):
            mesh.face([ring[i],ring[7-i],ring[6-i],ring[i+1]],PAINT,normal)

    def windscreen(width,lo,hi,offset,mat):
        def point(x,y): return (x,y,-5.34+(y-2.16)*.354-offset)
        mesh.face([point(-width,lo),point(width,lo),point(width-.07,hi),point(-width+.07,hi)],mat,(0,0,-1))
    windscreen(1.09,2.16,2.977,.02,SEAL)
    windscreen(1.046,2.20,2.943,.028,GLASS)
    for side in (-1,1):
        def window(points, offset, material):
            mesh.face([(side*(1.19-.085*(y-1.92)/1.16+offset),y,z) for y,z in points],
                      material,(side,0,0))
        window([(2.02,-5.27),(2.12,-4.04),(2.94,-4.04),(2.94,-4.89)],.014,SEAL)
        window([(2.08,-5.19),(2.17,-4.10),(2.88,-4.10),(2.88,-4.85)],.022,GLASS)
        window([(2.17,-3.97),(2.18,-3.52),(2.92,-3.52),(2.92,-3.97)],.014,SEAL)
        window([(2.22,-3.92),(2.23,-3.57),(2.87,-3.57),(2.87,-3.92)],.022,GLASS)
        mesh.box((side*1.195,1.68,-3.99),(.019,.055,.22),SEAL)
        mesh.box((side*1.19,1.57,-3.89),(.018,.64,.012),SEAL)
        mesh.box((side*1.26,2.45,-4.95),(.30,.036,.043),RAIL)
        mesh.box((side*1.419,2.37,-4.95),(.108,.32,.145),SEAL)
        for y,z in [(.56,-3.56),(.81,-3.58)]:
            mesh.box((side*1.16,y,z),(.18,.085,.49),SEAL)
            mesh.box((side*1.21,y+.044,z),(.092,.018,.47),ZINC)
        window([(1.72,-5.25),(1.76,-4.13),(1.80,-4.08),(1.768,-5.25)],.017,DECAL)
        for y in (1.45,1.51,1.57):
            mesh.face([(side*1.197,y,-3.61),(side*1.197,y+.024,-3.61),
                       (side*1.197,y+.024,-3.37),(side*1.197,y,-3.37)],SEAL,(side,0,0))
        mesh.box((side*.85,.91,-5.55),(.43,.22,.077),SEAL)
        mesh.box((side*.85,.93,-5.596),(.35,.127,.025),LAMP)
        mesh.box((side*.995,.81,-5.598),(.08,.047,.026),AMBER)
        mesh.box((side*.48,2.23,-5.341),(.67,.026,.055),SEAL)
    mesh.box((0,.585,-5.43),(2.33,.27,.43),RAIL)
    mesh.box((0,1.31,-5.541),(1.48,.65,.048),SEAL)
    for j in range(5):
        mesh.box((0,1.065+j*.115,-5.578),(1.39,.035,.044),ZINC)
    mesh.box((0,3.14,-4.99),(2.275,.075,.365),PAINT)


def container(mesh):
    # Nominal closed 20-foot dry box, with formed corrugations rather than painted stripes.
    half_w, lo, hi = 1.219, -.94, 5.118
    floor, roof = 1.32, 3.911
    for s in (-1,1):
        z0,z1=lo+.105,hi-.105
        count=22
        for i in range(count):
            pitch=(z1-z0)/count
            folds=[(0,-.038),(.14,-.038),(.29,0),(.72,0),(.87,-.038),(1,-.038)]
            for (u,x),(v,xx) in zip(folds,folds[1:]):
                za=z0+(i+u)*pitch
                zb=z0+(i+v)*pitch
                xa,xb=s*(half_w+x),s*(half_w+xx)
                mesh.face([(xa,floor+.10,za),(xb,floor+.10,zb),(xb,roof-.105,zb),(xa,roof-.105,za)],
                          CARGO,(s,0,0))
        for y in (floor+.051,roof-.05):
            mesh.box((s*(half_w-.032),y,(lo+hi)/2),(.067,.104,hi-lo),SOLAR)
        for z in (lo+.05,hi-.05):
            mesh.box((s*(half_w-.04),(floor+roof)/2,z),(.085,roof-floor,.105),SOLAR)
        for z in [lo+.1,hi-.1]:
            mesh.box((s*(half_w-.044),floor-.018,z),(.10,.14,.16),ZINC)
    mesh.box((0,roof-.055,(lo+hi)/2),(2*half_w-.08,.095,hi-lo-.09),CARGO)
    mesh.box((0,(floor+roof)/2,lo+.037),(2*half_w-.10,roof-floor-.1,.075),CARGO)
    for side in (-1,1):
        mesh.box((side*.60,(floor+roof)/2,hi-.042),(1.17,roof-floor-.095,.085),CARGO)
        for x in (.28,.89):
            mesh.box((side*x,(floor+roof)/2,hi+.023),(.043,roof-floor-.16,.052),ZINC)
            mesh.box((side*(x-.074),floor+.65,hi+.061),(.195,.048,.043),RAIL)
        for y in (floor+.32,roof-.38):
            mesh.box((side*1.086,y,hi+.035),(.22,.065,.066),ZINC)


def body():
    mesh=Mesh()
    cab(mesh)
    container(mesh)
    # Separate tractor rails and skeletal trailer with neck, landing legs and underrun bar.
    for side in (-1,1):
        mesh.box((side*.48,.76,-3.08),(.13,.30,4.73),RAIL)
        mesh.box((side*.49,1.073,1.36),(.135,.34,7.84),RAIL)
        mesh.box((side*.96,.65,-2.70),(.334,.42,.86),ZINC)
        mesh.box((side*.83,.71,.08),(.16,1.03,.18),RAIL)
        mesh.box((side*.83,.226,.08),(.30,.065,.25),ZINC)
        for y in (.53,.79):
            mesh.box((side*1.09,y,1.01),(.082,.107,1.73),AMBER)
        for z in AXLES[1:]:
            mesh.box((side*.99,1.107,z),(.42,.065,.94),RAIL)
        for z in (-.63,1.55,4.95):
            mesh.box((side*1.168,1.245,z),(.04,.067,.16),AMBER)
        mesh.box((side*.79,.815,5.16),(.093,.66,.10),RAIL)
        mesh.box((side*.86,.84,5.227),(.25,.08,.18),RAIL)
        mesh.box((side*.88,.83,5.29),(.45,.17,.075),SEAL)
        mesh.box((side*.96,.84,5.335),(.22,.10,.032),RED)
    # The fifth-wheel saddle sits above the tractor rails and under the trailer neck.
    mesh.box((0,.96,-1.50),(.91,.25,.74),RAIL)
    mesh.box((0,1.12,-1.51),(1.01,.10,.75),SEAL)
    for side in (-1,1):
        for z in (2.08,4.48):
            mesh.box((side*.99,.59,z),(.39,.58,.038),RUBBER)
        for y in (2.29,2.42):
            mesh.box((side*1.22,y,-.55),(.012,.05,.39),DECAL)
        for z in (-3.02,-2.93):
            mesh.box((side*.65,1.21,z),(.085,.74,.07),RAIL)
    for z in (-.8,1.9,4.95):
        mesh.box((0,1.235,z),(2.40,.16,.16),RAIL)
    for z in AXLES: mesh.box((0,.50,z),(1.94,.12,.15),RAIL)
    mesh.box((0,.47,5.212),(2.27,.16,.23),ZINC)
    return mesh


def wheel():
    mesh=Mesh()
    rings=[(-.14,.015),(-.14,.295),(-.15,.362),(-.10,.49),(-.07,RADIUS),
           (.075,RADIUS),(.129,.487),(.154,.36),(.143,.312),(.166,.263),(.127,.212),
           (.17,.125),(.17,.015)]
    def point(x,r,t): return (x,r*math.cos(t),r*math.sin(t))
    for i in range(32):
        a,b=i*math.tau/32,(i+1)*math.tau/32
        for k,((x,r),(xx,rr)) in enumerate(zip(rings,rings[1:])):
            mat=RUBBER if 1 <= k <= 7 else RAIL if k==9 and i%4 in (0,1) else ZINC
            mesh.face([point(x,r,a),point(x,r,b),point(xx,rr,b),point(xx,rr,a)],mat)
        for x in (rings[0][0],rings[-1][0]):
            mesh.face([point(x,.015,a),point(x,.015,b),(x,0,0)],RAIL,(x,0,0))
    for i in range(8):
        y,z=.179*math.cos(i*math.tau/8),.179*math.sin(i*math.tau/8)
        mesh.face([(.165,y+.016*math.cos(j*math.pi/3),z+.016*math.sin(j*math.pi/3))
                   for j in range(6)],ZINC,(1,0,0))
    return mesh


def write(out):
    out.mkdir(parents=True,exist_ok=True)
    shell=body()
    tyre=wheel()
    shell.save(out/'body.mesh.json', MATERIALS)
    tyre.save(out/'wheel.mesh.json', MATERIALS)
    wheels=[[side*TRACK/2,RADIUS,z] for z in AXLES for side in (-1,1)]
    positions=[v[:3] for v in shell.vertices]+[(x,y-RADIUS,z) for x,y,z in wheels]
    low=[min(p[i] for p in positions) for i in range(3)]
    high=[max(p[i] for p in positions) for i in range(3)]
    catalog=dict(id='sagar-container-hauler',role='parked container semi',noseAxis='-Z',
                 body='body.mesh.json',wheel='wheel.mesh.json',wheelRadius=RADIUS,
                 parkedXZ=[2185,425],wheels=wheels,
                 contactBox=dict(min=[-1.219,0,low[2]],max=[1.219,high[1],high[2]]),
                 clearanceBox=dict(min=low,max=high))
    (out/'catalog.json').write_text(json.dumps(catalog,indent=2)+'\n')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    write(parser.parse_args().output)
