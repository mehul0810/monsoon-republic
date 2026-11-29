#!/usr/bin/env python3
"""Build an original neutral, skinned USD proportion and rig study."""
import argparse
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Art/Characters/neutral-rig-study/neutral-rig-study.usda"


def build():
    # An intentionally neutral, original rig study. Coordinates are metres, Y up, -Z forward.
    J = [
     ('Root', (0,0,0)),
     ('Root/Pelvis', (0,.93,0)),
     ('Root/Pelvis/Spine', (0,1.10,0)),
     ('Root/Pelvis/Spine/Chest', (0,1.34,0)),
     ('Root/Pelvis/Spine/Chest/Neck', (0,1.52,0)),
     ('Root/Pelvis/Spine/Chest/Neck/Head', (0,1.64,0)),
     ('Root/Pelvis/Spine/Chest/LeftUpperArm', (-.22,1.42,0)),
     ('Root/Pelvis/Spine/Chest/LeftUpperArm/LeftForearm', (-.33,1.14,0)),
     ('Root/Pelvis/Spine/Chest/LeftUpperArm/LeftForearm/LeftHand', (-.39,.90,0)),
     ('Root/Pelvis/Spine/Chest/RightUpperArm', (.22,1.42,0)),
     ('Root/Pelvis/Spine/Chest/RightUpperArm/RightForearm', (.33,1.14,0)),
     ('Root/Pelvis/Spine/Chest/RightUpperArm/RightForearm/RightHand', (.39,.90,0)),
     ('Root/Pelvis/LeftThigh', (-.105,.91,0)),
     ('Root/Pelvis/LeftThigh/LeftShin', (-.105,.50,0)),
     ('Root/Pelvis/LeftThigh/LeftShin/LeftFoot', (-.105,.09,0)),
     ('Root/Pelvis/RightThigh', (.105,.91,0)),
     ('Root/Pelvis/RightThigh/RightShin', (.105,.50,0)),
     ('Root/Pelvis/RightThigh/RightShin/RightFoot', (.105,.09,0)),
    ]
    idx={name:i for i,(name,_) in enumerate(J)}
    parent=[]
    for name,_ in J:
        p=name.rpartition('/')[0]
        parent.append(idx[p] if p else None)
    local=[]
    for i,(_,pos) in enumerate(J):
        pp=J[parent[i]][1] if parent[i] is not None else (0,0,0)
        local.append(tuple(pos[k]-pp[k] for k in range(3)))
    points=[]; faces=[]; indices=[]; weights=[]
    def add_point(p, j0, j1, w):
        points.append(p); indices.extend([j0,j1]); weights.extend([1-w,w])
        return len(points)-1

    def tube(rings):
        # ring: center (x,y,z), radii in horizontal plane, joint pair and blend
        n=16; first=len(points)
        for center,rx,rz,j0,j1,w in rings:
            for k in range(n):
                angle=2*math.pi*k/n
                add_point((center[0]+rx*math.cos(angle),center[1],center[2]+rz*math.sin(angle)),j0,j1,w)
        for a in range(len(rings)-1):
            for k in range(n):
                v=first+a*n+k; q=first+a*n+(k+1)%n
                faces.extend((v,v+n,q,q,v+n,q+n))
        # Flat end caps; all rings have positive radii, so no degenerate triangles.
        for ring_index,reverse in [(0,True),(len(rings)-1,False)]:
            c,_,_,j0,j1,w=rings[ring_index]; mid=add_point(c,j0,j1,w); start=first+ring_index*n
            for k in range(n):
                a=start+k;b=start+(k+1)%n
                faces.extend((mid,a,b) if reverse else (mid,b,a))

    def ellipsoid(center,radius,joint,segments=16,stacks=10):
        # No zero-radius poles: cap the near-polar rings with triangles.
        rings=[]
        for n in range(1,stacks):
            theta=math.pi*n/stacks
            y=center[1]+radius[1]*math.cos(theta)
            rings.append(((center[0],y,center[2]),radius[0]*math.sin(theta),radius[2]*math.sin(theta),joint,joint,0))
        tube(list(reversed(rings)))

    # Body components form a reusable, intentionally untextured neutral proportion study.
    tube([((0,.88,0),.135,.095,1,1,0),((0,.98,0),.16,.105,1,2,.15),
          ((0,1.12,0),.145,.09,1,2,.8),((0,1.30,0),.19,.105,2,3,.8),
          ((0,1.43,0),.22,.105,3,3,0),((0,1.49,0),.15,.09,3,4,.3)])
    tube([((0,1.45,0),.065,.065,3,4,.5),((0,1.57,0),.065,.065,4,5,.1)])
    ellipsoid((0,1.675,0),(.105,.14,.095),5)
    for side in (-1,1):
        upper,fore,hand=(6,7,8) if side<0 else (9,10,11)
        thigh,shin,foot=(12,13,14) if side<0 else (15,16,17)
        x=lambda a:side*a
        tube([((x(.39),.90,0),.045,.047,fore,hand,.9),((x(.375),.98,0),.050,.053,fore,hand,.2),
              ((x(.33),1.14,0),.062,.06,upper,fore,.5),((x(.27),1.30,0),.070,.068,upper,fore,.05),
              ((x(.22),1.43,0),.075,.073,upper,upper,0)])
        ellipsoid((x(.39),.865,-.006),(.054,.083,.038),hand)
        tube([((x(.105),.09,0),.055,.063,shin,foot,.8),((x(.105),.20,0),.063,.069,shin,foot,.05),
              ((x(.105),.38,0),.075,.075,shin,shin,0),((x(.105),.50,0),.078,.075,thigh,shin,.5),
              ((x(.105),.68,0),.092,.09,thigh,shin,.05),((x(.105),.92,0),.104,.10,thigh,thigh,0)])
        # Flat soles at y=0; heel is +Z, toes point -Z.
        tube([((x(.105),0,-.055),.065,.14,foot,foot,0),((x(.105),.09,-.055),.065,.14,foot,foot,0)])

    # Average face normals across each connected component for a smooth neutral study.
    normals = [[0.0, 0.0, 0.0] for _ in points]
    for i in range(0, len(faces), 3):
        a, b, c = (points[faces[i + j]] for j in range(3))
        u = tuple(b[k] - a[k] for k in range(3))
        v = tuple(c[k] - a[k] for k in range(3))
        normal = (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])
        for vertex in faces[i:i+3]:
            for axis in range(3): normals[vertex][axis] += normal[axis]
    for normal in normals:
        length = math.sqrt(sum(c*c for c in normal))
        if length < 1e-12: raise ValueError("Degenerate normal")
        for axis in range(3): normal[axis] /= length

    def fmt(x):
        s=f'{x:.6f}'.rstrip('0').rstrip('.')
        return s if s and s!='-0' else '0'
    def tup(x): return '('+', '.join(fmt(v) for v in x)+')'
    def matrix(t): return '((1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), ('+', '.join(fmt(x) for x in t)+', 1))'
    def quoted(x):return '"'+x+'"'
    def arr(v):return ', '.join(v)
    animated=[1,6,7,9,10,12,13,15,16]
    def quat(degrees,axis):
     a=math.radians(degrees)/2
     return (math.cos(a),*(math.sin(a)*v for v in axis))
    identity = quat(0, (0, 0, 1))
    rotations = {
        0: [identity] * 9,
        15: [identity, quat(-65, (0,0,1)), quat(-20, (1,0,0)),
             quat(65, (0,0,1)), quat(-20, (1,0,0)), identity, identity, identity, identity],
        30: [identity] * 9,
        45: [identity, identity, identity, identity, identity,
             quat(90, (1,0,0)), quat(-90, (1,0,0)), quat(90, (1,0,0)), quat(-90, (1,0,0))],
        60: [identity] * 9,
    }
    lines=['#usda 1.0','(', '    defaultPrim = "Character"','    metersPerUnit = 1','    upAxis = "Y"','    startTimeCode = 0','    endTimeCode = 60','    timeCodesPerSecond = 30',')','', 'def SkelRoot "Character" (', '    kind = "component"',')','{',
    '    def Skeleton "Skeleton" (','        prepend apiSchemas = ["SkelBindingAPI"]','    )','    {',
    '        uniform token[] joints = ['+arr(quoted(x[0]) for x in J)+']',
    '        uniform matrix4d[] bindTransforms = ['+arr(matrix(x[1]) for x in J)+']',
    '        uniform matrix4d[] restTransforms = ['+arr(matrix(x) for x in local)+']',
    '        rel skel:animationSource = </Character/Animation>', '    }',
    '    def SkelAnimation "Animation"','    {',
    '        uniform token[] joints = ['+arr(quoted(J[i][0]) for i in animated)+']',
    '        float3[] translations.timeSamples = {']
    for frame in rotations:
        translations = [local[i] for i in animated]
        if frame == 45:
            translations[0] = (0, .52, 0)  # Hypothetical seat height, not a vehicle fitting.
        lines.append('            '+str(frame)+': ['+arr(tup(x) for x in translations)+'],')
    lines += ['        }',
              '        half3[] scales = ['+arr(['(1, 1, 1)']*len(animated))+']',
              '        quatf[] rotations.timeSamples = {']
    for frame,q in rotations.items():lines.append('            '+str(frame)+': ['+arr(tup(x) for x in q)+'],')
    lines += ['        }','    }','    def Mesh "Body" (','        prepend apiSchemas = ["SkelBindingAPI"]','    )','    {',
    '        uniform token subdivisionScheme = "none"',
    '        int[] faceVertexCounts = ['+arr(['3']*(len(faces)//3))+']',
    '        int[] faceVertexIndices = ['+arr(str(x) for x in faces)+']',
    '        point3f[] points = ['+arr(tup(x) for x in points)+']',
    '        normal3f[] normals = ['+arr(tup(x) for x in normals)+'] ( interpolation = "vertex" )',
    '        color3f[] primvars:displayColor = [(0.38, 0.42, 0.44)] ( interpolation = "constant" )',
    '        rel skel:skeleton = </Character/Skeleton>',
    '        int[] primvars:skel:jointIndices = ['+arr(str(x) for x in indices)+'] ( interpolation = "vertex"\n          elementSize = 2 )',
    '        float[] primvars:skel:jointWeights = ['+arr(fmt(x) for x in weights)+'] ( interpolation = "vertex"\n          elementSize = 2 )',
    '        matrix4d primvars:skel:geomBindTransform = '+matrix((0,0,0)),
    '    }',
    '    def Scope "NeutralAnchors"', '    {',
    '        def Xform "LeftSole" { double3 xformOp:translate = (-0.105, 0, -0.055)\n            uniform token[] xformOpOrder = ["xformOp:translate"]\n        }',
    '        def Xform "RightSole" { double3 xformOp:translate = (0.105, 0, -0.055)\n            uniform token[] xformOpOrder = ["xformOp:translate"]\n        }',
    '        def Xform "SeatReference" { double3 xformOp:translate = (0, 0.93, 0)\n            uniform token[] xformOpOrder = ["xformOp:translate"]\n        }',
    '        def Xform "SeatPlaneTarget" { double3 xformOp:translate = (0, 0.52, 0)\n            uniform token[] xformOpOrder = ["xformOp:translate"]\n        }',
    '    }','}']
    return ('\n'.join(lines)+'\n').encode('utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check the generated USD source")
    args = parser.parse_args()
    data = build()
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != data:
            parser.exit(1, "Neutral rig source does not match the generator.\n")
        print("Neutral rig source matches the deterministic generator.")
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_bytes(data)
        print(f"Wrote {OUTPUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
