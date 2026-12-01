"""Original unbranded compact hatch and a wheel, in metres (+Y up, nose toward -Z)."""
import base64
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]/"Assets/District"
PAINT, TRIM, GLASS, LAMP, RED, ALLOY, SEAT, LINER, PLATE, REVERSE = range(10)
palette=[([.028,.155,.166],.38,.22),([.020,.024,.025],.06,.68),
         ([.095,.19,.21],.05,.12),([.80,.83,.73],.25,.17),
         ([.44,.022,.014],.16,.19),([.40,.43,.42],.82,.29),
         ([.105,.09,.071],0,.89),([.04,.047,.049],0,.83),([1,1,1],0,.48),([.38,.39,.36],.12,.29)]

def plate_texture():
    # Original fictional fleet mark stamped on an off-white reflective plate.
    glyphs = {"V":("101","101","101","101","010"), "Q":("111","101","101","111","001"),
              "2":("111","001","111","100","111"), "0":("111","101","101","101","111"),
              "4":("101","101","111","001","001")}
    w,h=96,24
    pixels=bytearray((222,217,193,255))*(w*h)
    for left,char in zip([14,27,48,61,74],"VQ204"):
        for j,row in enumerate(glyphs[char]):
            for i,value in enumerate(row):
                if value=="1":
                    for y in range(4+j*3,7+j*3):
                        for x in range(left+i*3,left+i*3+3):
                            pos=4*(y*w+x)
                            pixels[pos:pos+4]=bytes((28,31,30,255))
    return dict(width=w,height=h,srgbRGBA=base64.b64encode(pixels).decode())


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
            if i == PLATE:
                materials[-1]["baseColor"] = plate_texture()
            subs.append(dict(indexStart=len(idx),indexCount=len(fs),material=i));idx.extend(fs)
        if len(self.vertices)>4096 or len(idx)>12288:
            raise ValueError((name,len(self.vertices),len(idx)))
        (ROOT/(name+".mesh.json")).write_text(json.dumps(dict(version=5,vertices=self.vertices,
            indices=idx,materials=materials,submeshes=subs),separators=(',',':'))+'\n')

def panel(mesh, rows, material):
    """Join a sampled stamping or pane, sharing normals within that sheet only."""
    start = len(mesh.vertices)
    height, width = len(rows), len(rows[0])
    for i, row in enumerate(rows):
        for j, p in enumerate(row):
            u = [a-b for a,b in zip(row[min(j+1,width-1)], row[max(j-1,0)])]
            v = [a-b for a,b in zip(rows[min(i+1,height-1)][j], rows[max(i-1,0)][j])]
            n = (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])
            length = math.sqrt(sum(t*t for t in n))
            mesh.vertices.append([*(round(t,5) for t in p), *(round(t/length,6) for t in n), 0,0])
    indices = mesh.faces.setdefault(material,[])
    for i in range(height-1):
        for j in range(width-1):
            k = start + i*width + j
            indices.extend((k,k+1,k+1+width,k,k+1+width,k+width))


def profile(keys, z):
    """Cubic Hermite interpolant through measured longitudinal design stations."""
    for i, (a,b) in enumerate(zip(keys,keys[1:])):
        if z <= b[0]:
            p, q = keys[max(i-1,0)], keys[min(i+2,len(keys)-1)]
            delta = b[0]-a[0]
            t = max(0,(z-a[0])/delta)
            ma = delta*(b[1]-p[1])/(b[0]-p[0])
            mb = delta*(q[1]-a[1])/(q[0]-a[0])
            return (1+2*t)*(1-t)**2*a[1]+t*(1-t)**2*ma+t*t*(3-2*t)*b[1]+t*t*(t-1)*mb
    return keys[-1][1]


