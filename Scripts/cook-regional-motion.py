"""Cook CMU subject 35 motion into the canonical RegionalMotion skeletal library.

Run with the authorized private cast source (not redistributed):
  Blender --background --factory-startup --disable-autoexec SOURCE.blend \
    --python Scripts/cook-regional-motion.py -- BVH_DIRECTORY OUTPUT.json

Input BVH trials: 35_02, 35_17 and 35_19, obtained from the Bruce Hahne
CMU BVH conversion. The CMU dataset permits use in research and commercial
projects. No original capture or private cast source is written to the repo.
https://mocap.cs.cmu.edu/
https://github.com/una-dinosauria/cmu-mocap (READMEFIRST.txt)
"""
import json
import hashlib
import math
from pathlib import Path
import re
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

NAMES = ('root','pelvis','lumbar','chest','neck','head','collar.L','upper_arm.L',
         'forearm.L','hand.L','collar.R','upper_arm.R','forearm.R','hand.R',
         'thigh.L','shin.L','foot.L','toe.L','thigh.R','shin.R','foot.R','toe.R')
IDS = {name:i for i,name in enumerate(NAMES)}
IDENTITY = Quaternion((1,0,0,0))
AXES = {'X':Vector((1,0,0)), 'Y':Vector((0,1,0)), 'Z':Vector((0,0,1))}
HZ = 30
ATTRIBUTION = ('The data used in this project was obtained from mocap.cs.cmu.edu. '
               'The database was created with funding from NSF EIA-0196217.')
CONVERT = Matrix.Rotation(-math.pi/2,4,'X')
MIRROR_COMMIT = '09a07f54f3bbb58797325f009282d0b2048a2871'
MIRROR = 'https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/'+MIRROR_COMMIT+'/data/035/'
TRIALS = {
    '35_02': ('walk','4176075057ea0ac8bcf5f45765746041852609964aa7766483f24a88a9e42355'),
    '35_17': ('run/jog','50c6469efea1edbba0f7acd46b1fa72e0b74b78e1698aa1b441990bd2a78d730'),
    '35_19': ('run/jog','5bd0b9ba5989adf696e0b3d67c3fdb8d394d1ace52eea4755d405fa344ffc8d5'),
}

def parse_bvh(path):
    """Parse local BVH channel order explicitly; compute global points/orientation."""
    head, frames = path.read_text().split('MOTION')
    tokens = iter(re.findall(r'[^\s{}]+|[{}]', head))
    assert next(tokens)=='HIERARCHY'
    nodes=[]
    def node(kind,parent):
        if kind=='End':
            assert next(tokens)=='Site'
            name=nodes[parent][0]+'_end'
        else:
            name=next(tokens)
        assert next(tokens)=='{'; assert next(tokens)=='OFFSET'
        offset=Vector(tuple(float(next(tokens)) for _ in range(3)))
        channels=[]
        index=len(nodes)
        nodes.append((name,parent,offset,channels))
        while True:
            token=next(tokens)
            if token=='}': return
            if token=='CHANNELS':
                channels.extend(next(tokens) for _ in range(int(next(tokens))))
            else:
                assert token in ('JOINT','End')
                node(token,index)
    node(next(tokens),None)
    lines=frames.strip().splitlines()
    count=int(lines[0].split(':')[1])
    dt=float(lines[1].split(':')[1])
    data=[]
    for line in lines[2:]:
        values=iter(map(float,line.split()))
        p=[]; q=[]
        for name,parent,offset,channels in nodes:
            loc=offset.copy(); rot=IDENTITY.copy()
            for channel in channels:
                v=next(values)
                if channel.endswith('position'):
                    loc['XYZ'.index(channel[0])] += v
                else:
                    rot=rot @ Quaternion(AXES[channel[0]],math.radians(v))
            p.append(loc if parent is None else p[parent]+q[parent]@loc)
            q.append(rot if parent is None else q[parent]@rot)
        assert next(values,None) is None
        data.append(dict(zip((n[0] for n in nodes),p)))
    assert len(data)==count
    # Align mean horizontal travel with canonical +Z; no root yaw baked by controller.
    direction=data[-1]['Hips']-data[1]['Hips']
    yaw=Quaternion(AXES['Y'],-math.atan2(direction.x,direction.z))
    return dt,[{k:yaw@p for k,p in row.items()} for row in data]

