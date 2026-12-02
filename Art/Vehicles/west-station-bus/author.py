"""Original single-deck two-door city bus. Metres, Y up, local nose toward −Z."""
import argparse
import base64
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mesh_pack import Mesh

JADE, IVORY, TRIM, GLASS, RUBBER, STEEL, AMBER, RED, LIGHT, SIGN, VENT, TRANSOM = range(12)
MATERIALS = [
    ((.045,.30,.185),.22,.37), ((.72,.70,.574),.13,.36),
    ((.031,.039,.041),.06,.52), ((.060,.123,.153),.26,.15),
    ((.030,.028,.026),0,.91), ((.445,.46,.428),.73,.40),
    ((.88,.373,.056),.09,.24), ((.47,.032,.019),.12,.25),
    ((.79,.82,.75),.21,.20), ((1,1,1),0,.53), ((.142,.161,.144),.49,.56), ((.095,.163,.183),.23,.17)
]
RADIUS = .465
AXLES = (-2.79, 2.72)
HALF_WIDTH = 1.22
# Narrower nose and tail, rounded roof edges and rub rails.
STATIONS = [(-5.30,1.01,2.93),(-5.22,1.13,3.03),(-5.04,1.20,3.13),
            (-4.82,HALF_WIDTH,3.15),(4.83,HALF_WIDTH,3.15),
            (5.04,1.18,3.10),(5.19,1.08,3.01)]

def section(z):
    for (a,w,h),(b,v,k) in zip(STATIONS,STATIONS[1:]):
        if z <= b:
            t=(z-a)/(b-a)
            return w+(v-w)*t, h+(k-h)*t
    return STATIONS[-1][1:]

def bottom(z):
    for axle in AXLES:
        if abs(z-axle) <= .537:
            return RADIUS + math.sqrt(max(0,.537**2-(z-axle)**2))
    return RADIUS

def destination():
    # Original five-row amber dot lettering on a dark destination blind.
    alphabet = dict(zip('07WESTN',[
        '111 101 101 101 111','111 001 010 010 010',
        '10001 10001 10101 10101 01010','111 100 110 100 111',
        '111 100 111 001 111','111 010 010 010 010','1001 1101 1011 1001 1001']))
    width,height=128,16
    pixels=bytearray(bytes([29,35,31,255])*(width*height))
    left=6
    for ch in '07 WEST STN':
        if ch==' ':
            left+=5
            continue
        rows=alphabet[ch].split()
        for y,row in enumerate(reversed(rows)):
            for x,bit in enumerate(row):
                if bit=='1':
                    i=4*((3+2*y)*width+left+2*x)
                    pixels[i:i+4]=bytes([255,182,74,255])
                    pixels[i+4:i+8]=bytes([205,141,58,255])
        left+=2*(len(rows[0])+1)
    return dict(width=width,height=height,srgbRGBA=base64.b64encode(pixels).decode())

