"""Loft opaque scalp locks and a plait onto the selected original Blender groom."""
import base64
import math

from mathutils import Vector
from mathutils.bvhtree import BVHTree


def add_locks(groom, hair, hero, vertices, indices, materials, submeshes, graph):
    evaluated = groom.evaluated_get(graph)
    mesh = evaluated.to_mesh()
    world = [groom.matrix_world @ v.co for v in mesh.vertices]
    surface = BVHTree.FromPolygons(world, [p.vertices[:] for p in mesh.polygons])
    evaluated.to_mesh_clear()
    top = max(p.z for p in world)
    center = Vector((0, .071, top - (.099 if hero else .128)))
    axes = Vector((.091, .096, .103)) if hero else Vector((.102, .108, .123))

    # A lock has two bevelled faces above the undercoat and ends in a narrow tip.
    # Width runs along U; the packed mipmapped texture follows the lock along V.
    # Give the undercoat continuous directional variation between raised locks.
    # Longitude follows forehead to nape. Latitude runs outwards from the part.
    shell_draw = submeshes[-1]
    shell_indices = indices[shell_draw["indexStart"]:shell_draw["indexStart"]+shell_draw["indexCount"]]
    for i in set(shell_indices):
        x,z,minus_y = vertices[i][:3]
        d = Vector((x,-minus_y,z)) - center
        u = math.atan2(d.z,-d.y)/(2*math.pi) % 1
        v = .5 + math.asin(max(-1,min(1,d.normalized().x)))/math.pi
        vertices[i][6:] = [round(u,5),round(v,5)]
    undercoat=bytearray()
    for y in range(96):
        side=(y+.5)/96-.5
        for x in range(128):
            t=(x+.5)/128
            flow=t-.10*abs(side+.06)+.035*math.sin(side*5+t*2*math.pi)
            fine=math.sin(flow*2*math.pi*39+.45*math.sin(t*2*math.pi*8))
            low=math.sin(flow*2*math.pi*12+.9*math.sin(side*7))
            luma=round(211+17*low+11*fine)
            undercoat.extend((luma,luma,luma,255))
    shell_draw["material"] = len(materials)
    materials.append(dict(linearColor=[.049,.029,.019],metallicRoughness=dict(metallic=0,roughness=.66),
        baseColor=dict(width=128,height=96,srgbRGBA=base64.b64encode(undercoat).decode())))
    start = len(indices)
    def loft(points, normals, widths, lifts, column):
        prev = None
        for k, (pos, outward, width, lift) in enumerate(zip(points, normals, widths, lifts)):
            tangent = (points[min(k + 1, len(points)-1)] - points[max(0,k-1)]).normalized()
            transverse = outward.cross(tangent).normalized()
            n = tangent.cross(transverse).normalized()
            row = []
            for side in (-1, 0, 1):
                p = pos + width * side * transverse + n * (lift if side == 0 else .0005)
                normal = (n + side * .29 * transverse).normalized()
                u = (column + .5 + .46 * side) / 4
                row.append(len(vertices))
                vertices.append([round(v,5) for v in (p.x,p.z,-p.y,normal.x,normal.z,-normal.y,
                                                       u,k/(len(points)-1))])
            if prev:
                for j in range(2):
                    for tri in [(prev[j],row[j],prev[j+1]),(prev[j+1],row[j],row[j+1])]:
                        a,b,c = (Vector(vertices[i][:3]) for i in tri)
                        if (b-a).cross(c-a).length_squared >= 1.2e-10:
                            indices.extend(tri)
            prev = row

    def shell(t, s):
        direction = Vector((math.sin(s), -math.cos(t)*math.cos(s), math.sin(t)*math.cos(s)))
        ray = Vector([d*a for d,a in zip(direction,axes)]).normalized()
        p, n, _, _ = surface.ray_cast(center + ray*.28, -ray, .245)
        if p is None or (p-center).dot(ray)<.045:
            return None
        if n.dot(ray)<0: n.negate()
        return p, (ray*.6+n*.4).normalized()

    rows = 7 if hero else 11
    for side in (-1,1):
        for j in range(rows):
            points, normals, widths, lifts = [],[],[],[]
            angle = .37 + 2.40*(j+.25+.13*math.sin(j*2.8+side))/rows
            for k in range(5):
                f = k/4
                # Kavya sweeps both sides back to her braid. Dev has a lower side part
                # and his longer section crosses the crown before turning at the temple.
                part = -.15 if hero else -.42
                sweep = (1.37 + .20*math.sin(angle)) * f
                result = shell(angle + (.25 if hero else .14)*f, part + side*sweep)
                if result is None:
                    break
                p,n = result
                points.append(p); normals.append(n)
                profile = [.32,.97,1,.75,.16][k]
                widths.append(profile*(.012 if hero else .0095))
                lifts.append(profile*(.004 if hero else .006))
            if len(points)>=3:
                loft(points,normals,widths,lifts,(j+(side>0))%4)

    # Trace the actual rim before laying a few short tapered locks onto the forehead.
    # The sparse underlying scalp ends abruptly; these ends soften that silhouette.
    body_draw = submeshes[0]
    skin_faces = indices[:body_draw["indexCount"]]
    skin = BVHTree.FromPolygons([Vector((v[0],-v[2],v[1])) for v in vertices],
                               [skin_faces[i:i+3] for i in range(0,len(skin_faces),3)])
    for side in (-1,1):
        for j in range(4):
            across = side*(.16 + j*.26)
            rim = next((k*.035-.75 for k in range(45) if shell(k*.035-.75,across)), None)
            if rim is None: continue
            points,normals=[],[]
            for k,(elevation,shift) in enumerate([(.34,-.18),(.16,-.08),(.015,.015),(-.09-.018*j,.08)]):
                s = across+side*shift
                pos = shell(rim+elevation,s)
                if k==3 or pos is None:
                    t=rim+elevation
                    ray=Vector((math.sin(s)*axes.x,-math.cos(t)*math.cos(s)*axes.y,
                                math.sin(t)*math.cos(s)*axes.z)).normalized()
                    hit,n,_,_=skin.ray_cast(center+ray*.28,-ray,.24)
                    if hit is None: break
                    pos=hit+n*.0018,n
                points.append(pos[0]); normals.append(pos[1])
            if len(points)==4:
                loft(points,normals,[.003,.006,.004,.0013],[.001,.003,.0025,.001],j)

    if hero:
        # Trace the actual pony fibers below the nape in horizontal slices. Interleave
        # three tapered bundles round that centerline to keep the plait clear of the neck.
        fibers = [hair.matrix_world @ p.co.to_3d() for sp in hair.data.splines
                  for p in sp.points if p.co.z < 1.56]
        tail = [p for p in fibers if p.y>.14 and p.z < center.z-.05]
        bottom, shoulder = min(p.z for p in tail), center.z-.05
        rings=[]
        for i in range(10):
            z=shoulder+(bottom-shoulder)*i/9
            ring=[p for p in tail if abs(p.z-z)<.014]
            if not ring: ring=sorted(tail,key=lambda p:abs(p.z-z))[:30]
            bounds=[(min(p[a] for p in ring),max(p[a] for p in ring)) for a in (0,1)]
            rings.append((Vector((sum(bounds[0])/2,sum(bounds[1])/2,z)),
                          [(hi-lo)*.5+.002 for lo,hi in bounds]))
        for j in range(3):
            points,normals,widths,lifts=[],[],[],[]
            for i,(c,r) in enumerate(rings):
                f=i/9
                angle=2*math.pi*(j/3+1.38*f)
                n=Vector((math.cos(angle),math.sin(angle),0))
                points.append(c+Vector((n.x*r[0],n.y*r[1],0)))
                normals.append(n); widths.append(.012*(1-.62*f))
                lifts.append(.005*(1-.63*f))
            loft(points,normals,widths,lifts,j)

    pixels=bytearray()
    for y in range(64):
        for x in range(64):
            u=(x%16+.5)/16
            fiber=math.sin(2*math.pi*(u*5+.12*math.sin(y*.11+x//16)))
            broad=math.sin(math.pi*u)
            v=min(1,.60+.27*broad+.075*fiber+.04*(x//16))
            pixels.extend((round(248*v),round(232*v),round(218*v),255))
    mat=len(materials)
    materials.append(dict(linearColor=[.062,.037,.025] if hero else [.053,.034,.023],
        metallicRoughness=dict(metallic=0,roughness=.64 if hero else .66),
        baseColor=dict(width=64,height=64,srgbRGBA=base64.b64encode(pixels).decode())))
    count=len(indices)-start
    if not 150 <= count//3 <= 650: raise ValueError(("groom coverage",count//3))
    submeshes.append(dict(indexStart=start,indexCount=count,material=mat))
    print("Swept lock triangles",count//3,flush=True)
