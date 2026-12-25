"""Original fitted regional clothing, generated from the authorized neutral cast.

No source Blender file is modified. Garments are independent, weighted surfaces
with ease, drape, physical rims, pockets, a rounded sole and repeatable UVs.
The companion export masks original faces only after this exact fit is built.
"""
from collections import defaultdict
from math import atan2, cos, exp, pi, sin, sqrt, tau
from pathlib import Path

import bpy
from mathutils import Matrix, Vector, kdtree

_CONVERT = Matrix.Rotation(-pi / 2, 4, "X")
_INVERSE = _CONVERT.inverted()
_UP = Vector((0, 1, 0))
_FITS = {}
_ARM = ("collar.", "upper_arm.", "forearm.", "hand.")
# Linear pigments: shirt cotton/canvas, trousers/denim, shoes and a low-sheen
# contrast ribbon. Role, wear and cloth are distinct instead of recolored skin.
_PALETTES = {
    "kavya": ((.075,.175,.182),(.045,.083,.112),(.105,.065,.035),(.032,.084,.092),.72),
    "dev": ((.047,.135,.122),(.051,.062,.072),(.048,.037,.026),(.235,.123,.049),.65),
    "mei": ((.27,.079,.111),(.059,.078,.108),(.054,.049,.043),(.105,.043,.065),.73),
    "amara": ((.38,.225,.066),(.108,.171,.193),(.095,.056,.035),(.18,.105,.031),.68),
    "ritu": ((.24,.071,.094),(.102,.095,.084),(.067,.043,.031),(.092,.036,.047),.64),
    "idris": ((.46,.213,.047),(.06,.091,.107),(.047,.039,.028),(.67,.48,.13),1.79),
    "elena": ((.083,.22,.116),(.086,.113,.126),(.071,.047,.033),(.039,.106,.055),.56),
    "mahesh": ((.086,.155,.187),(.136,.114,.079),(.046,.039,.034),(.052,.081,.096),1.81),
    "lin": ((.169,.095,.185),(.076,.083,.101),(.045,.034,.026),(.073,.043,.090),.73),
    "bisi": ((.145,.277,.164),(.118,.104,.077),(.082,.051,.028),(.065,.118,.072),.82),
    "sofia": ((.228,.176,.097),(.083,.101,.123),(.063,.041,.027),(.112,.080,.039),.68),
    "omar": ((.17,.215,.102),(.107,.105,.075),(.064,.048,.033),(.084,.103,.043),1.82),
}


def _clamp(x, low=0., high=1.):
    return max(low, min(high,x))


def _smooth(x):
    x = _clamp(x)
    return x*x*(3-2*x)


def _center(points):
    return sum(points, Vector()) / len(points)


def _horizontal(p):
    return Vector((p.x,0,p.z))


def _chain(a,b,c,y):
    first,last = (a,b) if y >= b.y else (b,c)
    t = _clamp((y-first.y)/(last.y-first.y))
    return first.lerp(last,t)


def _arm_fraction(p, weights, joints, height):
    side = '.L' if p.x >= 0 else '.R'
    shoulder, elbow, wrist = (joints[k+side] for k in ("upper_arm","forearm","hand"))
    arm = sum(weight for name,weight in weights.items() if name.startswith(_ARM))
    # Only classify a remote silhouette as arm when supported by its rig or
    # the widening A-pose gap. This avoids a stray auto-weight on a flank.
    # In these fitted A-pose rigs, fingers actually extend below the waist.
    # A hip-height cutoff alone accidentally assigned distal hands to trousers;
    # those duplicate patches looked like long fins as the wrists rotated.
    # Keep the distal hand region attached to the arm even below the waist.
    distal = (abs(p.x) >= abs(wrist.x)*.84
              and wrist.y-height*.18 <= p.y <= wrist.y+height*.025)
    if not distal and (p.y < height*.43 or not
        (arm > .47 and abs(p.x) > abs(shoulder.x)*.61
         or abs(p.x) > height*.168 and p.y > height*.46)):
        return None
    upper = elbow-shoulder
    lower = wrist-elbow
    t = (p-shoulder).dot(upper)/upper.length_squared
    return t if t <= 1 else 1+(p-elbow).dot(lower)/lower.length_squared


