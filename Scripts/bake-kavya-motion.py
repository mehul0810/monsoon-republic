"""Offline, game-specific V14 deformation bake. Called by export-v14-street in Blender."""
import array
import math
import struct
import bpy
from mathutils import Matrix, Vector, kdtree


GAITS = {
    # Cycle distance, planted fraction, forward strike, swing clearance, toe-off pitch
    'walk': (1.22, .62, .32, .115, .34),
    'run': (2.06, .45, .41, .240, .42),
    'sprint': (2.60, .37, .46, .285, .49),
    'creep': (1.10, .64, .30, .065, .23),
}


def gait_foot(phase, mode):
    """Return stance, fore-aft travel, ground clearance and pitch at a cycle fraction."""
    travel, support, strike, lift, push_pitch = GAITS[mode]
    if phase < support:
        progress = phase / support
        # Ease through heel loading and the toe push so angular velocity agrees at lift-off.
        load = max(0., 1. - progress / .25)
        push = max(0., (progress - .63) / .37)
        pitch = -.16 * load * load * (3. - 2. * load)
        pitch += push_pitch * push * push * (3. - 2. * push)
        return True, strike - travel * phase, 0., pitch
    swing = (phase - support) / (1. - support)
    ease = swing * swing * (3. - 2. * swing)
    reverse = swing * (1. - swing) * (1. - 2. * swing)
    advance = strike - travel * support * (1. - ease) - travel * (1. - support) * reverse
    # The ankle relaxes after push-off and lifts the toes during recovery.
    pitch = push_pitch * (1. - ease) - .16 * ease - .09 * math.sin(math.pi * swing) ** 2
    # Clear the trailing foot early, then lower the shoe gradually before contact.
    lift_phase = swing + .40 * swing * (1. - swing)
    return False, advance, lift * math.sin(math.pi * lift_phase) ** 2, pitch


# The reduced hand has a single wrist bone. These fitted bind-space arcs keep
# the existing shape at the webbing while adding timed metacarpal and finger bends.
HAND_MOTION = {
    # Rest curl, finger curl, phase response, finger convergence.
    'idle': (.72, .77, 0., .13), 'low': (.72, .77, 0., .13),
    'walk': (.88, .86, .22, .16), 'run': (1.10, 1.00, .19, .32),
    'sprint': (1.20, 1.08, .25, .32), 'creep': (.90, .86, .12, .18),
}

HAND_REST_SPACING = {'idle':.13,'low':.13,'walk':.16,'run':.28,'sprint':.32,'creep':.18}


def shape_hand(v, n, hand_weight, mode, phase):
    depth = .79-v.y
    if depth <= 0 or hand_weight <= 0:
        return v,n
    side = 1 if v.x > 0 else -1
    tracks = (-.040, -.013, .012, .043) if side > 0 else (-.063, -.040, -.013, .017)
    fitted_strength, strength, pace, spacing = HAND_MOTION[mode]
    if mode == 'sprint' and side < 0:
        spacing = .35
    track = min(tracks,key=lambda z:abs(v.z-z))
    fitted_track = track
    fitted_weight = max(0.,min(1.,(.022-abs(v.z-track))/.010))
    radius = .10/fitted_strength
    angle = depth/radius
    radial = v.x-side*.20
    blend = max(0.,min(1.,(depth-.01)/.05))
    blend = blend*blend*(3-2*blend)
    fitted_curve = Vector((side*.20-side*radius*(1-math.cos(angle))+radial*math.cos(angle),
        .79-radius*math.sin(angle)-side*radial*math.sin(angle),
        v.z+(sum(tracks)/4-track)*spacing*blend))
    fitted_v = v.lerp(fitted_curve,hand_weight*fitted_weight)
    fitted_n = n.lerp(Matrix.Rotation(-side*angle,3,'Z') @ n,hand_weight*fitted_weight)

    # Soft track weights preserve continuity across the finger webbing.
    track_weights = [math.exp(-((v.z-z)/.017)**2) for z in tracks]
    total = sum(track_weights)
    track = sum(z*value for z,value in zip(tracks,track_weights))/total
    finger = sum(i*value for i,value in enumerate(track_weights))/total
    track_weight = max(0.,min(1.,(.025-min(abs(v.z-z) for z in tracks))/.014))
    track_weight = track_weight*track_weight*(3-2*track_weight)
    if track_weight <= 0:
        return v,n
    finger_scale = sum(x*weight for x,weight in zip((.82,.94,1.04,1.13),track_weights))/total
    follow = 1 + pace*math.sin(phase-.75+(0 if side > 0 else math.pi)-.11*finger)
    influence = hand_weight*track_weight
    rotation = Matrix.Identity(4)
    # Approximate the MCP, PIP and DIP joints while the original wrist drives
    # the entire hand. Soft transition bands avoid discontinuities at each hinge.
    for joint, joint_angle in ((0.,.33),(.032,.27),(.060,.19)):
        weight = max(0.,min(1.,(depth-joint)/.014))
        weight = weight*weight*(3-2*weight)
        bend = -side*joint_angle*strength*finger_scale*follow*weight*influence
        pivot = rotation @ Vector((side*.20,.79-joint,track))
        turn = Matrix.Translation(pivot) @ Matrix.Rotation(bend,4,'Z') @ Matrix.Translation(-pivot)
        rotation = turn @ rotation
    curved_v = rotation @ v
    curved_n = rotation.to_3x3() @ n
    curved_v.z += (sum(tracks)/4-track)*spacing*blend*influence
    result_v, result_n = fitted_v.lerp(curved_v,.60), fitted_n.lerp(curved_n,.60)
    # The thumb base lies medial to the finger tracks. Keep its previously
    # fitted shape and ease the added curl in toward the articulated fingers.
    thumb_weight = max(0.,min(1.,(abs(v.x)-.145)/.025))
    thumb_weight = thumb_weight*thumb_weight*(3-2*thumb_weight)
    if thumb_weight < 1:
        original_spacing = HAND_REST_SPACING[mode]
        thumb_v = fitted_v.copy()
        thumb_v.z += (sum(tracks)/4-fitted_track)*(original_spacing-spacing)*blend*hand_weight*fitted_weight
        result_v, result_n = thumb_v.lerp(result_v,thumb_weight), fitted_n.lerp(result_n,thumb_weight)
    return result_v,result_n