def skeleton():
    rig=bpy.data.objects['Kavya | fitted study skeleton']
    bones=rig.data.bones; origin=rig.matrix_world.translation.copy()
    heads={n:CONVERT@(rig.matrix_world@bones[n].head_local-origin) for n in NAMES}
    tails={n:CONVERT@(rig.matrix_world@bones[n].tail_local-origin) for n in NAMES}
    # The fitted donor's hand bone tail points away from its real fingertips.
    # Retargeting that tail to captured FingerBase inverted both wrists.
    # Derive the distal hand direction from the actual bind-surface fingertips,
    # not the artist's bone display axis or unreliable automated hand weights.
    body=bpy.data.objects['Kavya | continuous body surface']
    points=[CONVERT@(body.matrix_world@v.co-origin) for v in body.data.vertices]
    for side in ('.L','.R'):
        wrist=heads['hand'+side]
        axis=(wrist-heads['forearm'+side]).normalized()
        candidates=[p for p in points if p.x*wrist.x>0 and abs(p.x)>=abs(wrist.x)*.84
                    and p.y<wrist.y+.04 and p.y>wrist.y-.32
                    and (p-wrist).dot(axis)>.04]
        if len(candidates)<10: raise ValueError('Missing fitted distal hand markers')
        far=sorted(candidates,key=lambda p:(p-wrist).dot(axis),reverse=True)[:max(8,len(candidates)//10)]
        tails['hand'+side]=sum(far,Vector((0,0,0)))/len(far)
        if (tails['hand'+side]-wrist).dot(axis)<.08:
            raise ValueError('Invalid distal hand marker')
    parents={n: bones[n].parent.name if bones[n].parent else None for n in NAMES}
    locals_={n: heads[n]-(heads[parents[n]] if parents[n] else Vector((0,0,0))) for n in NAMES}
    return heads,tails,parents,locals_

def unit(v):
    return v.normalized() if v.length>1e-7 else Vector((0,1,0))

def axes_frame(up,left):
    """Orthonormal anatomical axes from measured torso/hip landmark vectors."""
    y=unit(up); x=unit(left-y*left.dot(y)); z=x.cross(y)
    return Matrix((x,y,z)).transposed().to_quaternion()

def aim(rest,target,parent=None):
    # Preserve parent-relative twist while making the measured child direction exact.
    ref=IDENTITY if parent is None else parent
    return (unit(ref@rest).rotation_difference(unit(target))@ref).normalized()

def retarget(points,heads,tails):
    d=lambda a,b:points[b]-points[a]
    h=lambda a,b:heads[b]-heads[a]
    out={'root':IDENTITY.copy()}
    # Pelvis frame derives from the actual hip baseline and lower spine.
    pframe=axes_frame(d('Hips','Spine'),d('RightUpLeg','LeftUpLeg'))
    prest=axes_frame(h('pelvis','lumbar'),h('thigh.R','thigh.L'))
    out['pelvis']=(pframe@prest.inverted()).normalized()
    out['lumbar']=aim(h('lumbar','chest'),d('Spine','Spine1'),out['pelvis'])
    chest=axes_frame(d('Spine1','Neck1'),d('RightArm','LeftArm'))
    crest=axes_frame(h('chest','neck'),h('upper_arm.R','upper_arm.L'))
    out['chest']=(chest@crest.inverted()).normalized()
    out['neck']=aim(h('neck','head'),d('Neck1','Head'),out['chest'])
    out['head']=aim(tails['head']-heads['head'],d('Head','Head_end'),out['neck'])
    for suffix,side in (('.L','Left'),('.R','Right')):
        n=lambda s:s+suffix
        out[n('collar')]=aim(h(n('collar'),n('upper_arm')),d(side+'Shoulder',side+'Arm'),out['chest'])
        out[n('upper_arm')]=aim(h(n('upper_arm'),n('forearm')),d(side+'Arm',side+'ForeArm'),out[n('collar')])
        out[n('forearm')]=aim(h(n('forearm'),n('hand')),d(side+'ForeArm',side+'Hand'),out[n('upper_arm')])
        # Some BVH conversions encode FingerBase as an inward-pointing
        # orientation marker rather than a visible fingertip. Reject a
        # reversed marker: the wrist cannot fold back through the forearm.
        forearm=unit(d(side+'ForeArm',side+'Hand'))
        finger=unit(d(side+'Hand',side+'FingerBase'))
        wrist_direction=unit(forearm.lerp(finger,.35)) if forearm.dot(finger)>.25 else forearm
        out[n('hand')]=aim(tails[n('hand')]-heads[n('hand')],wrist_direction,out[n('forearm')])
        out[n('thigh')]=aim(h(n('thigh'),n('shin')),d(side+'UpLeg',side+'Leg'),out['pelvis'])
        out[n('shin')]=aim(h(n('shin'),n('foot')),d(side+'Leg',side+'Foot'),out[n('thigh')])
        # Foot poses preserve the captured sole plane rather than inheriting knee roll.
        out[n('foot')]=aim(h(n('foot'),n('toe')),d(side+'Foot',side+'ToeBase'),IDENTITY)
        out[n('toe')]=aim(tails[n('toe')]-heads[n('toe')],d(side+'ToeBase',side+'ToeBase_end'),out[n('foot')])
    return out

def localise(globals_,parents):
    return {n:(globals_[parents[n]].inverted()@globals_[n]).normalized()
            if parents[n] else globals_[n].copy() for n in NAMES}

def globalise(local,parents):
    out={}
    for n in NAMES:
        out[n]=(out[parents[n]]@local[n]).normalized() if parents[n] else local[n].copy()
    return out

def vertical_correction(local,heads,tails,parents,offsets):
    """Ground the lowest anatomical ankle/toe marker, with flight retained separately."""
    rotations=globalise(local,parents)
    posed={}
    for n in NAMES:
        parent=parents[n]
        posed[n]=posed[parent]+rotations[parent]@offsets[n] if parent else offsets[n].copy()
    markers=('foot.L','toe.L','foot.R','toe.R')
    floor=min([heads[n].y for n in markers]+[tails[n].y for n in ('toe.L','toe.R')])
    low=min([posed[n].y for n in markers]+[(posed[n]+rotations[n]@(tails[n]-heads[n])).y for n in ('toe.L','toe.R')])
    return floor-low

def cycle(dt,rows):
    """Choose same-foot-forward maxima within the steady section, excluding edge starts."""
    stride=[p['LeftFoot'].z-p['Hips'].z for p in rows]
    smooth=[sum(stride[max(0,i-2):i+3])/len(stride[max(0,i-2):i+3]) for i in range(len(rows))]
    peaks=[i for i in range(5,len(rows)-5) if smooth[i]==max(smooth[i-4:i+5]) and smooth[i]>0]
    candidates=[]
    for a,b in zip(peaks,peaks[1:]):
        if .45 < (b-a)*dt < 1.65:
            candidates.append((abs((a+b)/2-len(rows)/2),a,b))
    if not candidates:
        raise RuntimeError(f'No complete captured stride: {peaks}')
    _,a,b=min(candidates)
    return a,b

def captured(path,heads,tails,parents,offsets):
    description,digest=TRIALS[path.stem]
    if hashlib.sha256(path.read_bytes()).hexdigest()!=digest:
        raise ValueError(f'Unexpected capture digest: {path.name}')
    dt,rows=parse_bvh(path)
    a,b=cycle(dt,rows)
    duration=(b-a)*dt
    leg=lambda p:sum((p[v]-p[u]).length for u,v in [('LeftUpLeg','LeftLeg'),('LeftLeg','LeftFoot')])
    model_leg=sum((heads[v]-heads[u]).length for u,v in [('thigh.L','shin.L'),('shin.L','foot.L')])
    scale=model_leg/leg(rows[a])
    distance=(rows[b]['Hips'].z-rows[a]['Hips'].z)*scale
    ground=[min(p['LeftToeBase'].y,p['RightToeBase'].y,p['LeftToeBase_end'].y,p['RightToeBase_end'].y) for p in rows[a:b+1]]
    source_floor=sorted(ground)[max(0,len(ground)//12)]
    steps=max(12,round(duration*HZ))
    samples=[]
    for i in range(steps+1):
        idx=min(b,round(a+(b-a)*i/steps))
        pose=localise(retarget(rows[idx],heads,tails),parents)
        # Source minimum toe elevation preserves measured running flight (not a fabricated jump).
        flight=max(0,(ground[idx-a]-source_floor)*scale-.014)
        root=vertical_correction(pose,heads,tails,parents,offsets)+min(.19,flight)
        samples.append((root,pose))
    # A short blend at the measured cycle boundary suppresses tracker noise without flattening the gait.
    seam_n=min(3,len(samples)//8)
    first,last=samples[0],samples[-1]
    for i in range(seam_n):
        w=.5*(1-i/seam_n)
        for idx,other in ((i,last),(-i-1,first)):
            y,q=samples[idx]; oy,oq=other
            samples[idx]=(y+(oy-y)*w,{n:q[n].slerp(oq[n],w) for n in NAMES})
    samples[-1]=samples[0]
    return duration,distance,samples,dict(kind='captured',subject=35,trial=path.stem,
        trialDescription=description,sha256=digest,mirror=MIRROR+path.name,
        firstFrame=a,lastFrame=b,samplePeriod=dt,scaleToCastMetres=round(scale,6))

def qx(a):return Quaternion(AXES['X'],math.radians(a))
def qy(a):return Quaternion(AXES['Y'],math.radians(a))
def qz(a):return Quaternion(AXES['Z'],math.radians(a))

def supplemental(name,duration,heads,tails,parents,offsets):
    """Original low-frequency actions, explicitly not motion capture."""
    neutral={n:IDENTITY.copy() for n in NAMES}
    for suffix,side in (('.L',1),('.R',-1)):
        n=lambda s:s+suffix
        # Arms hang beside torso with mild elbow flex.
        neutral[n('upper_arm')]=aim(heads[n('forearm')]-heads[n('upper_arm')],Vector((side*.12,-.98,.07)))
        fore=aim(heads[n('hand')]-heads[n('forearm')],Vector((side*.08,-.96,.22)),neutral[n('upper_arm')])
        neutral[n('forearm')]=neutral[n('upper_arm')].inverted()@fore
    rows=[]; count=max(12,round(duration*HZ))
    for i in range(count+1):
        t=i/count; phase=t*math.tau; p={n:q.copy() for n,q in neutral.items()}
        if name=='idle':
            sway=math.sin(phase)
            p['pelvis']=qz(.9*sway); p['lumbar']=qx(1.6*math.sin(phase+.5))@qz(-.6*sway)
            p['chest']=qx(-.8*math.sin(phase+.5)); p['head']=qy(3*math.sin(phase+.8))
        elif name in ('crouch','seat','jump'):
            if name=='seat': bend=80; knee=82; lean=8
            elif name=='crouch': bend=42+5*math.sin(phase); knee=77+6*math.sin(phase); lean=23
            else:
                # Anticipation, airborne tuck, then extend; vertical travel remains controller-owned.
                spring=math.sin(math.pi*t)**2; bend=10+42*spring; knee=15+55*spring; lean=4+12*spring
            p['pelvis']=qx(lean*.2); p['lumbar']=qx(lean*.8); p['head']=qx(-lean*.55)
            for suffix in ('.L','.R'):
                p['thigh'+suffix]=qx(-bend-lean*.2); p['shin'+suffix]=qx(knee)
                p['foot'+suffix]=qx(bend-knee)
                if name=='jump': p['upper_arm'+suffix]=p['upper_arm'+suffix]@qx(25*spring)
        elif name=='turn':
            p['pelvis']=qy(8*math.sin(phase)); p['chest']=qy(-5*math.sin(phase))
            for suffix,side in (('.L',1),('.R',-1)):
                v=math.sin(phase)*side
                p['thigh'+suffix]=qx(8*v); p['shin'+suffix]=qx(13*max(0,v))
                p['foot'+suffix]=qx(-8*v-13*max(0,v))
        elif name=='gesture':
            lift=math.sin(math.pi*t)**2
            p['head']=qy(-9*lift)
            p['upper_arm.R']=neutral['upper_arm.R'].slerp(qx(-68)@neutral['upper_arm.R'],lift)
            p['forearm.R']=neutral['forearm.R'].slerp(qx(-58),lift)
            p['hand.R']=qz(10*math.sin(2*phase)*lift)
        root=vertical_correction(p,heads,tails,parents,offsets)
        rows.append((root,p))
    rows[-1]=rows[0]
    return duration,0,rows,dict(kind='original-procedural',description='Supplemental pose; not captured.')

def fk(local,root,parents,offsets):
    rotations=globalise(local,parents); positions={}
    for n in NAMES:
        par=parents[n]
        positions[n]=(positions[par]+rotations[par]@offsets[n]
                      if par else offsets[n]+Vector((0,root,0)))
    return positions,rotations

def knee_position(hip,ankle,thigh,shin):
    """Two-bone analytic construction with a forward anatomical knee pole."""
    delta=ankle-hip; direction=unit(delta)
    d=max(abs(thigh-shin)+.001,min(thigh+shin-.001,delta.length))
    ankle=hip+direction*d
    along=(thigh*thigh-shin*shin+d*d)/(2*d)
    height=math.sqrt(max(0,thigh*thigh-along*along))
    pole=AXES['Z']-direction*AXES['Z'].dot(direction)
    if pole.length<1e-5: pole=AXES['Y']-direction*AXES['Y'].dot(direction)
    return hip+direction*along+unit(pole)*height,ankle

def crouched(name,base,heads,tails,parents,offsets):
    """Derive a new grounded gait from captured walk timing and foot trajectories.

    The two-bone solve lowers the pelvis without moving the target foot out
    of its shortened reference trajectory. Knee poles point forward; torso
    tilt compensates for the lowered hips. No root planar motion is baked.
    """
    duration,distance,samples,source=base
    moving=name=='crouchWalk'
    scale=.72 if moving else 0
    rows=[]
    for original_root,original_pose in samples:
        original_pos,original_global=fk(original_pose,original_root,parents,offsets)
        pose={n:q.copy() for n,q in original_pose.items()}
        root=original_root-.15
        pose['pelvis']=qx(6)@pose['pelvis']
        pose['lumbar']=qx(13)@pose['lumbar']
        pose['chest']=qx(4)@pose['chest']
        pose['neck']=qx(-10)@pose['neck']
        positions,globals_=fk(pose,root,parents,offsets)
        for suffix in ('.L','.R'):
            thigh,shin,foot,toe=(b+suffix for b in ('thigh','shin','foot','toe'))
            ankle=original_pos[foot].copy()
            ankle.z=heads[foot].z+(ankle.z-heads[foot].z)*scale
            if not moving:
                ankle.x=heads[foot].x*1.12
                ankle.y=heads[foot].y
                ankle.z=heads[foot].z+.035
            knee,ankle=knee_position(positions[thigh],ankle,offsets[shin].length,offsets[foot].length)
            thigh_q=aim(offsets[shin],knee-positions[thigh],globals_[parents[thigh]])
            shin_q=aim(offsets[foot],ankle-knee,thigh_q)
            # Standing reference maintains flat feet; walking retains the
            # captured heel strike and toe-off rotations and bounded lift.
            foot_q=original_global[foot] if moving else IDENTITY
            toe_q=original_global[toe] if moving else IDENTITY
            pose[thigh]=globals_[parents[thigh]].inverted()@thigh_q
            pose[shin]=thigh_q.inverted()@shin_q
            pose[foot]=shin_q.inverted()@foot_q
            pose[toe]=foot_q.inverted()@toe_q
        # Remove numerical floor drift while preserving the opposite swing leg.
        root=vertical_correction(pose,heads,tails,parents,offsets)
        rows.append((root,pose))
    rows[-1]=rows[0]
    metres=distance*scale
    if moving:
        duration *= 1.10
    meta=dict(kind='original-derived',description=('Low stance and shortened alternating stride derived from captured walk timing, two-bone knee/ankle solve; not directly captured.' if moving else 'Grounded low neutral stance with breathing; not captured.'))
    if moving: meta['derivedFrom']=source['trial']
    return duration,metres,rows,meta

def number(v):return round(float(v),6)
def transform(v,q):return [number(x) for x in (*v,q.x,q.y,q.z,q.w,1,1,1)]

def clip(name,result,offsets):
    duration,distance,samples,meta=result
    tracks=[]
    for n in NAMES:
        keys=[]
        previous=None
        for i,(root,pose) in enumerate(samples):
            loc=offsets[n].copy()
            if n=='root': loc.y+=root
            q=pose[n].copy().normalized()
            if previous is not None and q.dot(previous)<0:q.negate()
            previous=q.copy()
            keys.append(dict(time=number(duration*i/(len(samples)-1)),local=transform(loc,q)))
        tracks.append(dict(joint=IDS[n],keys=keys))
    print(f'{name}: {duration:.3f}s {distance:.3f}m, {len(samples)} keys, root y [{min(s[0] for s in samples):.3f},{max(s[0] for s in samples):.3f}], {meta}')
    return dict(name=name,duration=number(duration),metresPerCycle=number(distance),source=meta,tracks=tracks)

def main():
    input_dir,out=map(Path,sys.argv[sys.argv.index('--')+1:])
    heads,tails,parents,offsets=skeleton()
    print('Rest joints',[(n,tuple(round(x,3) for x in heads[n])) for n in NAMES])
    args=(heads,tails,parents,offsets)
    clips=[]; walk=None
    for name,trial in [('walk','35_02'),('run','35_17'),('sprint','35_19')]:
        result=captured(input_dir/(trial+'.bvh'),*args)
        if name=='walk': walk=result
        if name=='sprint':
            result[-1]['description']='Fast captured run used for gameplay sprint; not a separately verified sprint trial.'
        clips.append(clip(name,result,offsets))
    for name,duration in [('idle',4.8),('turn',.68),('crouch',1.4),('jump',.86),('seat',3.5),('gesture',2.2)]:
        clips.append(clip(name,supplemental(name,duration,*args),offsets))
    clips.append(clip('crouchIdle',crouched('crouchIdle',supplemental('idle',2.0,*args),*args),offsets))
    clips.append(clip('crouchWalk',crouched('crouchWalk',walk,*args),offsets))
    result=dict(version=1,attribution=ATTRIBUTION,terms='https://mocap.cs.cmu.edu/',
                catalogue='https://mocap.cs.cmu.edu/search.php?subjectnumber=35',
                mirrorCommit=MIRROR_COMMIT,conversion='Bruce Hahne BVH conversion, landmark direction retarget; canonical Y-up +Z-forward.',
                joints=[dict(id=IDS[n],name=n,parent=IDS[parents[n]] if parents[n] else None,rest=transform(offsets[n],IDENTITY)) for n in NAMES],
                clips=clips)
    out.write_text(json.dumps(result,separators=(',',':'),allow_nan=False))
    print('Wrote',out,out.stat().st_size)

if __name__=='__main__': main()
