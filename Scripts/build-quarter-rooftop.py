"""Build a fictional rooftop cell installation in Monsoon's v5 mesh format.

Local origin: roof surface at y=0; footprint is 3.2 x 3.2 m.
This is a scenery asset, not a climbable or interactive installation.
"""
import json
import math
import sys
from pathlib import Path

PALETTE = (
    ((.31, .33, .33), .10, .85),  # concrete ballast
    ((.28, .31, .32), .68, .43),  # weathered galvanized frame
    ((.62, .64, .60), .02, .68),  # antenna radome
    ((.049, .054, .053), .07, .76),  # sheathed cable
    ((.24, .27, .23), .30, .52),  # service cabinet
)

def sub(a, b):
    return tuple(x-y for x, y in zip(a, b))

def cross(a, b):
    return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])

def unit(v):
    n = math.sqrt(sum(x*x for x in v))
    if n <= 1e-9:
        raise ValueError("Degenerate face or strut")
    return tuple(x/n for x in v)

class Mesh:
    def __init__(self):
        self.vertices = []
        self.batches = [[] for _ in PALETTE]

    def face(self, points, material):
        n = unit(cross(sub(points[1], points[0]), sub(points[2], points[0])))
        first = len(self.vertices)
        uv = ((0,0), (1,0), (1,1), (0,1))
        for p, t in zip(points, uv):
            self.vertices.append([*[round(x, 5) for x in p], *[round(x, 6) for x in n], *t])
        self.batches[material].extend((first, first+1, first+2, first, first+2, first+3))

    def oriented_box(self, center, axes, widths, mat):
        p = [
            tuple(center[i] + sum(sign[j]*widths[j]*axes[j][i]*.5 for j in range(3)) for i in range(3))
            for sign in ((-1,-1,-1),(1,-1,-1),(-1,1,-1),(1,1,-1),(-1,-1,1),(1,-1,1),(-1,1,1),(1,1,1))
        ]
        for f in ((0,2,3,1),(4,5,7,6),(0,4,6,2),(1,3,7,5),(2,6,7,3),(0,1,5,4)):
            self.face([p[i] for i in f], mat)

    def box(self, center, widths, mat, yaw=0):
        c, s = math.cos(yaw), math.sin(yaw)
        self.oriented_box(center, ((c,0,-s),(0,1,0),(s,0,c)), widths, mat)

    def strut(self, a, b, width, mat=1):
        d = sub(b, a)
        axis = unit(d)
        x = unit(cross((0,1,0) if abs(axis[1]) < .92 else (0,0,1), axis))
        z = cross(x, axis)
        mid = tuple((u+v)*.5 for u,v in zip(a,b))
        self.oriented_box(mid, (x,axis,z), (width, math.sqrt(sum(t*t for t in d)),width), mat)

    def document(self):
        indices, submeshes = [], []
        for i, group in enumerate(self.batches):
            if group:
                submeshes.append(dict(indexStart=len(indices), indexCount=len(group), material=i))
                indices += group
        if len(self.vertices) > 2944 or len(indices) > 4416:
            raise ValueError("Rooftop scenery exceeds its vertex/index budget")
        materials = [dict(id=i, linearColor=c, metallicRoughness=dict(metallic=m,roughness=r))
                     for i,(c,m,r) in enumerate(PALETTE)]
        return dict(version=5, vertices=self.vertices, indices=indices, materials=materials,
                    submeshes=submeshes)

def build():
    mesh = Mesh()
    def corners(y, r):
        return [(x*r,y,z*r) for x,z in ((-1,-1),(1,-1),(1,1),(-1,1))]
    for x,_,z in corners(0,.72):
        mesh.box((x,.095,z),(.52,.19,.52),0)
        mesh.box((x,.21,z),(.28,.045,.28),1)
    levels = [corners(*level) for level in ((.22,.72),(1.50,.64),(2.80,.52),(4.05,.40),(5.15,.32))]
    for lower, upper in zip(levels,levels[1:]):
        for i,(a,b) in enumerate(zip(lower,upper)):
            j=(i+1)%4
            mesh.strut(a,b,.075)
            mesh.strut(a,lower[j],.056)
            mesh.strut(a,upper[j],.044)
            if i%2==0:
                mesh.strut(lower[j],b,.044)
    for i,a in enumerate(levels[-1]):
        mesh.strut(a,levels[-1][(i+1)%4],.056)
    for i in range(3):
        yaw = i*2*math.pi/3
        s,c = math.sin(yaw), math.cos(yaw)
        for y in (4.35,5.45):
            mesh.strut((s*.29,y,c*.29),(s*.72,y,c*.72),.056)
        mesh.box((s*.76,4.94,c*.76),(.29,1.46,.12),2,yaw)
        mesh.box((s*.685,4.94,c*.685),(.15,1.23,.06),1,yaw)
        mesh.strut((s*.72,4.20,c*.72),(s*.41,3.77,c*.41),.034,3)
        mesh.strut((s*.41,3.77,c*.41),(s*.55,.33,c*.55),.034,3)
    mesh.box((1.20,.10,.81),(.70,.20,.54),0)
    mesh.box((1.20,.57,.81),(.60,.76,.45),4)
    mesh.box((1.20,.96,.81),(.64,.06,.51),1)
    mesh.box((1.20,.56,1.04),(.56,.62,.028),4)
    mesh.box((1.41,.54,1.071),(.034,.10,.024),1)
    for i in range(4):
        mesh.box((1.11,.40+i*.060,1.059),(.22,.023,.019),3)
    mesh.strut((1.08,.26,.75),(.56,.15,.56),.040,3)
    return mesh.document()

if __name__ == "__main__":
    output = Path(sys.argv[1]) if len(sys.argv)>1 else (
        Path(__file__).resolve().parents[1]/"Assets/District/quarter-rooftop-cell.mesh.json"
    )
    output.write_text(json.dumps(build(),separators=(",",":"))+"\n")