def body_visible(face, points, actor):
    """Original evaluated polygon membership is exact, not a color mask."""
    return face.index not in _FITS[actor]["covered"]


def _surface_uv(p, mode, height, joints, arm):
    side = '.L' if p.x >= 0 else '.R'
    if mode == 'shirt' and arm:
        a,b,c = (joints[n+side] for n in ("upper_arm","forearm","hand"))
        axis = (b-a).normalized() if p.y >= b.y else (c-b).normalized()
        center = _chain(a,b,c,p.y)
        tangent = Vector((0,0,1))
        cross = axis.cross(tangent).normalized()
        radial = p-center
        u = atan2(radial.dot(cross),radial.dot(tangent))/tau+.5
    else:
        center = Vector((0,0,joints["lumbar"].z))
        if mode in ("trousers","shoes") and p.y < joints["pelvis"].y*.96:
            a,b,c = (joints[n+side] for n in ("thigh","shin","foot"))
            center = _chain(a,b,c,p.y)
        u = atan2(p.x-center.x,p.z-center.z)/tau+.5
    return (_clamp(u),_clamp(p.y/height))


class _Mesh:
    def __init__(self, actor, mode, color, roughness, origin):
        self.actor, self.mode = actor,mode
        self.color, self.roughness = color,roughness
        self.origin = origin
        self.points, self.groups, self.uvs, self.faces = [],[],[],[]
        self.protected=set()

    def vertex(self,p,weights,uv):
        index = len(self.points)
        self.points.append(p.copy())
        self.groups.append(weights)
        self.uvs.append(uv)
        return index

    def face(self, indices):
        if len(set(indices)) != len(indices):
            return
        p,q,r = (self.points[i] for i in indices[:3])
        if (q-p).cross(r-p).length < .000005:
            return
        self.faces.append(tuple(indices))

    def make(self,scene):
        name = self.actor+" | original fitted "+self.mode
        data = bpy.data.meshes.new(name)
        data.from_pydata([_INVERSE@p + self.origin for p in self.points],[],self.faces)
        data.update()
        obj = bpy.data.objects.new(name,data)
        scene.collection.objects.link(obj)
        uv = data.uv_layers.new(name="Wardrobe")
        for polygon in data.polygons:
            polygon.use_smooth = self.mode != "seam"
            values = [self.uvs[data.loops[i].vertex_index] for i in polygon.loop_indices]
            # Keep the rear wrap discontinuity on the UV border; avoid
            # stretching a many-times repeated pattern across a single face.
            wraps = max(v[0] for v in values)-min(v[0] for v in values) > .70
            for loop,value in zip(polygon.loop_indices,values):
                uv.data[loop].uv = ((1. if value[0] < .25 else value[0]),value[1]) if wraps else value
        names = sorted({name for weights in self.groups for name in weights})
        groups = {name:obj.vertex_groups.new(name=name) for name in names}
        for i,weights in enumerate(self.groups):
            total = sum(weights.values())
            if total <= 0: raise ValueError(name+" has an unweighted vertex")
            for k,v in weights.items():
                if v > 0: groups[k].add([i],v/total,'REPLACE')
        obj["wardrobe_color"] = self.color
        obj["wardrobe_roughness"] = self.roughness
        # Never simplify the exact mask border or its thickness/pocket
        # geometry. Verify the protected positions after the reduction.
        target={"shirt":2100,"trousers":1650}.get(self.mode)
        tris=sum(len(f)-2 for f in self.faces)
        if target and tris>target:
            keep=obj.vertex_groups.new(name="wardrobe_interior")
            interior=list(set(range(len(self.points)))-self.protected)
            if interior: keep.add(interior,1.,'REPLACE')
            mod=obj.modifiers.new("bounded garment interior","DECIMATE")
            mod.ratio=target/tris
            mod.vertex_group=keep.name
            mod.vertex_group_factor=1000
            bpy.context.view_layer.update()
            deps=bpy.context.evaluated_depsgraph_get()
            evaluated=obj.evaluated_get(deps)
            reduced=evaluated.to_mesh()
            lookup=kdtree.KDTree(len(reduced.vertices))
            for v in reduced.vertices: lookup.insert(v.co,v.index)
            lookup.balance()
            dropped=sum(lookup.find(data.vertices[i].co)[2]>.00005 for i in self.protected)
            evaluated.to_mesh_clear()
            if dropped:
                # A Blender version or topology that collapses the exact
                # seam is refused, not silently allowed to expose body holes.
                obj.modifiers.remove(mod)
                print("WARDROBE BORDER REFUSAL",self.actor,self.mode,dropped,flush=True)
        return obj,self.mode