def body():
    mesh=Mesh()
    stations={z for z,_,_ in STATIONS}
    for axle in AXLES:
        stations.update(round(axle+.537*math.cos(i*math.pi/14),7) for i in range(15))
    def contours(z):
        w,h=section(z)
        sill=bottom(z)
        return [(w-.027,sill),(w,.99+max(0,sill-.95)),(w,1.22),(w,1.41),
                (w-.015,2.71),(w-.046,h-.14),(w-.13,h-.041),(w-.28,h)]
    for a,b in zip(sorted(stations),sorted(stations)[1:]):
        for side in (-1,1):
            first=[(side*x,y,a) for x,y in contours(a)]
            second=[(side*x,y,b) for x,y in contours(b)]
            for i,mat in enumerate([JADE,JADE,IVORY,TRIM,IVORY,IVORY,IVORY]):
                mesh.face([first[i],second[i],second[i+1],first[i+1]],mat,(side,0,0))
        wa,ha=section(a); wb,hb=section(b)
        mesh.face([(-wa+.28,ha,a),(wa-.28,ha,a),(wb-.28,hb,b),(-wb+.28,hb,b)],IVORY,(0,1,0))
    for z,normal in [(-5.30,-1),(5.19,1)]:
        profile=contours(z)
        for (wa,ya),(wb,yb),mat in zip(profile,profile[1:],[JADE,JADE,IVORY,TRIM,IVORY,IVORY,IVORY]):
            mesh.face([(-wa,ya,z),(wa,ya,z),(wb,yb,z),(-wb,yb,z)],mat,(0,0,normal))

    def panel(side,lo,hi,sill,top,material,offset):
        # Follow the body taper; bevel each corner on rubber gaskets and glazing.
        inset=min(.07,(hi-lo)/7)
        points=[(lo+inset,sill),(hi-inset,sill),(hi,sill+.05),(hi,top-.05),
                (hi-inset,top),(lo+inset,top),(lo,top-.05),(lo,sill+.05)]
        mesh.face([(side*(section(z)[0]+offset),y,z) for z,y in points],material,(side,0,0))

    def window(side,start,end):
        panel(side,start,end,1.43,2.704,TRIM,.008)
        panel(side,start+.045,end-.045,1.49,2.64,GLASS,.016)
        panel(side,start+.047,end-.047,2.39,2.638,TRANSOM,.021)
        # Sliding transom above a fixed lower pane.
        mesh.box((side*1.242,2.37,(start+end)/2),(.019,.036,end-start-.12),TRIM)

    # Left-hand traffic. Two closed double doors share the station-facing side.
    for side in (-1,1):
        intervals = ([(-3.62,-2.13),(-2.09,-.55),(-.51,.35),(1.78,3.20),(3.24,4.81)]
                     if side==-1 else [(-4.81,-3.22),(-3.18,-1.65),(-1.61,-.03),
                                        (.01,1.55),(1.59,3.20),(3.24,4.81)])
        for a,b in intervals: window(side,a,b)
        for lo,hi in ([(-4.75,-3.72),(.43,1.69)] if side==-1 else []):
            panel(side,lo,hi,.49,2.74,TRIM,.03)
            for a,b in [(lo+.035,(lo+hi)/2-.017),((lo+hi)/2+.017,hi-.035)]:
                panel(side,a,b,.58,2.67,VENT,.04)
                panel(side,a+.048,b-.048,1.18,2.59,GLASS,.05)
                panel(side,a+.068,b-.068,.69,1.09,JADE,.05)
                mesh.box((side*1.271,1.64,a+.043),(.018,1.95,.027),STEEL)
                mesh.box((side*1.279,1.48,(a+b)/2),(.012,.04,b-a-.04),TRIM)
            mesh.box((side*1.249,.49,(lo+hi)/2),(.08,.043,hi-lo),AMBER)
        for z in (-3.45,-1.30,2.0,4.49):
            mesh.box((side*1.227,1.085,z),(.018,.055,.14),AMBER)
        for j in range(6):
            mesh.box((side*1.219,.62+j*.060,4.37),(.029,.024,.71),VENT)
        mesh.box((side*1.28,2.60,-4.89),(.31,.044,.048),TRIM)
        mesh.box((side*1.433,2.45,-4.89),(.10,.30,.15),TRIM)
        for axle in AXLES:
            for j in range(14):
                a,b=math.pi*j/14,math.pi*(j+1)/14
                def arc(t,r):
                    return (side*1.218,RADIUS+r*math.sin(t),axle+r*math.cos(t))
                mesh.face([arc(a,.537),arc(b,.537),arc(b,.57),arc(a,.57)],TRIM,(side,0,0))
    # Front destination blind, windshield with centre seal, lamps and lower grille.
    def end_panel(z,w,lo,hi,mat,front=True,cut=.07):
        points=[(-w+cut,lo),(w-cut,lo),(w,lo+cut),(w,hi-cut),(w-cut,hi),
                (-w+cut,hi),(-w,hi-cut),(-w,lo+cut)]
        mesh.face([(x,y,z) for x,y in points],mat,(0,0,-1 if front else 1))
    end_panel(-5.312,1.02,1.21,2.73,TRIM)
    end_panel(-5.325,.97,1.29,2.66,GLASS)
    mesh.box((0,1.97,-5.34),(.026,1.36,.018),TRIM)
    end_panel(-5.32,.93,2.65,2.994,TRIM)
    # Local +X appears on the viewer's left looking at the front.
    mesh.face([(.88,2.68,-5.329),(-.88,2.68,-5.329),(-.88,2.96,-5.329),(.88,2.96,-5.329)],
              SIGN,(0,0,-1),[(0,0),(1,0),(1,1),(0,1)])
    for side in (-1,1):
        # Slender parked wipers stand clear of the windshield gasket.
        mesh.face([(side*.15,1.365,-5.344),(side*.85,1.516,-5.344),
                   (side*.85,1.545,-5.344),(side*.15,1.394,-5.344)],TRIM,(0,0,-1))
        mesh.box((side*.82,.90,-5.316),(.39,.19,.061),TRIM)
        mesh.box((side*.82,.91,-5.359),(.31,.095,.037),LIGHT)
        mesh.box((side*.88,.823,-5.36),(.14,.033,.035),AMBER)
        mesh.box((side*.90,1.20,5.209),(.159,.45,.046),TRIM)
        for y,mat in [(1.08,RED),(1.21,AMBER),(1.34,RED)]:
            mesh.box((side*.9,y,5.247),(.116,.095,.04),mat)
    mesh.box((0,.55,-5.245),(2.09,.17,.23),TRIM)
    mesh.box((0,.56,5.16),(2.11,.17,.22),TRIM)
    for j in range(4):
        mesh.box((0,.74+.077*j,-5.319),(.83,.033,.044),VENT)
    end_panel(5.21,.975,1.6,2.72,TRIM,False)
    end_panel(5.219,.913,1.66,2.65,GLASS,False)
    mesh.box((0,3.18,.1),(1.63,.155,2.72),IVORY)
    for z in (-.72,.56):
        mesh.box((0,3.26,z),(1.12,.021,.68),VENT)
    return mesh