def body():
    car,door = Shell(),Shell()
    # Front axle at -1.26 m. The existing hinge, wheel centres and seat anchor are retained.
    width_keys=[(-2.08,.636),(-1.94,.777),(-1.63,.85),(-1.25,.868),(-.65,.852),
                (.26,.855),(.86,.868),(1.29,.875),(1.77,.841),(1.98,.783),(2.08,.701)]
    belt_keys=[(-2.08,.635),(-1.84,.727),(-1.23,.801),(-.90,.847),(-.52,.861),
               (.43,.908),(1.27,.970),(1.79,.963),(2.08,.913)]
    roof_keys=[(-.91,.862),(-.80,.954),(-.54,1.205),(-.26,1.427),(-.08,1.485),
               (.27,1.505),(.72,1.502),(1.04,1.478),(1.19,1.445),(1.46,1.332),
               (1.71,1.15),(1.91,.963)]
    roof_width=[(-.91,.797),(-.62,.733),(-.22,.665),(.10,.653),(.83,.655),
                (1.25,.651),(1.64,.701),(1.91,.781)]
    ts=[-1,-.87,-.59,-.3,0,.3,.59,.87,1]
    def section(z,sign):
        w=profile(width_keys,z)
        y=profile(belt_keys,z)
        dz=min(abs(z+1.26),abs(z-1.26))
        low=.305+math.sqrt(max(0,.368**2-dz**2)) if dz<=.368 else .226
        span=y-low
        return [(sign*(w+offset),low+t*span,z) for offset,t in
                [(-.065,0),(-.045,.09),(-.011,.32),(-.004,.65),(.002,.83),(-.010,.93),(-.033,1)]]
    def deck(z,t):
        x,y,_=section(z,1)[-1]
        sweep=math.copysign(.046,z)*(1-t*t)*max(0,(abs(z)-1.80)/.28)**2
        return (x*t,y+.064*(1-t*t)+.012*math.exp(-((abs(t)-.72)/.14)**2)*(1-t*t),z+sweep)
    def roof(z,t):
        w=profile(roof_width,z)
        y=profile(roof_keys,z)
        return (t*w,y+.072*(1-t*t),z)
    anchors=[-.91,-.7,.43,1.91]
    zs=sorted(set([round(-2.08+i*4.16/20,6) for i in range(21)] + anchors +
                  [round(c+.368*math.cos(i*math.pi/12),6) for c in (-1.26,1.26) for i in range(13)]))
    # The lip has thickness around each radial cut and follows the real width of its fender.
    for side in [-1,1]:
        for lo,hi in [(-2.08,-.70),(-.70,.43),(.43,2.08)]:
            outer=door if side==1 and lo==-.70 else car
            span=[z for z in zs if lo<=z<=hi]
            panel(outer,[section(z,side) for z in span],PAINT)
            for a,b in zip(span,span[1:]):
                p,q=section(a,side)[0],section(b,side)[0]
                car.face([p,(p[0]-.095*side,p[1],a),(q[0]-.095*side,q[1],b),q],LINER)
        for c in [-1.26,1.26]:
            rows=[]
            for i in range(21):
                t=i*math.pi/20
                rows.append([(side*(profile(width_keys,c+r*math.cos(t))+offset),
                              .305+r*math.sin(t),c+r*math.cos(t)) for r,offset in
                             [(.362,-.056),(.369,-.025),(.382,-.015),(.394,-.015)]])
            panel(car,rows,PAINT)
    for lo,hi in [(-2.08,-.91),(1.91,2.08)]:
        panel(car,[[deck(z,t) for t in ts] for z in zs if lo<=z<=hi],PAINT)
    for side in [-1,1]:
        # Hood-to-wing gap lies on the crowned stamping and closes at the front and scuttle.
        def shut_line(z,t):
            x,y,depth=deck(z,t*side)
            return x,y+.0025,depth
        panel(car,[[shut_line(z,t) for t in [.829,.838]] for z in zs if z<=-.91],TRIM)
    # Compound-curved bonnet and rear cap, including both corners of each bumper.
    def cap(sign,t,y):
        end=sign*2.08
        edge=section(end,1)
        spacing=[0,.09,.32,.65,.83,.93,1]
        j=next(k for k in range(6) if y<=spacing[k+1])
        f=(y-spacing[j])/(spacing[j+1]-spacing[j])
        x=edge[j][0]*(1-f)+edge[j+1][0]*f
        top=deck(end,t)[1]
        return (t*x,.226+(top-.226)*y,
                end+sign*(1-t*t)*(.046+.031*math.sin(y*math.pi)))
    for sign in [-1,1]:
        panel(car,[[cap(sign,t,y) for t in ts] for y in [0,.09,.32,.65,.83,.93,1]],PAINT)
        def fascia(t,y,offset):
            x,h,z=cap(sign,t,y)
            return (x,h,z+sign*offset)
        panel(car,[[fascia(t*f,y,.011) for t in ts] for y,f in
                   [(.09,.89),(.17,.94),(.24,.86)]],TRIM)
        for side in [-1,1]:
            # Wrap the lamp around the corner from the stamped end panel onto the fender.
            def lens(u,v,offset=0):
                end_z=2.08-.255*max(0,2*u-1)
                z=sign*end_z
                band=.64+.24*v+.065*u
                if u<=.5:
                    x,y,z=cap(sign,(.44+1.12*u)*side,band)
                    return (x+side*(.003+offset)*2*u,y,z+sign*(.010+offset))
                points=section(z,1)
                y=points[0][1]+(points[-1][1]-points[0][1])*band
                j=next(k for k in range(6) if y<=points[k+1][1])
                f=(y-points[j][1])/(points[j+1][1]-points[j][1])
                x=points[j][0]*(1-f)+points[j+1][0]*f
                return (side*(x+.007+offset),y,z+sign*(.010+offset)*max(0,2-2*u))
            us=[0,.18,.37,.5,.60,.78,1]
            panel(car,[[lens(u,v) for u in us] for v in [0,1]],TRIM)
            for lo,hi,mat in [(.11,.49,RED if sign==1 else ALLOY),
                              (.55,.75,RED if sign==1 else LAMP),(.79,.89,RED if sign==1 else ALLOY)]:
                panel(car,[[lens(u,v,.005) for u in us] for v in [lo,hi]],mat)
            if sign==1:
                panel(car,[[lens(u,v,.010) for u in [.16,.26,.36]] for v in [.12,.42]],REVERSE)
        if sign==1:
            panel(car,[[fascia(t*.875,y,.009) for t in ts] for y in [.48,.495]],TRIM)
            car.box(0,.65,2.152,.185,.037,.025,TRIM)
        else:
            panel(car,[[fascia(t*f,y,.010) for t in ts] for y,f in [(.30,.48),(.44,.64),(.65,.60)]],TRIM)
            for y in [.38,.49,.58]:
                panel(car,[[fascia(t*.51,h,.015) for t in ts] for h in [y,y+.019]],LINER)
        plate_y=.525 if sign==1 else .414
        car.box(0,plate_y,sign*2.158,.456,.116,.014,TRIM)
        # Order corners as viewed from outside each end.
        car.face([(sign*x,plate_y+y,sign*2.169) for x,y in
                  [(-.216,.05),(.216,.05),(.216,-.05),(-.216,-.05)]],PLATE)
        for vertex,uv in zip(car.vertices[-4:],[(0,0),(1,0),(1,1),(0,1)]):
            vertex[6:]=uv
    # Separate painted perimeter and flush laminated glazing. Roof bows in both axes.
    for lo,hi,kind in [(-.91,-.856,TRIM),(-.856,-.22,GLASS),(-.22,-.18,TRIM),(-.18,1.18,PAINT),
                       (1.18,1.23,TRIM),(1.23,1.84,GLASS),(1.84,1.91,PAINT)]:
        steps=max(2,round((hi-lo)/.13))
        rr=[lo+(hi-lo)*i/steps for i in range(steps+1)]
        for t0,t1,mat in [(-1,-.952,PAINT),(-.952,-.925,TRIM if kind==GLASS else kind),
                          (-.925,.925,kind),(.925,.952,TRIM if kind==GLASS else kind),(.952,1,PAINT)]:
            segments = 4 if t1-t0 > 1 else 1
            panel(car,[[roof(z,t0+(t1-t0)*i/segments) for i in range(segments+1)] for z in rr],mat)
    for side in [-1,1]:
        def side_window(z,v):
            w,y,_=roof(z,1)
            bottom=profile(belt_keys,z)
            shoulder=profile(width_keys,z)-.033
            return (side*((1-v)*shoulder+v*w+.012*math.sin(v*math.pi)),
                    bottom+(y-bottom)*v,z)
        # A and C pillars taper into the shoulder. Rubber and a thin painted frame travel with the door.
        for lo,hi,mat in [(-.91,-.70,PAINT),(-.70,-.65,TRIM),(-.65,.365,GLASS),
                           (.365,.43,TRIM),(.43,.495,TRIM),(.495,1.12,GLASS),(1.12,1.18,TRIM),
                           (1.18,1.54,GLASS),(1.54,1.91,PAINT)]:
            outer=door if side==1 and lo>=-.70 and hi<=.43 else car
            steps=max(1,round((hi-lo)/.13))
            rr=[lo+(hi-lo)*i/steps for i in range(steps+1)]
            for v0,v1,m in [(0,.05,TRIM),(.05,.91,mat),(.91,.96,TRIM if mat==GLASS else mat),
                            (.96,1,PAINT)]:
                panel(outer,[[side_window(z,v) for v in [v0,v1]] for z in rr],m)
        for z in [-.70,.43,1.17]:
            p=section(z,side)
            panel(car,[[(side*(abs(x)+.003),y,z+d) for d in [-.006,.006]] for x,y,z in p],TRIM)
        for z in [.26,1.04]:
            shell=door if side==1 and z<.43 else car
            w=profile(width_keys,z); h=profile(belt_keys,z)-.10
            shell.box(side*(w+.005),h,z,.018,.057,.170,TRIM)
            shell.box(side*(w+.021),h+.008,z,.026,.029,.137,ALLOY)
        mirror=door if side==1 else car
        mirror.box(side*.847,.975,-.54,.14,.040,.060,TRIM)
        mirror.box(side*.933,1.01,-.54,.154,.090,.125,PAINT)
        mirror.box(side*.933,1.01,-.474,.138,.065,.008,ALLOY)
        for z in [.24,1.06]:
            car.box(side*.365,.425,z,.54,.15,.52,SEAT)
            car.box(side*.365,.70,z+.225,.54,.46,.13,SEAT)
            car.box(side*.365,1.00,z+.225,.26,.18,.13,SEAT)
    # Rear glass wiper and spoiler lip are anchored to the sloped hatch.
    panel(car,[[tuple(v+d for v,d in zip(roof(z,t),(0,.009,.006))) for t in [-.52,.22]]
               for z in [1.68,1.704]],TRIM)
    panel(car,[[tuple(v+d for v,d in zip(roof(1.18,t),(0,.02,offset))) for t in ts]
               for offset in [0,.105]],PAINT)
    car.box(0,.185,.33,1.52,.055,2.4,LINER)
    car.box(0,.775,-.58,1.48,.19,.30,TRIM)
    car.save("quarter-hatch")
    door.save("quarter-door")
    return car

