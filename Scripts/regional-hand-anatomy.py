"""Fit individual digit chains to the actual split-finger rest mesh.

All dimensions are metres. The caller supplies source vertices and edges in a
wrist-local orthonormal basis (longitudinal, thickness, palm lateral). This
module intentionally does not guess finger labels from body height, nor assume
every actor has the same hand span or bone lengths. A malformed/merged topology
fails closed. It is a first-stage anatomy tool; runtime admission remains
separate from fitting.

The 5 digit chains have 3 deforming phalangeal joints each, with an additional
tip landmark for measuring segment lengths and binding. All five are derived
from the actual individual fingers in the source hand surface.
"""
from collections import defaultdict
from math import isfinite, sqrt


def sub(a, b):
    return tuple(x-y for x,y in zip(a,b))


def add(a,b):
    return tuple(x+y for x,y in zip(a,b))


def mul(vector, s):
    return tuple(x*s for x in vector)


def dot(a,b):
    return sum(x*y for x,y in zip(a,b))


def length(a):
    return sqrt(dot(a,a))


def mean(points):
    return tuple(sum(row[k] for row in points)/len(points) for k in range(3))


def clamp(x,a=0.,b=1.):
    return min(b,max(a,x))


def smooth(x):
    t=clamp(x)
    return t*t*(3.-2.*t)


def components_above(points,edges,threshold):
    """Connected distal surface branches, not k-means guesses on coordinates."""
    remaining={key for key,point in points.items() if point[0]>=threshold}
    adj=defaultdict(list)
    for a,b in edges:
        if a in remaining and b in remaining:
            adj[a].append(b)
            adj[b].append(a)
    result=[]
    while remaining:
        first=min(remaining); stack=[first]; remaining.remove(first); found=[first]
        while stack:
            i=stack.pop()
            for j in adj[i]:
                if j in remaining:
                    remaining.remove(j);stack.append(j);found.append(j)
        if len(found)>=6:
            result.append([points[i] for i in sorted(found)])
    return result


def centreline(component,base_extension,minimum_length):
    """Measure cross-sections at the beginning and tip of a source finger."""
    bottom=min(p[0] for p in component); top=max(p[0] for p in component)
    dist=top-bottom
    if dist<0.012:
        raise ValueError("Distal branch too short to fit")
    first=mean([p for p in component if p[0]<=bottom+dist*.25])
    last=mean([p for p in component if p[0]>=top-dist*.16])
    a=sub(last,first); l=length(a)
    if l<0.012:
        raise ValueError("Degenerate digit axis")
    unit=mul(a,1/l)
    root=sub(first,mul(unit,base_extension))
    end=add(last,mul(unit,max(0.,top-last[0])))
    span=length(sub(end,root))
    if not minimum_length<=span<=0.14:
        raise ValueError("Finger length outside bounded anatomy")
    # Three phalanges with a longer proximal segment and shorter distal one.
    points=[add(root,mul(sub(end,root),f)) for f in (0.,.44,.74,1.)]
    if min(length(sub(a,b)) for a,b in zip(points[1:],points))<.006:
        raise ValueError("Degenerate phalangeal segment")
    return points


def fit_hand_landmarks(rows,edges):
    """Return labelled three-bone chains and distal tip anchors.

    Rows contain [sourceVertexID, longitudinal, thickness, lateral]. The
    isolated hand must contain both palm and all five separated digits.
    """
    points={int(row[0]):tuple(float(v) for v in row[1:]) for row in rows}
    if len(points)!=len(rows) or len(points)<150 or not all(
        len(p)==3 and all(isfinite(x) for x in p) for p in points.values()
    ):
        raise ValueError("Invalid hand surface")
    span=max(p[0] for p in points.values())
    if not .10<=span<=.38:
        raise ValueError("Non-anatomical hand length")
    # At roughly 73% of the fitted wrist-to-tip length, the four distal
    # fingers are independent connected islands. The thumb is shorter and
    # found at a lower cross-section where it separates from the palm.
    long=None
    for f in (.73,.75,.71,.77,.69,.79):
        found=components_above(points,edges,span*f)
        if len(found)==4 and min(max(p[0] for p in c) for c in found)>.82*span:
            long=found
            break
    if long is None:
        raise ValueError("Expected four separated distal fingers")
    thumb=None
    for f in (.48,.50,.46,.52,.54,.56):
        found=components_above(points,edges,span*f)
        short=[c for c in found if span*.52<=max(p[0] for p in c)<=span*.70]
        if len(short)==1:
            thumb=short[0]
            break
    if thumb is None:
        raise ValueError("Expected one separate short thumb")
    centre=mean([mean(c) for c in long])
    thumb_centre=mean(thumb)
    if abs(thumb_centre[2]-centre[2])<.025:
        raise ValueError("Cannot determine thumb side")
    toward_thumb=1 if thumb_centre[2]>centre[2] else -1
    long=sorted(long,key=lambda c:toward_thumb*mean(c)[2])
    fitted={name:centreline(c,base_extension=.018,minimum_length=.035)
            for name,c in zip(("little","ring","middle","index"),long)}
    fitted["thumb"]=centreline(thumb,base_extension=.036,minimum_length=.035)
    return fitted


def segment_projection(p,a,b):
    axis=sub(b,a); denom=dot(axis,axis)
    t=clamp(dot(sub(p,a),axis)/denom)
    q=add(a,mul(axis,t))
    return length(sub(p,q)),t


def finger_influence(p,landmarks):
    """Return nearest anatomical digit chain and 3-bone weights, or palm.

    Avoid assigning palm or forearm faces to fingertips. The endpoint
    distances are bounded in metres. Transition across phalangeal joints is
    smooth and may include the palm as a separate influence.
    """
    choices=[]
    for name,chain in landmarks.items():
        base=chain[0]; tip=chain[-1]
        axis=sub(tip,base); total=length(axis); unit=mul(axis,1/total)
        along=dot(sub(p,base),unit)
        if along<-.018 or along>total+.018:
            continue
        for k,(a,b) in enumerate(zip(chain,chain[1:])):
            dist,t=segment_projection(p,a,b)
            choices.append((dist,name,k,t,along,total))
    if not choices:
        return {"palm":1.}
    dist,name,segment,t,along,total=min(choices)
    # Narrow capsules avoid blending adjacent digits except at the web.
    if dist>.023:
        return {"palm":1.}
    # Segment coordinates are normalized to the whole measured digit.
    phase=clamp(along/total)
    # Proximal joint starts at the anatomical knuckle, not at the wrist.
    palm=1-smooth((along+.012)/.028)
    weights={"palm":palm}
    a=smooth((phase-.34)/.20)
    b=smooth((phase-.66)/.16)
    for k,w in enumerate((1-a,a*(1-b),b)):
        weights[f"{name}.{k+1}"]=(1-palm)*w
    # The overlap is sequential, disjoint in practice, but explicitly
    # normalize to avoid accumulation when landmarks are unusually close.
    total_weight=sum(weights.values())
    return {k:v/total_weight for k,v in weights.items() if v>1e-7}