def build_garments(actor, body, rig, scene):
    """Return [(mesh object, material mode)]; use the caller's REST mesh."""
    colors = _PALETTES[actor]
    origin = rig.matrix_world.translation.copy()
    joints = {b.name:_CONVERT@(rig.matrix_world@b.head_local-origin) for b in rig.data.bones}
    deps = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(deps)
    source = ev.to_mesh(preserve_all_data_layers=True,depsgraph=deps)
    points = [_CONVERT@(body.matrix_world@v.co-origin) for v in source.vertices]
    nmat = body.matrix_world.to_3x3().inverted().transposed()
    normals = [(_CONVERT.to_3x3()@(nmat@v.normal)).normalized() for v in source.vertices]
    names = {g.index:g.name for g in body.vertex_groups}
    weights = [{names[g.group]:float(g.weight) for g in v.groups
                if g.group in names and g.weight>0 and names[g.group] in joints} for v in source.vertices]
    for i,weight in enumerate(weights):
        if not weight:
            # The fitted source is expected to be bound. Nearest canonical
            # joint is a bounded fallback for a newly introduced source vertex.
            weights[i] = {min(joints,key=lambda n:(points[i]-joints[n]).length_squared):1.}
    height = max(p.y for p in points)
    waist = height*.566
    ankle = joints['foot.L'].y
    neck = joints["neck"].y
    arms = [_arm_fraction(p,w,joints,height) for p,w in zip(points,weights)]
    polygons = [tuple(poly.vertices) for poly in source.polygons]
    memberships = {mode:[] for mode in ("shirt","trousers","shoes")}
    torso = set()
    covered = set()

    for fi,face in enumerate(polygons):
        p = _center([points[i] for i in face])
        group = defaultdict(float)
        for i in face:
            for name,w in weights[i].items(): group[name] += w/len(face)
        arm = _arm_fraction(p,group,joints,height)
        if arm is not None:
            if arm <= colors[4] and p.y > waist-height*.075:
                memberships["shirt"].append(face)
                covered.add(fi)
            continue
        # Crew neckline, a little lower at the front. Shirt length and
        # trouser rise intentionally overlap under the actual hem.
        collar = neck-height*.038 + min(height*.057,abs(p.x)*.60)
        if p.z < joints["neck"].z: collar += height*.014
        if waist-height*.052 <= p.y < collar:
            memberships["shirt"].append(face)
            torso.update(face)
            covered.add(fi)
        if ankle-height*.016 < p.y < waist+height*.018:
            memberships["trousers"].append(face)
            covered.add(fi)
        if p.y <= ankle+height*.018 and abs(p.x)<height*.19:
            memberships["shoes"].append(face)
            covered.add(fi)
    ev.to_mesh_clear()
    if not all(memberships.values()): raise ValueError("incomplete region masks: "+actor)
    _FITS[actor] = {"covered":covered}

    # Coarser cross-sectional envelope relaxes the front and back of the
    # shirt into a fabric drape, rather than copying body detail. Its blended
    # silhouette still follows the individual actor and the actual skeleton.
    torso_profile = []
    low,high = waist-height*.07,neck-height*.025
    for step in range(17):
        y = low + (high-low)*step/16
        band = [points[i] for i in torso if abs(points[i].y-y)<height*.037 and arms[i] is None]
        if len(band)>6:
            xs = sorted(abs(p.x) for p in band)
            zs = sorted(p.z for p in band)
            left,right = zs[int(len(zs)*.06)],zs[min(len(zs)-1,int(len(zs)*.94))]
            torso_profile.append((y,xs[min(len(xs)-1,int(len(xs)*.92))],(right-left)*.5,(right+left)*.5))
    # Smooth measured cross-sections vertically before sampling cloth. A
    # cotton panel bridges adjacent body landmarks instead of inheriting
    # every chest/waist indentation from the underlying anatomical mesh.
    if len(torso_profile)>2:
        raw=torso_profile
        torso_profile=[]
        for k,row in enumerate(raw):
            nearby=raw[max(0,k-2):min(len(raw),k+3)]
            dims=tuple(sum(v[d] for v in nearby)/len(nearby) for d in range(1,4))
            torso_profile.append((row[0],*dims))
    builders = {mode:_Mesh(actor,mode,color,roughness,origin) for mode,color,roughness in
                (("shirt",colors[0],.78),("trousers",colors[1],.83),("shoes",colors[2],.58),("seam",colors[3],.72))}

    shell_faces = {}
    for mode,faces in memberships.items():
        # The hidden original feet are replaced with a rounded authored
        # upper and sole loft below. Never carry 4k anatomically tiny toe/
        # sole triangles into the game as leather.
        if mode=="shoes":
            continue
        builder=builders[mode]
        used={i for f in faces for i in f}
        edges=defaultdict(list)
        neighbors=defaultdict(set)
        for face in faces:
            for a,b in zip(face,face[1:]+face[:1]):
                edges[tuple(sorted((a,b)))].append((a,b,face))
                neighbors[a].add(b);neighbors[b].add(a)
        boundary = {i for edge,refs in edges.items() if len(refs)==1 for i in edge}
        shaped={}
        for i in used:
            p,n=points[i],normals[i]
            arm=arms[i] is not None
            if mode=="shirt":
                # Measured ease in metres, with thicker shoulder and lower
                # hem. Fine folds concentrate near the elbow, waist and edge.
                # Loose cotton has measurable ease under the arm and a
                # released waist, rather than tracing the skin silhouette.
                ease=(.037 if not arm else .012)+.019*(1-_smooth((p.y-waist+.05)/.16))
                offset=n*ease
                offset.y *= .42
                q=p+offset
                if not arm and torso_profile and low<=p.y<=high:
                    _,rw,rd,mz=min(torso_profile,key=lambda row:abs(row[0]-p.y))
                    radial=Vector((p.x,0,p.z-mz))
                    if radial.length>.008:
                        direction=radial.normalized()
                        radius=1/sqrt((direction.x/max(.04,rw+.038))**2+(direction.z/max(.04,rd+.036))**2)
                        gap=max(0,radius-radial.length-ease)
                        q += direction*(gap*.78)
                wrinkle=(.0020*sin(p.y*47+p.x*13)+.0014*sin(p.y*81-p.z*12))*(
                    .34+.66*(1-_smooth((p.y-waist+.05)/.17)))
                if arm: wrinkle+=.0018*cos(p.y*76+p.z*22)
                q+=_horizontal(n)*wrinkle
            elif mode=="trousers":
                knee=joints['shin.L'].y
                # Relax the thigh and calf; bunch near each knee and cuff.
                ease=.022+.014*_smooth((p.y-ankle)/.38)
                if p.y>waist-.08: ease=.019
                q=p+Vector((n.x,n.y*.17,n.z))*ease
                knee_fold=exp(-((p.y-knee)/.075)**2)*sin(p.y*94+p.x*15)
                hem_fold=exp(-((p.y-ankle-.09)/.058)**2)*cos(p.y*136-p.z*21)
                q+=_horizontal(n)*(.0047*knee_fold+.0041*hem_fold+.0012*sin(p.y*31+p.z*37))
            else:
                q=p+Vector((n.x*.015,n.y*.011,n.z*.020))
                # Upper leather sits above a real separate sole. Round off
                # the toes and keep the outsole at the original floor.
                q.y=max(.022,q.y)
            shaped[i]=q
        # Relax high-frequency body-vertex contours without altering hems.
        # The independent mesh no longer copies anatomical surface detail.
        for _ in range(4):
            next_shape={}
            for i,p in shaped.items():
                adjacent=neighbors[i]
                if i in boundary or not adjacent: next_shape[i]=p;continue
                average=_center([shaped[j] for j in adjacent])
                q=p.lerp(average,.34 if mode=="shoes" else .25)
                q.y=max(.022,q.y) if mode=="shoes" else q.y
                next_shape[i]=q
            shaped=next_shape
        vertex={}
        for i in sorted(used):
            vertex[i]=builder.vertex(shaped[i],weights[i],_surface_uv(shaped[i],mode,height,joints,arms[i] is not None))
        for f in faces: builder.face([vertex[i] for i in f])
        builder.protected.update(vertex[i] for i in boundary)
        # Retain one ring around each hem so the rim remains smooth and
        # the skin/clothing seam has the same deformation after simplification.
        builder.protected.update(vertex[i] for j in boundary for i in neighbors[j])
        shell_faces[mode]=(shaped,faces,vertex)
        # Cloth thickness and actual contrast binding around the sleeve,
        # neck, waistband and cuff. The original body patch is not drawn.
        # A narrow top surface band follows the fitted shell, sharing weights.
        if mode != "shoes":
            seam=builders["seam"]
            inner={}; outer={}
            rim_edges=[refs[0] for refs in edges.values() if len(refs)==1]
            rim_neighbours=defaultdict(set)
            inward=defaultdict(lambda: Vector((0,0,0)))
            for a,b,face in rim_edges:
                rim_neighbours[a].add(b);rim_neighbours[b].add(a)
                centre=_center([shaped[i] for i in face])
                for i in (a,b):
                    tangent=centre-shaped[i]
                    tangent-=normals[i]*tangent.dot(normals[i])
                    if tangent.length>1e-7: inward[i]+=tangent.normalized()
            # Extend the binding continuously beyond the polygon mask and
            # smooth its visible edge. This is an actual folded hem/neckband,
            # not a darker painted zigzag following the source triangle cut.
            rim={}
            for i in boundary:
                direction=inward[i]
                if direction.length<1e-7: direction=normals[i].cross(_UP)
                if direction.length<1e-7: direction=Vector((1,0,0))
                inward[i]=direction.normalized()
                width=.012 if mode=="shirt" and arms[i] is None else .009
                rim[i]=shaped[i]-inward[i]*width+normals[i]*.005
            for _ in range(4):
                smoothed={}
                for i,p in rim.items():
                    adjacent=rim_neighbours[i]
                    q=p.lerp(_center([rim[j] for j in adjacent]),.40) if len(adjacent)==2 else p
                    behind=(q-shaped[i]).dot(inward[i])
                    if behind>-.004: q-=inward[i]*(behind+.004)
                    delta=q-shaped[i]
                    if delta.length>.044: q=shaped[i]+delta.normalized()*.044
                    smoothed[i]=q
                rim=smoothed
            # Where the upper opening is a closed simple ring, replace its
            # jagged triangle-cut contour by an evenly sampled fitted crew
            # neckline. Preserve original winding and return-to-skin topology.
            if mode == "shirt":
                remaining=set(boundary)
                while remaining:
                    first=min(remaining); component={first}; queue=[first]
                    while queue:
                        a=queue.pop()
                        for b in rim_neighbours[a]:
                            if b not in component: component.add(b); queue.append(b)
                    remaining-=component
                    if len(component)<10 or any(len(rim_neighbours[i])!=2 for i in component):
                        continue
                    centre=_center([rim[i] for i in component])
                    if centre.y < neck-height*.09 or abs(centre.x)>height*.035:
                        continue
                    # Circular ordering follows topology, not sorted angles,
                    # avoiding crossing strips when the source loop folds.
                    ordered=[first]; prev=first; cur=min(rim_neighbours[first])
                    while cur!=first and cur not in ordered:
                        ordered.append(cur)
                        nxt=next(j for j in rim_neighbours[cur] if j!=prev)
                        prev,cur=cur,nxt
                    if len(ordered)!=len(component) or cur!=first: continue
                    cx=centre.x; cz=centre.z
                    rx=max(.05,min(height*.102,max(abs(rim[i].x-cx) for i in component)))
                    rz=max(.04,min(height*.086,max(abs(rim[i].z-cz) for i in component)))
                    area=sum((rim[a].x-cx)*(rim[b].z-cz)-(rim[b].x-cx)*(rim[a].z-cz)
                             for a,b in zip(ordered,ordered[1:]+ordered[:1]))
                    orient=1 if area<0 else -1
                    angle=atan2((rim[first].x-cx)/rx,(rim[first].z-cz)/rz)
                    # Preserve the front/back drop but remove high-frequency
                    # spikes and make the cloth-covered edge continuous.
                    for j,i in enumerate(ordered):
                        t=angle+orient*tau*j/len(ordered)
                        regular=Vector((cx+rx*sin(t),centre.y-.015*cos(t),cz+rz*cos(t)))
                        q=rim[i].lerp(regular,.73)
                        delta=q-shaped[i]
                        if delta.length>.065: q=shaped[i]+delta.normalized()*.065
                        rim[i]=q
            for i,q in rim.items():
                uv=_surface_uv(q,mode,height,joints,arms[i] is not None)
                outer[i]=builder.vertex(q,weights[i],uv)
                # The return surface must close against the exposed body's
                # actual mask boundary, not just a second offset copy of
                # the cloth edge. It shares the original vertex weights and
                # terminates slightly inside skin to avoid open gaps.
                close=points[i]-normals[i]*.003
                inner[i]=builder.vertex(close,weights[i],_surface_uv(close,mode,height,joints,arms[i] is not None))
                builder.protected.update((outer[i],inner[i]))
            for a,b,face in rim_edges:
                builder.face([vertex[b],vertex[a],outer[a],outer[b]])
                builder.face([outer[b],outer[a],inner[a],inner[b]])
            # Avoid the previous nearly coplanar dark trim overlay: its
            # independent triangles z-fought and exposed jagged outlines.
            # Same-material folded binding is a true continuous surface.

    # Fitted shoes. These independent lofts replace the tiny source toe
    # triangles entirely. Seven rounded longitudinal sections form an
    # anatomical toe box, heel counter, leather upper and closed outsole.
    shoes=builders["shoes"]
    seam=builders["seam"]
    for side in (".L",".R"):
        sign=1 if side==".L" else -1
        foot, toe = joints["foot"+side], joints["toe"+side]
        samples=[p for p in points if p.x*sign>0 and p.y<ankle+.005 and abs(p.x-foot.x)<height*.14]
        left=min(p.x for p in samples)-.012;right=max(p.x for p in samples)+.012
        back=min(p.z for p in samples)-.014;front=max(p.z for p in samples)+.018
        cx=(left+right)*.5
        rx=(right-left)*.5
        # Width and upper height in source-foot dimensions. At the instep the
        # shoe overlaps the trouser cuff, hiding the ankle mask completely.
        profile=[(.00,.46,.055),(.07,.72,.078),(.22,.83,ankle+.029),
                 (.39,.87,ankle+.018),(.58,.99,.075),(.79,1.,.058),
                 (.94,.75,.044),(1.,.30,.035)]
        def w(z):
            blend=_smooth((z-toe.z+.025)/.061)
            return {"foot"+side:1.-blend,"toe"+side:blend}
        def sample(t,width,top,j):
            z=back+(front-back)*t
            angle=pi*j/10
            x=cx+rx*width*cos(angle)
            y=.026+(top-.026)*sin(angle)
            p=Vector((x,y,z))
            return p,w(z),(_clamp((x-left)/(right-left)),t)
        sections=[]
        for t,width,top in profile:
            sections.append([shoes.vertex(*sample(t,width,top,j)) for j in range(11)])
        for i in range(len(sections)-1):
            for j in range(10):
                shoes.face([sections[i][j+1],sections[i+1][j+1],sections[i+1][j],sections[i][j]])
        for k in (0,len(sections)-1):
            row=sections[k]
            p=_center([shoes.points[i] for i in row])
            p.y=.027
            anchor=shoes.vertex(p,w(p.z),(.5,float(k>0)))
            for j in range(10):
                shoes.face([anchor,row[j+1],row[j]] if k==0 else [anchor,row[j],row[j+1]])
        contour=[]
        for t,width,_ in profile: contour.append((cx+rx*width,back+(front-back)*t))
        for t,width,_ in reversed(profile): contour.append((cx-rx*width,back+(front-back)*t))
        rings=[];band=[]
        for y,scale,material in [(0.,.97,shoes),(.027,1.,shoes),(.027,1.01,seam),(.035,.99,seam)]:
            ring=[]
            for x,z in contour:
                x=cx+(x-cx)*scale
                ring.append(material.vertex(Vector((x,y,z)),w(z),(_clamp((x-left)/(right-left)),_clamp((z-back)/(front-back)))))
            (rings if material is shoes else band).append(ring)
        for material,rs in [(shoes,rings),(seam,band)]:
            for i in range(len(contour)):
                j=(i+1)%len(contour)
                material.face([rs[0][i],rs[1][i],rs[1][j],rs[0][j]])
        cz=(back+front)*.5
        bottom=shoes.vertex(Vector((cx,0,cz)),{"foot"+side:1},(.5,.5))
        top=shoes.vertex(Vector((cx,.027,cz)),{"foot"+side:1},(.5,.5))
        for i in range(len(contour)):
            j=(i+1)%len(contour)
            shoes.face([bottom,rings[0][i],rings[0][j]])
            shoes.face([top,rings[1][j],rings[1][i]])
        # Three short lace bars lie on the section's actual upper, with a
        # narrow highlight from the seam pigment.
        for index in (2,3,4):
            t,width,top=profile[index]
            z=back+(front-back)*t
            lace=[]
            for j in (4,6):
                p,_,uv=sample(t,width,top,j)
                for dz in (-.003,.003):
                    q=p+Vector((0,.0026,dz))
                    lace.append(seam.vertex(q,w(z),uv))
            seam.face([lace[0],lace[2],lace[3],lace[1]])

    # Fitted chest pocket, raised lightly from the existing shirt surface
    # using ray hits on its own triangulated shell (never a floating box).
    if actor in {"dev","idris","mei","mahesh","omar","lin","kavya"}:
        from mathutils.bvhtree import BVHTree
        shirt=builders["shirt"]
        shaped,faces,vertex=shell_faces["shirt"]
        verts=sorted(shaped)
        local={v:i for i,v in enumerate(verts)}
        triangles=[];original=[]
        for f in faces:
            for j in range(1,len(f)-1):
                ids=(f[0],f[j],f[j+1])
                triangles.append(tuple(local[i] for i in ids));original.append(ids)
        tree=BVHTree.FromPolygons([shaped[i] for i in verts],triangles,all_triangles=True)
        centerx=height*.053
        pocket_width=height*.058; pocket_height=height*.055
        center_y=neck-height*.131
        grid=[]
        # A 3x3 patch gives a curved pocket without a straight protruding box.
        for iy in range(3):
            row=[]
            for ix in range(3):
                x=centerx+pocket_width*(ix-1)*.5
                y=center_y+pocket_height*(iy-1)*.5
                p,n,index,_=tree.ray_cast(Vector((x,y,1)),Vector((0,0,-1)),2)
                if p is None: row.append(None);continue
                ids=original[index]
                nearest=min(ids,key=lambda i:(shaped[i]-p).length_squared)
                q=p+n*(.003+.006*(1-abs(ix-1))*(1-abs(iy-1)))
                row.append((q,weights[nearest]))
            grid.append(row)
        if all(v is not None for row in grid for v in row):
            pids=[[shirt.vertex(p,w,_surface_uv(p,"shirt",height,joints,False)) for p,w in row] for row in grid]
            shirt.protected.update(i for row in pids for i in row)
            for iy in range(2):
                for ix in range(2):
                    shirt.face([pids[iy][ix],pids[iy][ix+1],pids[iy+1][ix+1],pids[iy+1][ix]])
            # Small stitched lip visible at the pocket entry.
            for j in range(2):
                a,wa=grid[2][j];b,wb=grid[2][j+1]
                n=Vector((0,0,.0017))
                q=(a+n,b+n,b+n+_UP*.003,a+n+_UP*.003)
                seam.face([seam.vertex(p,w,_surface_uv(p,"shirt",height,joints,False))
                           for p,w in zip(q,(wa,wb,wb,wa))])
        # Dev retains a plain work shirt. A formerly projected bib patch
        # had discontinuous nearest-vertex weights and intersected the cloth
        # in seated and greeting poses; it needs an independently rigged apron.
    return [builder.make(scene) for builder in builders.values() if builder.faces]