def steering_wheel():
    """Right-hand driver's wheel, in the same car coordinates as the seated hands."""
    mesh = Shell()
    radius, tilt = 0.1735, 0.055
    axis_length = math.hypot(radius, tilt)
    up, back = radius / axis_length, tilt / axis_length
    axis = (0, back, up)

    def wheel_point(x, height, depth):
        return (.365 + x, .87 + up * height + back * depth,
                -.165 - back * height + up * depth)

    # Elliptical, rounded rubber grip. Wrap shared vertices at both seams.
    around, section = 32, 10
    for ring in range(around):
        theta = math.tau * ring / around
        c, s = math.cos(theta), math.sin(theta)
        center = wheel_point(radius * c, axis_length * s, 0)
        radial_x, radial_up = axis_length * c, radius * s
        length = math.hypot(radial_x, radial_up)
        outward = (radial_x / length, up * radial_up / length, -back * radial_up / length)
        for sample in range(section):
            phi = math.tau * sample / section
            a, b = math.cos(phi), math.sin(phi)
            position = [center[k] + .0145 * a * outward[k] + .014 * b * axis[k] for k in range(3)]
            normal = [a * outward[k] / .0145 + b * axis[k] / .014 for k in range(3)]
            norm = math.hypot(*normal)
            mesh.vertices.append([*(round(v, 5) for v in position), *(round(v / norm, 6) for v in normal), 0, 0])
    indices = mesh.faces.setdefault(TRIM, [])
    for ring in range(around):
        first, next_ring = ring * section, ((ring + 1) % around) * section
        for sample in range(section):
            following = (sample + 1) % section
            a, b = first + sample, next_ring + sample
            c, d = next_ring + following, first + following
            indices.extend([a, b, c, a, c, d])

    def padded_piece(outline, front, rear, bevel, material):
        # Outlines run counterclockwise from the driver's seat. Inset the
        # driver-facing cap around the polygon centre to catch light at its edge.
        cx = sum(p[0] for p in outline) / len(outline)
        cy = sum(p[1] for p in outline) / len(outline)
        rim = [wheel_point(x, y, front - .006) for x, y in outline]
        cap = [wheel_point(x + (cx-x)*bevel, y + (cy-y)*bevel, front) for x, y in outline]
        base = [wheel_point(x, y, rear) for x, y in outline]
        mesh.face(cap, material)
        mesh.face(base[::-1], material)
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            mesh.face([base[i], base[j], rim[j], rim[i]], material)
            mesh.face([rim[i], rim[j], cap[j], cap[i]], material)

    for sign in (-1, 1):
        spoke = [(sign*.045, -.025), (sign*.167, -.048),
                 (sign*.170, -.025), (sign*.058, .003)]
        padded_piece(spoke if sign == 1 else spoke[::-1], -.002, -.023, .08, LINER)
    padded_piece([(-.025, -.053), (-.014, -.174), (.014, -.174), (.025, -.053)],
                 -.003, -.023, .08, LINER)
    padded_piece([(-.065, -.022), (-.035, -.063), (.035, -.063), (.065, -.022),
                  (.067, .013), (.044, .034), (-.044, .034), (-.067, .013)],
                 .012, -.035, .12, TRIM)
    mesh.save("quarter-steering")