def wheel():
    mesh=Mesh()
    rings=[(-.127,.014),(-.127,.317),(-.133,.37),(-.11,.44),(-.077,RADIUS),
           (.074,RADIUS),(.12,.435),(.142,.36),(.133,.302),(.15,.253),(.096,.195),(.135,.102),(.135,.014)]
    def pt(x,r,t): return (x,r*math.cos(t),r*math.sin(t))
    for j in range(32):
        a,b=math.tau*j/32,math.tau*(j+1)/32
        for k,((x,r),(xx,rr)) in enumerate(zip(rings,rings[1:])):
            mat=RUBBER if 1<=k<=7 else TRIM if k==9 and j%4==1 else STEEL
            mesh.face([pt(x,r,a),pt(x,r,b),pt(xx,rr,b),pt(xx,rr,a)],mat)
        for x in (-.127,.135):
            mesh.face([pt(x,.014,a),pt(x,.014,b),(x,0,0)],STEEL,(x,0,0))
    return mesh

def write(out):
    out.mkdir(parents=True,exist_ok=True)
    shell=body()
    shell.save(out/'body.mesh.json',MATERIALS,{SIGN:destination()})
    wheel().save(out/'wheel.mesh.json',MATERIALS)
    low=[min(v[i] for v in shell.vertices) for i in range(3)]
    high=[max(v[i] for v in shell.vertices) for i in range(3)]
    low[1]=0
    catalog=dict(id='west-station-city-bus', role='parked city bus', facing='east',noseAxis='-Z',
                 parkedXZ=[-150,-20],body='body.mesh.json',wheel='wheel.mesh.json',wheelRadius=RADIUS,
                 wheels=[[s*1.064,RADIUS,z] for z in AXLES for s in (-1,1)],
                 contactBox=dict(min=[-1.279,0,low[2]],max=[1.24,high[1],high[2]]),
                 clearanceBox=dict(min=low,max=high))
    (out/'catalog.json').write_text(json.dumps(catalog,indent=2)+'\n')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output',type=Path)
    write(parser.parse_args().output)