def move_bone(source, destination, original_axis, posed_axis):
    rotation = original_axis.rotation_difference(posed_axis).to_matrix().to_4x4()
    return Matrix.Translation(destination) @ rotation @ Matrix.Translation(-source)


def body_weights(scene, body, vertices, triangle_budget=3000):
    # Read the actual reduced surface's interpolated groups. In the bind pose
    # a fingertip can be closer to the thigh than to its pre-decimation vertex.
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(body.evaluated_get(graph), depsgraph=graph,
                                         preserve_all_data_layers=True)
    lod = bpy.data.objects.new("Kavya binding LOD", mesh)
    scene.collection.objects.link(lod)
    try:
        mesh.calc_loop_triangles()
        dec = lod.modifiers.new("Street LOD", "DECIMATE")
        dec.ratio = min(1, triangle_budget / len(mesh.loop_triangles))
        dec.use_collapse_triangulate = True
        graph.update()
        reduced = lod.evaluated_get(graph).data
        floor = min(round((body.matrix_world @ v.co).z, 5) for v in reduced.vertices)
        tree = kdtree.KDTree(len(reduced.vertices))
        for v in reduced.vertices:
            p = body.matrix_world @ v.co
            tree.insert((p.x, p.z-floor, -p.y), v.index)
        tree.balance()
        result = []
        for v in vertices:
            _, index, distance = tree.find(v[:3])
            if distance > .000025:
                raise ValueError("Binding LOD differs from the exported body")
            result.append([(lod.vertex_groups[g.group].name, g.weight)
                           for g in reduced.vertices[index].groups if g.weight > .001])
        return result
    finally:
        bpy.data.objects.remove(lod, do_unlink=True)
        bpy.data.meshes.remove(mesh)