def wheel():
    mesh=Shell()
    N=40
    def point(x,r,a):return (x,r*math.cos(a),r*math.sin(a))
    for j in range(N):
        a=j*2*math.pi/N;b=(j+1)*2*math.pi/N
        rings=[(-.10,.193),(-.104,.267),(-.076,.318),(.076,.318),(.104,.267),(.10,.193)]
        for (x,r),(xx,rr) in zip(rings,rings[1:]):
            mesh.face([point(x,r,a),point(x,r,b),point(xx,rr,b),point(xx,rr,a)],TRIM)
        for sign in [-1,1]:
            mesh.face([point(sign*.103,.193,a),point(sign*.103,.193,b),point(sign*.104,.162,b),point(sign*.104,.162,a)],ALLOY)
            mesh.face([point(sign*.059,.175,a),point(sign*.059,.175,b),(sign*.059,0,0)],LINER)
            if j%8 in (0,3):
                # Five pairs of dished spokes, with a narrow fork at the rim.
                mesh.face([point(sign*.104,.168,a),point(sign*.104,.168,b+.035),
                           point(sign*.085,.052,b+.21),point(sign*.085,.052,a+.11)],ALLOY)
            mesh.face([point(sign*.092,.058,a),point(sign*.092,.058,b),(sign*.092,0,0)],ALLOY)
            if j%8==0:
                hub_y,hub_z=.038*math.cos(a+.35),.038*math.sin(a+.35)
                mesh.face([(sign*.096,hub_y+.009*math.cos(k*math.pi/3),
                            hub_z+.009*math.sin(k*math.pi/3)) for k in range(6)],TRIM)
    mesh.save("quarter-wheel")

body()
steering_wheel()
wheel()