def write_fabric_maps(directory):
    """512px periodic original textile/leather neutral maps; roughness in G."""
    directory=Path(directory); directory.mkdir(parents=True,exist_ok=True)
    size=512
    for family in ("fabric","shoe"):
        names={channel:directory/f"regional-wardrobe-{family}-{channel}.rgba" for channel in ("base","normal","roughness")}
        if all(path.is_file() and path.stat().st_size==size*size*4 for path in names.values()):
            continue
        relief=[]
        def noise(x,y):
            n=((x%size)*374761393+(y%size)*668265263)&0xffffffff
            n=((n^(n>>13))*1274126177)&0xffffffff
            return ((n^(n>>16))&0xffff)/65535.
        for y in range(size):
            for x in range(size):
                if family=="fabric":
                    # Periodic warp/weft crossing and yarn-scale irregularity.
                    a=cos(tau*x*64/size);b=cos(tau*y*64/size)
                    weave=(-1)**((x*64//size+y*64//size)%2)
                    h=.45+.11*a+.11*b+.055*weave*(a-b)+.055*(noise(x,y)-.5)
                else:
                    h=.47+.065*cos(tau*x*43/size+2*sin(tau*y*37/size))+.042*sin(tau*y*59/size)+.055*(noise(x,y)-.5)
                relief.append(h)
        base,normal,rough=bytearray(),bytearray(),bytearray()
        for y in range(size):
            for x in range(size):
                h=relief[y*size+x]
                dx=(relief[y*size+(x+1)%size]-relief[y*size+(x-1)%size])*.84
                dy=(relief[((y+1)%size)*size+x]-relief[((y-1)%size)*size+x])*.84
                length=sqrt(dx*dx+dy*dy+1)
                def byte(v):return round(_clamp(v)*255)
                v=byte((.90 if family=="fabric" else .88)+(h-.47)*.26)
                base.extend((v,v,v,255))
                normal.extend((byte(.5-.5*dx/length),byte(.5-.5*dy/length),byte(.5+.5/length),255))
                r=byte((.78 if family=="fabric" else .52)+(h-.47)*.18)
                rough.extend((0,r,0,255))
        for channel,data in (("base",base),("normal",normal),("roughness",rough)):
            names[channel].write_bytes(data)