def bake(scene, body, vertices, body_count, floor, destination, shop_resident=False, pedestrian=False,
         accessory_bones=None, body_triangles=None, photo_rig=None, photo_skin=None, photo_center=(0,0), photo_walk_only=False, pose_callback=None, regional_extended=False, photo_regional=False):
    rig = photo_rig if photo_rig is not None else body.parent
    skin = photo_skin if photo_skin is not None else body_weights(
        scene, body, vertices[:body_count], 1150 if pedestrian else 2450 if shop_resident else 3000)
    bones = list(rig.pose.bones)
    names = [b.name for b in bones]
    parents = [names.index(b.parent.name) if b.parent else -1 for b in bones]
    conv = Matrix.Translation((-photo_center[0],-floor,-photo_center[1])) @ Matrix.Rotation(-math.pi/2,4,'X')
    bind = [conv @ rig.matrix_world @ b.matrix for b in bones]
    pos = [Vector(v[:3]) for v in vertices]
    norm = [Vector(v[3:6]) for v in vertices]
    lead = not shop_resident and not pedestrian
    legs = []
    contact_sites = []
    if lead:
        for sign, suffix in ((1, '.L'), (-1, '.R')):
            joints = tuple(names.index(part + suffix) for part in ('thigh', 'shin', 'foot', 'toe'))
            ankle = bind[joints[2]].translation
            sole = [v - ankle for v in pos[:body_count] if sign * v.x > .055 and v.y < .045]
            if not sole:
                raise ValueError("Kavya has no sole vertices for the gait bake")
            legs.append((sign, joints, sole))
            samples = []
            front = max(v.z for v in sole)
            back = min(v.z for v in sole)
            for heel in (True, False):
                if photo_rig is not None:
                    limit = back + (front-back)*(.23 if heel else .77)
                else:
                    limit = .03 if heel else .12
                patch = [v for v in sole if (v.z <= limit if heel else v.z > limit)]
                if not patch:
                    raise ValueError("Kavya has no heel or toe contact sample")
                point = sum(patch, Vector()) / len(patch)
                point.y = min(v.y for v in patch)
                samples.append(ankle + point)
            contact_sites.append(samples)
    weights = []
    for i, v in enumerate(pos):
        if i >= body_count:
            weights.append([(names.index((accessory_bones or {}).get(i, 'head')),1.)])
            continue
        w = [(names.index(name), weight) for name,weight in skin[i] if name in names]
        w = sorted(w,key=lambda x:-x[1])[:4]
        if not w:
            raise ValueError("Unweighted body vertex")
        total=sum(x[1] for x in w)
        weights.append([(j,k/total) for j,k in w])
    def actual(frame):
        scene.frame_set(frame)
        return [conv @ rig.matrix_world @ b.matrix @ ref.inverted() for b,ref in zip(bones,bind)]
    seated = actual(73 if photo_rig is not None else 81)
    # The workbench bench pose has vertical shins. Extend its lower legs into
    # the car footwell around the actual posed knees, retaining level shoes.
    for suffix in (() if shop_resident or regional_extended else ('.L','.R')):
        shin=names.index('shin'+suffix)
        ankle=names.index('foot'+suffix)
        knee=seated[shin] @ bind[shin].translation
        extend=Matrix.Translation(knee) @ Matrix.Rotation(-1.15,4,'X') @ Matrix.Translation(-knee)
        foot=extend @ seated[ankle] @ bind[ankle].translation
        level=Matrix.Translation(foot) @ Matrix.Rotation(1.01,4,'X') @ Matrix.Translation(-foot)
        seated[shin]=extend @ seated[shin]
        for name in ['foot','toe']:
            j=names.index(name+suffix)
            seated[j]=level @ extend @ seated[j]
    scene.frame_set(1)

    pelvis = names.index('pelvis')
    steering_steps = (0, 1, 2, 3, 4, 5, 5, -5, -4, -3, -2, -1)

    wheel_hands = {}
    wheel_skin = {}
    if photo_rig is not None and not photo_walk_only:
        import runpy
        from pathlib import Path
        wheel_hand = runpy.run_path(str(Path(__file__).with_name('photo-wheel-grip.py')))['WheelHand']
        for sign,suffix in ((1,'.L'),(-1,'.R')):
            hand = names.index('hand'+suffix)
            wheel_hands[sign] = wheel_hand(sign,bind[hand].translation)
            for index,w in enumerate(weights):
                if any(j == hand for j,_ in w):
                    wheel_skin[index] = wheel_hands[sign].bind_shape(pos[index],norm[index])

    def photo_seat(frame):
        """Place the preview palms at the car rim with the source arm lengths."""
        root = seated[pelvis] @ bind[pelvis].translation
        neutral = wheel_hands[1]
        wheel = Matrix.Rotation(steering_steps[frame] * math.pi / 20, 3, neutral.axis)
        placed = seated.copy()
        for side, suffix in ((1,'.L'),(-1,'.R')):
            upper, fore, hand = (names.index(part+suffix) for part in ('upper_arm','forearm','hand'))
            a,b,c = (bind[i].translation for i in (upper,fore,hand))
            shoulder = seated[upper] @ a
            grip = wheel_hands[side]
            turn = (wheel @ grip.rotation).to_4x4()
            wrist = root + grip.center + wheel @ (grip.anchor-grip.center)
            upper_length, fore_length = (b-a).length,(c-b).length
            line = wrist - shoulder
            axis = line.normalized()
            distance = min(upper_length+fore_length-.005, line.length)
            wrist = shoulder + axis*distance
            pole = Vector((side*.62,-1,-.25))
            bend = (pole-axis*axis.dot(pole)).normalized()
            along = (upper_length**2-fore_length**2+distance**2)/(2*distance)
            elbow = shoulder + axis*along + bend*math.sqrt(max(0.,upper_length**2-along**2))
            placed[upper] = move_bone(a,shoulder,b-a,elbow-shoulder)
            placed[fore] = move_bone(b,elbow,c-b,wrist-elbow)
            placed[hand] = Matrix.Translation(wrist) @ turn @ Matrix.Translation(-c)
        return placed

    def photo_fingers(v, n, side, amount):
        hand = bind[names.index('hand' + ('.L' if side > 0 else '.R'))].translation
        axis = Vector((side*.22,-.97,.10)).normalized()
        base = hand+axis*.075
        depth = (v-base).dot(axis)
        if depth <= 0:
            return v,n
        hinge = axis.cross(Vector((-side,0,.25))).normalized()
        rotation = Matrix.Rotation(amount*min(1.,depth/.105),3,hinge)
        return base+rotation@(v-base),rotation@n

    def lead_legs(mode, phase):
        cycle = phase / (2 * math.pi)
        targets = []
        pivot = bind[pelvis].translation
        clock_shift = .055 if mode == 'run' else 0.
        clock_angle = phase + 2 * math.pi * clock_shift
        twist = -{'walk':.075, 'run':.088, 'sprint':.103, 'creep':.025}.get(mode, 0.) * math.cos(clock_angle)
        shift = 0.
        roll = 0.
        if mode in GAITS and mode != 'creep':
            # Transfer the pelvis onto the supporting leg after strike, before the next step.
            support_angle = clock_angle - 2 * math.pi * GAITS[mode][1] * .44
            shift = {'walk':.030, 'run':.022, 'sprint':.017}[mode] * math.cos(support_angle)
            roll = {'walk':.039, 'run':.032, 'sprint':.028}[mode] * math.cos(support_angle)
        tilt = {'walk':.018, 'run':.025, 'sprint':.030, 'creep':.012}.get(mode, 0.)
        tilt *= math.sin(2*clock_angle-.35)
        turn = (Matrix.Translation(pivot + Vector((shift,0,0))) @ Matrix.Rotation(twist, 4, 'Y')
                @ Matrix.Rotation(roll, 4, 'Z') @ Matrix.Rotation(tilt, 4, 'X')
                @ Matrix.Translation(-pivot))
        drop = {'walk':.045, 'run':.063, 'sprint':.078, 'low':.31, 'creep':.31,
                'squat':.41, 'tuck':.06, 'land':.15}[mode]
        if mode in GAITS and mode != 'creep':
            drop += .016 * math.cos(2 * (clock_angle - .38))
        air = min(1., cycle * 12 / 11)
        fold = math.sin(math.pi * air) if mode == 'tuck' else 0.
        for (sign, joints, sole), (heel, toe) in zip(legs, contact_sites):
            thigh, shin, foot, _ = joints
            if mode in GAITS:
                # Place a sample inside each brief run flight interval at 12 samples per cycle.
                clock = (cycle + clock_shift + (.5 if sign < 0 else 0.)) % 1.
                stance, advance, clearance, pitch = gait_foot(clock, mode)
                if photo_rig is not None:
                    advance *= {'walk':.86,'run':.76,'sprint':.72,'creep':.86}[mode]
                # Keep the stance track fixed; let the swinging leg open gently
                # away from the supporting leg before returning for contact.
                swing = max(0., (clock-GAITS[mode][1])/(1.-GAITS[mode][1]))
                lateral = (.115 if photo_rig is not None else .125) + .035 * clearance + .012 * math.sin(math.pi*swing)**2
            elif mode == 'tuck':
                # Point the boot on takeoff, then dorsiflex the ankle ahead of landing.
                stance, advance, clearance, pitch = False, sign * .10 * fold, .12 * fold, .32 - .53 * air
                lateral = .145
            else:
                # Crouch, squat and impact compression keep both soles flat.
                stance, advance, clearance, pitch = True, 0., 0., 0.
                lateral = .174 if mode == 'squat' else .159
            h, k, a = (bind[i].translation for i in (thigh, shin, foot))
            hip = turn @ h
            ankle_rotation = Matrix.Rotation(pitch, 3, 'X')
            lowest = min((ankle_rotation @ point).y for point in sole)
            if mode in GAITS:
                # Roll around the sole contact patch. Rotating around the ankle
                # alone drags the planted heel or toe fore and aft under the body.
                contact = (heel if pitch < 0. else toe) - a
                advance -= ((ankle_rotation @ contact) - contact).z
            target = Vector((sign * lateral, clearance - lowest, a.z + advance))
            upper, lower = (k - h).length, (a - k).length
            reach = upper + lower - .006
            horizontal = math.hypot(target.x - hip.x, target.z - hip.z)
            if horizontal >= reach:
                raise ValueError(f"{mode} foot target exceeds leg reach: horizontal={horizontal} reach={reach}")
            # Lower the pelvis until the longest stance is reachable with a soft knee.
            needed = hip.y - target.y - math.sqrt(reach * reach - horizontal * horizontal)
            # Round the transition between the weight trajectory and the reach limit.
            blend = max(0., .018 - abs(drop - needed))
            drop = max(drop, needed) + blend * blend / .072
            targets.append((joints, target, ankle_rotation, stance))
        return Matrix.Translation((0, -drop, 0)) @ turn, targets
    def matrices(mode, phase):
        if mode == 'seat':
            if photo_rig is not None:
                return photo_seat(round(phase * 12 / (2 * math.pi)) % 12), True
            return seated, True
        use_gait = lead and mode in GAITS
        use_leg_targets = lead and (use_gait or mode in ('low', 'squat', 'tuck', 'land'))
        fast = mode in ('run', 'sprint')
        bend = mode in ('low','creep','squat','tuck')
        amp = {'idle':0,'walk':.55,'run':.74,'sprint':.92,'low':0,'creep':.32,
               'pour':0,'welcome':0,'squat':0,'tuck':0,'latch':0,'land':0,'turn':0}[mode]
        a = math.sin(phase)
        angles = {'lumbar':(.30 if bend else (.13 if fast else .025))+.013*math.cos(phase),
                  'chest':-.07 if bend else .012*math.sin(phase),
                  'neck':-.19 if bend else -.022,'head':.012*math.cos(phase)}
        for sign,suffix in [(1,'.L'),(-1,'.R')]:
            swing=sign*a
            angles['thigh'+suffix]=(-.92 if bend else -.07)-amp*swing
            angles['shin'+suffix]=(1.75 if bend else .16)+amp*.72*max(0,-sign*math.cos(phase))
            angles['foot'+suffix]=-(angles['thigh'+suffix]+angles['shin'+suffix])*.82
            if use_gait:
                # The arm opposes the same-side foot. The elbow and wrist follow
                # the upper arm with their own lag rather than moving as one rod.
                clock = phase + (2 * math.pi * .055 if mode == 'run' else 0.)
                arm_swing = sign * math.cos(clock - .22)
                forearm_swing = sign * math.cos(clock - .72)
                wrist_swing = sign * math.cos(clock - 1.04)
                shoulder = {'walk':.30, 'run':.52, 'sprint':.68, 'creep':.23}[mode]
                elbow = {'walk':-.34, 'run':-.76, 'sprint':-.98, 'creep':-.47}[mode]
                if photo_regional and mode in ('run', 'sprint'):
                    # Keep the faster upper-body swing inside the loose fitted shirt.
                    shoulder *= .62 if mode == 'sprint' else .78
                    elbow *= .78 if mode == 'sprint' else .88
                follow = {'walk':.11, 'run':.17, 'sprint':.21, 'creep':.14}[mode]
                angles['collar'+suffix] = .045 * arm_swing
                angles['upper_arm'+suffix] = (-.18 if bend else 0) + shoulder * arm_swing
                angles['forearm'+suffix] = elbow - follow * forearm_swing
                angles['hand'+suffix] = .055 * wrist_swing
            else:
                angles['upper_arm'+suffix]=(-.28 if bend else 0)+amp*.77*swing
                angles['forearm'+suffix]=-.28-(.75 if fast else .08)-amp*.11*swing
        if mode in ('squat','tuck'):
            angles['lumbar']=.40
            for side in ('.L','.R'):
                angles['thigh'+side]=-1.32 if mode=='squat' else -.95
                angles['shin'+side]=2.08 if mode=='squat' else 1.48
                angles['foot'+side]=-.69
                angles['upper_arm'+side]=-.85 if mode=='squat' else -.42
                angles['forearm'+side]=-.60
        if mode == 'latch':
            angles.update({'lumbar':.18,'chest':.09,'neck':-.09,
                           'upper_arm.R':-.64,'forearm.R':-.36,'hand.R':-.06})
            for side in ('.L','.R'):
                angles['thigh'+side]=-.36
                angles['shin'+side]=.68
                angles['foot'+side]=-.29
        if mode == 'land':
            angles.update({'lumbar':.20, 'chest':-.04, 'neck':-.11,
                           'upper_arm.L':-.24, 'upper_arm.R':-.24})
        if mode == 'turn':
            # Counter-rotate the torso and head through an in-place direction
            # change while leaving the original feet planted at the root.
            follow = math.sin(phase)
            angles['lumbar'] = .035 * follow
            angles['chest'] = -.035 * follow
            angles['neck'] = .018 * follow
            angles['head'] = .12 * follow
        if mode == 'welcome':
            angles.update({'upper_arm.R':-.52,'forearm.R':-.91,'neck':.16,'head':.11})
        if mode == 'pour':
            # Right hand reaches to Varsha Tea's low service lever while both feet stay planted.
            angles.update({'lumbar':-.065, 'chest':-.045, 'upper_arm.R':-.92,
                           'forearm.R':-.79, 'hand.R':.14, 'neck':.18, 'head':.085})
        hips, targets = lead_legs(mode, phase) if use_leg_targets else (None, [])
        palette=[]
        for i,b in enumerate(bones):
            pivot=bind[i].translation
            local=Matrix.Translation(pivot) @ Matrix.Rotation(angles.get(b.name,0),4,'X') @ Matrix.Translation(-pivot)
            if mode == 'turn':
                side_yaw = {'pelvis':.10,'lumbar':.045,'chest':-.18,'neck':-.06,'head':.10,
                            'upper_arm.L':.025,'upper_arm.R':-.025}.get(b.name,0.) * math.sin(phase)
                if side_yaw:
                    local = local @ Matrix.Translation(pivot) @ Matrix.Rotation(side_yaw,4,'Y') @ Matrix.Translation(-pivot)
            # Dev's doorway gait was fitted before the pavement walk's counter-rotation.
            if not shop_resident and mode in ('walk','run','sprint') and b.name in ('pelvis','chest'):
                counter = -math.cos(phase) if use_gait else a
                twist={'walk':.065, 'run':.085, 'sprint':.102}[mode]*counter*(1 if b.name=='pelvis' else -1.65)
                local=local @ Matrix.Translation(pivot) @ Matrix.Rotation(twist,4,'Y') @ Matrix.Translation(-pivot)
            if use_leg_targets and i == pelvis:
                local = hips
            if photo_rig is not None and b.name.startswith('upper_arm.'):
                side = 1 if b.name.endswith('.L') else -1
                inward = .22 + (.28 if use_gait else 0.)
                local = local @ Matrix.Translation(pivot) @ Matrix.Rotation(-side*inward,4,'Z') @ Matrix.Translation(-pivot)
            # For the playable lead, load the stance-side waist and let the upper chest
            # counterbalance it. Neither leg nor the grounded simulation root is displaced.
            if use_gait:
                clock = phase + (2 * math.pi * .055 if mode == 'run' else 0.)
                side = 1 if b.name.endswith('.L') else -1
                rotation = Matrix.Identity(4)
                if b.name in ('lumbar','chest','neck','head'):
                    pace = {'walk':.052, 'run':.075, 'sprint':.080, 'creep':.033}[mode]
                    lean = math.cos(clock-.30)*pace
                    lean *= {'lumbar':1.,'chest':-.58,'neck':-.30,'head':-.12}[b.name]
                    pitch = math.sin(2*clock-.40)*{'lumbar':.018,'chest':-.014,'neck':-.008,'head':.004}[b.name]
                    yaw = math.cos(clock-.18)*{'lumbar':.024,'chest':-.025,'neck':.018,'head':-.012}[b.name]
                    rotation = Matrix.Rotation(yaw,4,'Y') @ Matrix.Rotation(lean,4,'Z') @ Matrix.Rotation(pitch,4,'X')
                elif b.name.startswith('collar.'):
                    # Shoulders trace a small sideways arc as each arm swings.
                    sweep = side*(.040 + .014*math.sin(clock-side*.25))
                    rotation = Matrix.Rotation(sweep,4,'Z') @ Matrix.Rotation(-side*.025*math.cos(clock-.5),4,'Y')
                elif b.name.startswith('upper_arm.'):
                    # Keep the relaxed hands outside the shirt and hips. The
                    # lateral opening is eased through the arm's own follow-through.
                    opening = side*(.28 + .025*math.sin(clock-side*.30))
                    rotation = Matrix.Rotation(opening,4,'Z') @ Matrix.Rotation(-side*.022*math.cos(clock-.75),4,'Y')
                elif b.name.startswith('hand.'):
                    rotation = Matrix.Rotation(side*.025*math.sin(clock-1.1),4,'Z')
                local = local @ Matrix.Translation(pivot) @ rotation @ Matrix.Translation(-pivot)
            if shop_resident and mode=='welcome' and b.name in ('head','chest'):
                glance=(.12+.065*math.sin(phase))*(1 if b.name=='head' else -.30)
                local = local @ Matrix.Translation(pivot) @ Matrix.Rotation(glance,4,'Y') @ Matrix.Translation(-pivot)
            palette.append(palette[parents[i]] @ local if parents[i]>=0 else local)
        for (thigh, shin, foot, toe), target, ankle_rotation, _ in targets:
            # Find the knee in the bend plane with the original thigh and shin lengths.
            h, k, a = (bind[i].translation for i in (thigh, shin, foot))
            hip = palette[pelvis] @ h
            upper, lower = (k - h).length, (a - k).length
            line = target - hip
            distance = line.length
            axis = line / distance
            pole = Vector((0., 0., 1.))
            bend = (pole - axis * axis.dot(pole)).normalized()
            along = (upper * upper - lower * lower + distance * distance) / (2 * distance)
            knee = hip + axis * along + bend * math.sqrt(max(0., upper * upper - along * along))
            palette[thigh] = move_bone(h, hip, k - h, knee - hip)
            palette[shin] = move_bone(k, knee, a - k, target - knee)
            palette[foot] = Matrix.Translation(target) @ ankle_rotation.to_4x4() @ Matrix.Translation(-a)
            palette[toe] = palette[foot]
        return palette, not use_leg_targets or any(target[-1] for target in targets)
    # Absolute positions in millimetres and unit normals in signed 16-bit storage.
    # Cyclic phase samples are blended in the playable render path.
    modes=['idle','walk','sprint','low','creep','seat','pour','squat','tuck','latch','run','land']
    if shop_resident:
        modes=['idle','walk','seat','welcome']
    if pedestrian or photo_walk_only:
        modes=['idle','walk']
    if regional_extended:
        modes=['idle','walk','seat','welcome','run','sprint']
    if photo_regional:
        modes=['idle','walk','turn','welcome','run','sprint']
    samples=12
    grip_samples = {}
    contact_frames = array.array('h')
    look_frames = bytearray()
    with destination.open('wb') as out:
        out.write(struct.pack('<4sIII',b'KVP1',len(vertices),len(modes),samples))
        for mode in modes:
            heights=[]
            for f in range(samples):
                mats, grounded = matrices(mode,2*math.pi*f/samples)
                normals=[m.to_3x3().inverted().transposed() for m in mats]
                pp=[]; nn=[]
                phase = 2*math.pi*f/samples
                sway = (.21 if mode in ('run','sprint') else .14)*math.sin(phase-.65)
                hair_pivot = Vector((0.,1.505,-.16))
                for index,(v,n,w) in enumerate(zip(pos,norm,weights)):
                    if (lead and mode in ('walk','run','sprint')
                            and index>=body_count and v.y<hair_pivot.y and v.z<-.13):
                        # Bend the shell and the raised strands together in bind space.
                        # Ease from the nape into the free length, before head motion.
                        fall = min(1., (hair_pivot.y-v.y)/.16)
                        curl = Matrix.Rotation(sway*fall*fall,3,'Z')
                        v = hair_pivot + curl @ (v-hair_pivot)
                        n = curl @ n
                    if lead and mode in HAND_MOTION and index < body_count and photo_rig is None:
                        hand_weight = sum(weight for j,weight in w if names[j] in ('hand.L','hand.R'))
                        v,n = shape_hand(v,n,hand_weight,mode,phase)
                    if mode == 'seat' and index in wheel_skin:
                        v,n = wheel_skin[index]
                    elif photo_rig is not None and any(names[j].startswith('hand.') for j,_ in w):
                        hand_side = 1 if v.x > 0 else -1
                        grip = {'walk':.47,'run':.60,'sprint':.68,'creep':.58}.get(mode,.38)
                        if mode in GAITS:
                            grip *= 1+.18*math.sin(phase-.82+(0 if hand_side > 0 else math.pi))
                        v,n = photo_fingers(v,n,hand_side,grip)
                    vp=Vector((0,0,0)); vn=Vector((0,0,0))
                    for j,weight in w:
                        vp+=(mats[j] @ v)*weight
                        vn+=(normals[j] @ n)*weight
                    pp.append(vp);nn.append(vn.normalized())
                low=min(v.y for v in pp)
                offset=Vector((0,low if grounded else 0,0))
                if mode=='seat' and (shop_resident or regional_extended):
                    # Keep both shoe soles under their standing positions during the rise.
                    feet=[i for i,v in enumerate(pos) if v.y < .055]
                    offset.z=sum(pp[i].z-pos[i].z for i in feet)/len(feet)
                elif mode=='seat':
                    j=names.index('pelvis')
                    offset=mats[j] @ bind[j].translation
                if mode == 'seat' and lead and body_triangles is not None:
                    if not grip_samples:
                        import numpy as np
                        import runpy
                        from pathlib import Path
                        fit_grip = runpy.run_path(str(Path(__file__).with_name('seat-grip-fit.py')))['fit']
                        steer_grip = runpy.run_path(str(Path(__file__).with_name('steer-grip.py')))['fit']
                        influence = {}
                        pivots = {}
                        for side in ('L','R'):
                            for part in ('hand','forearm','upper_arm'):
                                name = part + '.' + side
                                influence[part + '_' + side] = np.array([
                                    sum(w for n,w in row if n == name) for row in skin
                                ] + [0.] * (len(vertices)-body_count))
                                bone = names.index(name)
                                pivots[part + '_' + side] = np.array(mats[bone] @ bind[bone].translation - offset)
                        influence['neck_head'] = np.array([
                            sum(w for n, w in row if n in ('neck', 'head')) for row in skin
                        ] + [0.] * (len(vertices) - body_count))
                        control_grip = fit_grip(vertices, [p-offset for p in pp], nn,
                                                body_triangles, influence, pivots)
                        grip_samples[0] = fit_grip(vertices, [p-offset for p in pp], nn,
                                                   body_triangles, influence, pivots,
                                                   radius=.026, curl_start=.024, opposition=1.1)
                        protected = influence['neck_head'] > .001
                        grip_samples[0][0][protected] = control_grip[0][protected]
                        grip_samples[0][1][protected] = control_grip[1][protected]
                    step = steering_steps[f]
                    if step not in grip_samples:
                        neutral, normals_at_neutral = grip_samples[0]
                        grip_samples[step] = steer_grip(vertices, [p-offset for p in pp], neutral,
                                                        normals_at_neutral, body_triangles, influence,
                                                        pivots, step * math.pi / 20)
                    fitted, fitted_normals = grip_samples[step]
                    pp = [Vector(p) + offset for p in fitted]
                    nn = [Vector(n) for n in fitted_normals]
                if pose_callback is not None:
                    pose_callback(mode, f, names, parents, bind, mats, offset)
                packed=array.array('h')
                for v,n in zip(pp,nn):
                    packed.extend(round(x*1000) for x in v-offset)
                    packed.extend(round(max(-1,min(1,x))*32767) for x in n)
                out.write(packed.tobytes())
                if lead:
                    for name in ('lumbar', 'neck', 'head'):
                        bone = names.index(name)
                        point = mats[bone] @ bind[bone].translation - offset
                        look_frames.extend(struct.pack('<hhh', *(round(x*1000) for x in point)))
                    for (_, (thigh, shin, foot, _), _), (heel, toe) in zip(legs, contact_sites):
                        sites = [(thigh, bind[thigh].translation), (shin, bind[shin].translation),
                                 (foot, bind[foot].translation), (foot, heel), (foot, toe)]
                        for bone, site in sites:
                            contact_frames.extend(round(x * 1000) for x in mats[bone] @ site - offset)
                heights.append(round(max(v.y for v in pp)-low,3))
            print(mode,min(heights),max(heights),flush=True)
    if lead and not photo_walk_only:
        # Existing disjoint skin influences drive the leg and look corrections.
        # Six lanes hold thigh, shin and shoe weights for each side. The final
        # two hold the neck and head weights from the same normalized skin.
        lanes = {}
        for index, (_, (thigh, shin, foot, toe), _) in enumerate(legs):
            lanes.update({thigh: 3 * index, shin: 3 * index + 1,
                          foot: 3 * index + 2, toe: 3 * index + 2})
        lanes.update({names.index('neck'): 6, names.index('head'): 7})
        packed_weights = bytearray()
        for vertex in weights:
            influences = [0.] * 8
            for bone, weight in vertex:
                if bone in lanes:
                    influences[lanes[bone]] += weight
            packed_weights.extend(int(255 * min(1., influence)) for influence in influences)
        with destination.with_suffix('.feet').open('wb') as contacts:
            contacts.write(struct.pack('<4sIII', b'KFC2', len(vertices), len(modes) * samples, 8))
            contacts.write(contact_frames.tobytes())
            contacts.write(packed_weights)
        with destination.with_suffix('.look').open('wb') as anchors:
            anchors.write(struct.pack('<4sIII', b'KLA2', len(modes) * samples, 3, 6))
            anchors.write(look_frames)
