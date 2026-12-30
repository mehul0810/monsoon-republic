import AegisAssets
import AegisCore
import Foundation
import simd

/// One immutable retargeted animation set shared by every actor using a fitted
/// rig. Source mocap is cooked offline; simulation owns travel and timing.
/// AEGIS owns interpolation, full semantic retarget and two-bone fitting.
struct RegionalSkeletalMotion: Sendable {
  struct Input {
    var cycle: Float = 0
    var weight: Float = 0
    var gait: Float = 0
    var idlePhase: Float = 0
    var turn: Float = 0
    var crouch: Float = 0
    var jump: Float = 0
    var landingHandWeight: Float = 0
    var squat: Float = 0
    var seat: Float = 0
    var gesture: Float = 0
    var model: simd_float4x4? = nil
    // Preserve the existing critically-damped camera/anticipation response
    // on the actual bones rather than old mesh-specific vertex overlays.
    var bodyAngles: SIMD4<Float> = .zero
    var headAngles: SIMD3<Float> = .zero
    var neckRoll: Float = 0
    var ribYaw: Float = 0
  }

  struct Library: Sendable {
    private struct File: Decodable {
      struct Joint: Decodable {
        let id: UInt32
        let parent: Int?
        let rest: [Float]
      }
      struct Clip: Decodable {
        struct Track: Decodable {
          struct Key: Decodable { let time: Double; let local: [Float] }
          let joint: Int
          let keys: [Key]
        }
        let name: String
        let duration: Double
        let metresPerCycle: Float
        let tracks: [Track]
      }
      let version: Int
      let joints: [Joint]
      let clips: [Clip]
    }
    let skeleton: Skeleton
    let clips: [String: SkeletalClip]
    let distances: [String: Float]
    let sampleTimes: [String:[Double]]

    init(data: Data) throws {
      let file = try JSONDecoder().decode(File.self, from: data)
      guard file.version == 1, file.joints.count == 22,
            file.joints.enumerated().allSatisfy({$0.element.id == UInt32($0.offset)}),
            (2...24).contains(file.clips.count) else { throw RegionalSkinnedCast.Failure.invalidMotion }
      func transform(_ values: [Float]) throws -> Skeleton.Transform {
        guard values.count == 10,
              let t = Skeleton.Transform(translation: [values[0],values[1],values[2]],
                                         rotationXYZW: [values[3],values[4],values[5],values[6]],
                                         scale: [values[7],values[8],values[9]]) else {
          throw RegionalSkinnedCast.Failure.invalidMotion
        }
        return t
      }
      let joints = try file.joints.map { Skeleton.Joint(id:$0.id, parentIndex:$0.parent,
                                                       restLocal:try transform($0.rest)) }
      guard let source = Skeleton(id: 90001, joints: joints, maximumJoints: 22) else {
        throw RegionalSkinnedCast.Failure.invalidMotion
      }
      let validNames = Set(["idle","walk","run","sprint","turn","crouch","crouchIdle","crouchWalk",
                            "jump","squat","seat","gesture","greet","rise","stop"])
      var bank: [String: SkeletalClip] = [:]
      var travel: [String: Float] = [:]
      var times: [String:[Double]] = [:]
      for record in file.clips {
        guard validNames.contains(record.name), bank[record.name] == nil,
              (0.1...12).contains(record.duration), (0...8).contains(record.metresPerCycle),
              (1...22).contains(record.tracks.count) else { throw RegionalSkinnedCast.Failure.invalidMotion }
        let tracks = try record.tracks.map { track throws -> SkeletalClip.Track in
          guard (1...181).contains(track.keys.count) else { throw RegionalSkinnedCast.Failure.invalidMotion }
          return SkeletalClip.Track(jointIndex:track.joint, keyframes:try track.keys.map {
            SkeletalClip.Keyframe(timeSeconds:$0.time, transform:try transform($0.local))
          })
        }
        guard let clip = SkeletalClip(skeleton:source, durationSeconds:record.duration,
                                      tracks:tracks, maximumKeyframes:4096) else {
          throw RegionalSkinnedCast.Failure.invalidMotion
        }
        bank[record.name] = clip
        travel[record.name] = record.metresPerCycle
        times[record.name] = Set(record.tracks.flatMap { $0.keys.map(\.time) } + [0,record.duration]).sorted()
      }
      guard bank["idle"] != nil, bank["walk"] != nil, bank["run"] != nil,
            let distance = travel["walk"], (0.5...2.5).contains(distance) else {
        throw RegionalSkinnedCast.Failure.invalidMotion
      }
      skeleton = source; clips = bank; distances = travel; sampleTimes = times
    }
  }

  let skeleton: Skeleton
  let clips: [String: SkeletalClip]
  let distances: [String: Float]
  let lead: RegionalLead?
  private let standardHands: Bool
  private let hands: HandShapes?
  /// Two sole sample points for each side, measured from the actual boot mesh
  /// in bind space. Do not assume every character's ankle clearance is equal.
  private let soles: [[SIMD3<Float>]]
  private let footIndices = [16,20]
  private let stanceBody: SkeletalBody
  private var anchors = [simd_float4x4]()
  private let toeIndices = [17,21]

  init(rig: Skeleton, parts: [SkinnedMeshPack.Asset], library: Library) throws {
    self.skeleton = rig
    let standard = parts.count == 5
    standardHands = standard
    lead = standard ? RegionalLead(rig:rig) : nil
    guard RegionalSkinnedCast.validHierarchy(rig) else {
      throw RegionalSkinnedCast.Failure.invalidMotion
    }
    // Normalized ankle weights for kinematics only. Gameplay physics keeps
    // its own masses. Landmark IDs come from the admitted body hierarchy.
    let ankles = footIndices.map { rig.joints[$0].id }
    guard let body = SkeletalBody(version:1, skeletonID:rig.id, skeleton:rig, source:.authored,
      kilograms:1, segments:ankles.map { .init(jointID:$0,kilograms:0.5,localCenter:.zero) },
      landmarks:ankles.map { .init(id:$0,jointID:$0,localPoint:.zero,localAxis:[0,0,1]) })
    else { throw RegionalSkinnedCast.Failure.invalidMotion }
    stanceBody = body
    hands = rig.joints.count == RegionalSkinnedCast.articulatedJointCount ? try HandShapes(rig, fittedLead:lead != nil) : nil
    // The approved legacy captured clips have 22 semantic body joints.
    // Retarget on that exact hierarchy, then lift the resulting key times
    // to the complete actor rig; fingers stay at bind pose until the
    // individually fitted, bounded hand animation layer below.
    let targetBody:Skeleton
    if rig.joints.count==RegionalSkinnedCast.bodyJointCount {targetBody=rig}
    else {
      guard let body=Skeleton(id:rig.id+1_000_000,
        joints:Array(rig.joints.prefix(RegionalSkinnedCast.bodyJointCount)),maximumJoints:22)
      else {throw RegionalSkinnedCast.Failure.invalidMotion}
      targetBody=body
    }
    let mapping = targetBody.joints.map { SkeletalClip.RetargetJoint(sourceID:$0.id, targetID:$0.id) }
    var bank: [String: SkeletalClip] = [:]
    for (name, source) in library.clips {
      guard let clip = source.retargeted(to:targetBody, mapping:mapping,
        maximumJoints:22, maximumSourceKeyframes:4096, maximumOutputKeyframes:8192) else {
        throw RegionalSkinnedCast.Failure.invalidMotion
      }
      if rig.joints.count==RegionalSkinnedCast.bodyJointCount {bank[name]=clip;continue}
      guard let times=library.sampleTimes[name],(2...372).contains(times.count) else {
        throw RegionalSkinnedCast.Failure.invalidMotion
      }
      var tracks=Array(repeating:[SkeletalClip.Keyframe](),count:RegionalSkinnedCast.bodyJointCount)
      for time in times {
        guard let pose=clip.sample(at:time),pose.locals.count==tracks.count else {
          throw RegionalSkinnedCast.Failure.invalidMotion
        }
        for i in tracks.indices {tracks[i].append(.init(timeSeconds:time,transform:pose.locals[i]))}
      }
      guard let extended=SkeletalClip(skeleton:rig,durationSeconds:clip.durationSeconds,
        tracks:tracks.enumerated().map{.init(jointIndex:$0.offset,keyframes:$0.element)},
        maximumKeyframes:8192) else {throw RegionalSkinnedCast.Failure.invalidMotion}
      bank[name]=extended
    }
    self.clips = bank
    // Retargeting preserves target limb lengths. Scale measured ground
    // travel by the ratio of real joint-chain lengths rather than changing
    // playback rate arbitrarily for every height and body type.
    func legLength(_ rig: Skeleton) -> Float {
      simd_length(rig.joints[15].restLocal.translation) + simd_length(rig.joints[16].restLocal.translation)
    }
    let scale = min(1.3,max(0.75,legLength(rig) / max(0.01,legLength(library.skeleton))))
    self.distances = library.distances.mapValues { $0 * scale }
    guard let rest = rig.globalMatrices(for:rig.restPose) else {
      throw RegionalSkinnedCast.Failure.invalidMotion
    }
    var shoePoints = [[SIMD3<Float>]](repeating:[], count:2)
    for part in parts {
      let mesh = part.binding.mesh
      for sub in mesh.submeshes where sub.material.rawValue == 5 {
        for index in Set(mesh.indices[sub.indexRange]) {
          let p = mesh.vertices[Int(index)].position
          shoePoints[p.x >= 0 ? 0 : 1].append(p)
        }
      }
    }
    self.soles = (0..<2).map { side in
      let ankle = rest[side == 0 ? 16 : 20].columns.3
      let foot = SIMD3<Float>(ankle.x,ankle.y,ankle.z)
      return Self.soleOffsets(shoePoints[side], ankle: foot)
    }
    if let walk = plantTargets("walk",gait:0), let run = plantTargets("run",gait:1) {
      anchors = [walk,run,plantTargets("sprint",gait:2) ?? run]
    }
  }

  /// Skin the mesh-derived heel and rolling toe just as the ground solver does.
  func shoeContacts(_ palette: [simd_float4x4], model: simd_float4x4) -> simd_float4x4 {
    var contacts = simd_float4x4(columns: (.zero,.zero,.zero,.zero))
    guard palette.count >= skeleton.joints.count else { return contacts }
    for leg in 0..<2 {
      let ankle = footIndices[leg]
      let rest = skeleton.inverseBindMatrices[ankle].inverse.columns.3
      for end in 0..<2 {
        let joint = end == 0 ? ankle : toeIndices[leg]
        let bind = rest + SIMD4<Float>(soles[leg][end],0)
        contacts[2*leg+end] = model * (palette[joint] * bind)
      }
    }
    return contacts
  }

  static func soleOffsets(_ points: [SIMD3<Float>], ankle: SIMD3<Float>) -> [SIMD3<Float>] {
    let minY = points.map(\.y).min() ?? 0.012
    let bottom = points.filter { $0.y <= minY + 0.022 }
    // A flat shoe edge can have many vertices at the same depth. Prefer the
    // lowest, then the nearest to the ankle axis, independent of Set order.
    func end(_ front: Bool) -> SIMD3<Float> {
      let point = bottom.min { a,b in
        if a.z != b.z { return front ? a.z > b.z : a.z < b.z }
        if a.y != b.y { return a.y < b.y }
        let da = abs(a.x-ankle.x), db = abs(b.x-ankle.x)
        return da == db ? a.x < b.x : da < db
      }
      return (point ?? SIMD3(ankle.x,minY,ankle.z + (front ? 0.13 : -0.055))) - ankle
    }
    return [end(false),end(true)]
  }

  func cycleDistance(gait: Float = 0, crouch: Float = 0) -> Float {
    let walk = max(0.5,distances["walk"] ?? 1.25)
    let run = max(0.7,distances["run"] ?? 1.65)
    let sprint = max(0.8,distances["sprint"] ?? run)
    let speed = min(2,max(0,gait))
    let upright = speed <= 1 ? walk+(run-walk)*speed : run+(sprint-run)*(speed-1)
    let low = max(0.5,distances["crouchWalk"] ?? (walk*0.72))
    return upright+(low-upright)*min(1,max(0,crouch))
  }

  func pose(input: Input, onDoubleSupport: ((SkeletalBody.Stance) -> Void)? = nil) -> Skeleton.Pose? {
    let values = [input.cycle,input.weight,input.gait,input.idlePhase,input.turn,
                  input.crouch,input.jump,input.landingHandWeight,input.squat,input.seat,input.gesture]
    guard values.allSatisfy(\.isFinite) else { return nil }
    func clamp(_ value:Float) -> Float { min(1, max(0,value)) }
    func cycle(_ value:Float) -> Double { Double(value - floor(value)) }
    func sample(_ name:String, _ phase:Float, loop:Bool = true) -> Skeleton.Pose? {
      guard let clip = clips[name] else { return nil }
      return clip.sample(at:(loop ? cycle(phase) : Double(clamp(phase))) * clip.durationSeconds,
                         wrap:loop ? .loop : .clamp)
    }
    func blend(_ a:Skeleton.Pose, _ b:Skeleton.Pose?, _ weight:Float) -> Skeleton.Pose {
      guard let b else { return a }
      return skeleton.blendedPose(from:a,to:b,weight:clamp(weight)) ?? a
    }
    guard let idle = sample("idle",input.idlePhase), let walk = sample("walk",input.cycle),
          let run = sample("run",input.cycle) else { return nil }
    let gait = min(2,max(0,input.gait))
    let travel = gait <= 1 ? blend(walk,run,gait)
      : blend(run,sample("sprint",input.cycle) ?? run,gait - 1)
    var result = blend(idle,travel,input.weight)
    if input.turn > 0 { result = blend(result,sample("turn",input.cycle),input.turn) }
    if input.crouch > 0 {
      let still = sample("crouchIdle",input.idlePhase) ?? sample("crouch",0,loop:false)
      let low = still.map { blend($0,sample("crouchWalk",input.cycle) ?? sample("crouch",input.cycle),input.weight) }
      result = blend(result,low,input.crouch)
    }
    if input.squat > 0 {
      let low = sample("squat",1,loop:false) ?? sample("crouchIdle",input.idlePhase)
      result = blend(result,low,input.squat)
      if clips["squat"] == nil { result = deepSquat(result, amount:clamp(input.squat)*0.14) }
    }
    if input.seat > 0 { result = blend(result,sample("seat",1,loop:false),input.seat) }
    if input.jump > 0 {
      let phase = clamp(input.jump)
      let envelope = min(1,min(phase/0.12,(1-phase)/0.12))
      result = blend(result,sample("jump",phase,loop:false),envelope)
    } else if input.jump < 0 {
      result = blend(result,sample("crouchIdle",0),(-input.jump)*0.45)
    }
    if input.gesture > 0, let gesture = sample("gesture",0.5,loop:false) ?? sample("greet",0.5,loop:false) {
      result = skeleton.blendedPose(from:result,to:gesture,subtreeRoot:10,weight:clamp(input.gesture)) ?? result
    }
    // Fit terrain only during grounded movement. The root/controller owns
    // airborne and seated placement; IK must not fight those actions.
    result = applyLook(result,input:input)
    // Captured arm directions alone are not a fitted body contact model:
    // a narrow donor can put a retargeted wrist through a wider garment.
    // Correct ordinary locomotion only; preserve authored seated and
    // interaction poses and the captured leg/root timing.
    if input.weight > 0.15 && input.gesture < 0.01 && input.seat < 0.01 &&
       abs(input.jump) < 0.02 && input.crouch < 0.1 && input.squat < 0.1 {
      result = clearanceFitted(result,run:clamp(gait)*clamp(input.weight),
                               engagement:simd_smoothstep(Float(0.15),0.45,input.weight))
    }
    if input.model != nil && input.jump < 0.02 && input.seat < 0.02 {
      result = groundFitted(result,input:input,onDoubleSupport:onDoubleSupport)
    }
    return clearClothes(articulateHands(result,input:input),input:input)
  }

  // Solve the two maximum shapes once per fitted rig. Playback only blends
  // these rotations, so the palm solve never scales with the frame rate.
  private struct HandShapes: Sendable {
    let relaxed, running, stride: Skeleton.Pose

    init(_ rig: Skeleton, fittedLead:Bool) throws {
      let invalid = RegionalSkinnedCast.Failure.invalidMotion
      let wrists = [9,13]
      // Normalized wrist weights for kinematic sampling only. No mass or
      // centre of gravity from this adapter enters gameplay physics.
      let limits = try rig.joints.dropFirst(RegionalSkinnedCast.bodyJointCount).map { joint in
        guard let limit = SkeletalBody.JointLimit(jointID:joint.id, localAxis:[0,0,1],
          twistRadians:[-0.85,0.85], maximumSwingRadians:0.85) else { throw invalid }
        return limit
      }
      guard let body = SkeletalBody(version:1, skeletonID:rig.id, skeleton:rig, source:.authored,
        kilograms:1, segments:wrists.map { .init(jointID:rig.joints[$0].id,kilograms:0.5,localCenter:.zero) },
        landmarks:wrists.map { .init(id:rig.joints[$0].id,jointID:rig.joints[$0].id,
          localPoint:.zero,localAxis:[0,0,1]) }, jointLimits:limits) else { throw invalid }

      func shape(_ bends: [Float], restingFingers: [Float]? = nil, gathering:Bool = false) throws -> Skeleton.Pose {
        var pose = rig.restPose
        for (side,wrist) in wrists.enumerated() {
          var curls = [SkeletalBody.DigitCurl]()
          for digit in 0..<5 {
            let first = RegionalSkinnedCast.bodyJointCount + side*15 + digit*3
            let root = rig.joints[first].restLocal
            let link = simd_quatf(vector:root.rotationXYZW).act(rig.joints[first+1].restLocal.translation)
            // The fitted A-pose uses mirrored palms and a shared forward axis.
            let inward = simd_cross(link,SIMD3<Float>(0,0,1)) * (side == 0 ? Float(1) : -1)
            guard simd_length_squared(inward) > 1e-10 else { throw invalid }
            let axis = simd_normalize(simd_cross(link,inward))
            // A resting hand closes progressively from index to little finger.
            // Keep the thumb and the interaction/steering grip unchanged.
            let cascade:Float = restingFingers != nil ? 0.88 + Float(digit-1)*0.115 : 1
            let flexion = digit == 0 ? bends : (restingFingers ?? bends)
            // A loose running fist cups from the little finger towards the index.
            // Fan around the palm normal, with opposite signs on mirrored hands.
            // Keep grip targets separate so the wheel and flask stay calibrated.
            let cup: [Float] = [0.69,0.93,1,1.04,1.08]
            let fan: [Float] = [0,-0.17,-0.06,0.05,0.20]
            let gain:Float = gathering ? cup[digit] : (digit == 0 ? 0.60 : cascade)
            let spread = gathering ? fan[digit] * (side == 0 ? 1 : -1) : 0
            guard let curl = SkeletalBody.DigitCurl(tipJointID:rig.joints[first+2].id,
              bendAxis:axis,bendsRadians:flexion.map { $0 * gain * 1.10 },
              spreadAxis:simd_normalize(inward),spreadRadians:spread) else { throw invalid }
            curls.append(curl)
          }
          guard let shaped = body.curlingDigits(pose,palmJointID:rig.joints[wrist].id,curls:curls)
          else { throw invalid }
          pose = shaped
        }
        return pose
      }
      relaxed = try shape([0.21,0.33,0.17],restingFingers:fittedLead ? [0.31,0.40,0.21] : nil)
      running = try shape([0.53,0.71,0.39])
      stride = fittedLead ? try shape([0.62,0.70,0.42],gathering:true) : running
    }
  }

  /// Each skinned point is a convex blend of palette-transformed bind points.
  /// Enclose each joint sphere by the row norms, including any nonuniform scale.
  static func drawBounds(radius: Float, palette: [simd_float4x4], model: simd_float4x4,
                         wind: SIMD2<Float>) -> StaticClipBounds? {
    guard radius.isFinite, radius > 0, (1...54).contains(palette.count) else { return nil }
    var lo = SIMD3<Float>(repeating:.infinity), hi = -lo
    for joint in palette {
      let m = (model * joint).columns
      let r = (m.0*m.0 + m.1*m.1 + m.2*m.2).squareRoot() * radius
      let center = SIMD3(m.3.x,m.3.y,m.3.z)
      let pad = SIMD3(r.x,r.y,r.z)
      guard (center+pad).max().isFinite, (center-pad).min().isFinite,
            center.x.isFinite,center.y.isFinite,center.z.isFinite,
            r.x.isFinite,r.y.isFinite,r.z.isFinite else { return nil }
      lo = simd_min(lo,center-pad)
      hi = simd_max(hi,center+pad)
    }
    let margin = SIMD3<Float>(abs(wind.x),0,abs(wind.y))*0.07 + SIMD3(repeating:0.02)
    return StaticClipBounds(minimum:lo-margin,maximum:hi+margin)
  }

  private func articulateHands(_ pose: Skeleton.Pose, input: Input) -> Skeleton.Pose {
    guard let hands else { return pose }
    let locked = max(input.gesture,input.seat,abs(input.jump),input.squat,input.crouch,input.landingHandWeight)
    guard locked < 1 else { return pose }
    let walking = min(1,max(0,input.weight))
    let effort = walking * min(1,max(0,input.gait))
    let close = lead == nil ? effort : 0.17*walking + 0.83*effort
    let phase = (input.cycle - floor(input.cycle)) * 2 * Float.pi
    let idle = (input.idlePhase - floor(input.idlePhase)) * 2 * Float.pi
    var locals = pose.locals
    // The retargeted wrist orientation can lag behind a clearance-corrected
    // elbow. In forearm space, rotate the palm towards the forearm without
    // twisting it around its long axis. Preserve small bends and action poses.
    // Walking also steers the elbow around the torso. Ease large wrist
    // bends into that correction while retaining the captured wrist swing.
    let alignmentDrive = standardHands ? effort + 0.48*(walking-effort) : effort
    for (tip,middle) in [(9,28),(13,43)] where alignmentDrive>0 {
      let wrist = locals[tip]
      let rotation = simd_quatf(vector:wrist.rotationXYZW)
      let forward = wrist.translation
      let palm = rotation.act(locals[middle].translation)
      guard simd_length_squared(forward)>1e-8, simd_length_squared(palm)>1e-8 else { continue }
      let a = simd_normalize(palm), b = simd_normalize(forward)
      let alignment = simd_dot(a,b)
      let weight = 0.65*alignmentDrive*(1-max(0,locked))*(1-simd_smoothstep(Float(0.90),0.98,alignment))
      guard weight>0, alignment > -0.99 else { continue }
      let target = simd_quatf(from:a,to:b)*rotation
      if let adjusted = Skeleton.Transform(translation:forward,
          rotationXYZW:simd_slerp(rotation,target,weight).vector,scale:wrist.scale) {
        locals[tip] = adjusted
      }
    }
    for digit in 0..<10 {
      let offset = Float(digit / 5) * Float.pi + Float(digit % 5) * 0.5
      // Use the captured idle clock, independent of which foot stopped.
      // Stagger the free fingers without changing either thumb or full stride.
      let free = standardHands && digit % 5 != 0 && walking < 1
      let restPhase = idle + Float(digit / 5)*1.73 + Float(digit % 5)*0.57
      let first = RegionalSkinnedCast.bodyJointCount + digit*3
      for index in first..<(first+3) {
        // A single blend stays inside the solved digit limits. The distal
        // joints trail the knuckle as the hand starts to swing.
        let lag = Float(index-first)*0.18
        // Let the fingertips settle after the knuckles. The smaller
        // harmonic releases each digit at a different point in the cycle.
        let settle: Float = free ? (1-walking) * (lead == nil ? 0.72 : 1) * (0.070*sin(restPhase-lag)
          + 0.018*sin(2*restPhase+offset-2*lag)) : 0
        let pulse = settle + 0.10*walking*sin(phase + offset - lag)
        let weight = (1 - max(0,locked)) * (1 + pulse) / 1.10
        let target = simd_slerp(simd_quatf(vector:hands.relaxed.locals[index].rotationXYZW),
          simd_quatf(vector:hands.stride.locals[index].rotationXYZW),close)
        let old = locals[index]
        let rotation = simd_slerp(simd_quatf(vector:old.rotationXYZW),target,weight)
        guard let value = Skeleton.Transform(translation:old.translation,
          rotationXYZW:rotation.vector,scale:old.scale) else { return pose }
        locals[index] = value
      }
    }
    return skeleton.pose(localTransforms:locals) ?? pose
  }

  func closing(_ pose: Skeleton.Pose, wrist: Int) -> Skeleton.Pose? {
    guard let hands, wrist == 9 || wrist == 13 else { return nil }
    let begin = RegionalSkinnedCast.bodyJointCount + (wrist == 9 ? 0 : 15)
    var locals = pose.locals
    guard locals.count >= begin+15 else { return nil }
    for i in begin..<(begin+15) { locals[i] = hands.running.locals[i] }
    return skeleton.pose(localTransforms:locals)
  }

  // Keep the seated shoulder frame, then close the fingers on the rim
  // before the two-bone solve places the wrists.
  func steeringPose(_ input: Input) -> Skeleton.Pose? {
    guard let hands, let seated = pose(input:input) else { return nil }
    var locals = seated.locals
    for i in RegionalSkinnedCast.bodyJointCount..<locals.count { locals[i] = hands.running.locals[i] }
    return skeleton.pose(localTransforms:locals)
  }

  /// Steer the whole chain after finger curl. Wrist-only IK misses the
  /// thumb inside the shirt and the little finger against the same-side thigh.
  /// A shoulder rotation keeps the captured elbow flex and all joint lengths.
  private func clearClothes(_ pose:Skeleton.Pose,input:Input) -> Skeleton.Pose {
    guard let lead, input.seat < 1, let m=skeleton.globalMatrices(for:pose) else { return pose }
    var locals=pose.locals
    // Jump is a phase, not a blend. It reaches one just as the arms
    // return to idle, then resets on landing. Only release for the seat.
    let release = 1-simd_smoothstep(Float(0),1,input.seat)
    let scale:Float = lead == .kavya ? 1 : 1.045
    let hip=m[1].columns.3, chest=m[3].columns.3
    // Idris's open thumb approaches the raised thigh in the jump clip.
    // Ease an extra 1.4 degrees into the swing, returning to zero at both ends.
    let flight = simd_smoothstep(Float(0),0.15,min(input.jump,1-input.jump))
    let thumbRoom:Float = lead == .idris ? 0.025*flight : 0
    for (tip,sign,first) in [(9,Float(1),22),(13,Float(-1),37)] {
      let shoulder=m[tip-2].columns.3
      var angle:Float=0
      for i in (first-2)..<(first+15) {
        let joint = i < first ? tip+i-first+1 : i
        let point=m[joint].columns.3
        let drop=shoulder.y-point.y
        guard drop>0.075 else { continue }
        let center=hip+(chest-hip)*simd_smoothstep(hip.y,chest.y,point.y)
        let depth=abs(point.z-center.z)
        let near=1-simd_smoothstep(0.125*scale,0.30*scale,depth)
        let radius: Float = joint == tip-1 ? 0.224 : (joint == tip ? 0.265 : 0.235)
        let gap=radius*scale-sign*(point.x-center.x)
        angle=max(angle,near*gap/max(0.19,drop))
      }
      angle += thumbRoom
      guard angle>0 else { continue }
      let delta=simd_quatf(angle:sign*min(0.30,angle)*release,axis:[0,0,1])
      let parent=simd_quatf(m[tip-3])
      let upper=locals[tip-2]
      let rotation=parent.inverse*delta*parent*simd_quatf(vector:upper.rotationXYZW)
      guard let rotated=Skeleton.Transform(translation:upper.translation,rotationXYZW:rotation.vector,scale:upper.scale)
        else { return pose }
      locals[tip-2]=rotated
    }
    return skeleton.pose(localTransforms:locals) ?? pose
  }

  private func clearanceFitted(_ source:Skeleton.Pose, run:Float, engagement:Float) -> Skeleton.Pose {
    var fitted=source
    guard let rest=skeleton.globalMatrices(for:skeleton.restPose) else {return source}
    // Shoulder span gives each actor an independent conservative torso
    // clearance radius; the extra margin covers the fitted sleeve/hand.
    let span=simd_distance(rest[7].columns.3,rest[11].columns.3)
    let clearance=max(0.11,min(0.27,span*0.41+0.045))
    func p(_ a:simd_float4x4)->SIMD3<Float> {
      SIMD3(a.columns.3.x,a.columns.3.y,a.columns.3.z)
    }
    for (tip,sign) in [(9,Float(1)),(13,Float(-1))] {
      guard let m=skeleton.globalMatrices(for:fitted) else {continue}
      let wrist=p(m[tip]),elbow=p(m[tip-1]),shoulder=p(m[tip-2])
      let chest=m[3]
      let local=chest.inverse*SIMD4(wrist,1)
      // A bent running arm needs room for the forearm and curled fingers
      // even when the wrist has swung ahead of the chest. Taper that extra
      // clearance with depth to avoid a snap at the front of the swing.
      let depth = abs(local.z)
      let near = 1-simd_smoothstep(Float(0.24),0.39,depth)
      let runningMargin = min(0.055,span*0.14)*run
      let walking = 1-simd_smoothstep(Float(0.19),0.24,depth)
      let correction = max(0,clearance+runningMargin-sign*local.x)
        * (walking+(near-walking)*run)*engagement
      guard correction > 0, local.y > -0.56,local.y < 0.22 else {continue}
      let target=chest*SIMD4(local.x+sign*correction,local.y,local.z,1)
      let goal=SIMD3(target.x,target.y,target.z)
      let axis=simd_normalize(goal-shoulder)
      guard simd_length_squared(axis)>0.5 else {continue}
      var pole=elbow-shoulder-axis*simd_dot(elbow-shoulder,axis)
      if simd_length_squared(pole)<0.000001 {
        pole=SIMD3(chest.columns.0.x,chest.columns.0.y,chest.columns.0.z)*sign
      }
      // Steer the elbow away from the ribs without altering bone lengths.
      let side = SIMD3(chest.columns.0.x,chest.columns.0.y,chest.columns.0.z)*sign
      pole += (side-axis*simd_dot(side,axis))*(0.065*run*near*simd_smoothstep(Float(0),0.045,correction))
      guard simd_length_squared(pole)>0.000001 else {continue}
      fitted=skeleton.fitting(fitted,tip:tip,to:goal,bendDirection:simd_normalize(pole),
        tipOrientation:simd_quatf(m[tip]).vector) ?? fitted
    }
    return fitted
  }

  private func applyLook(_ pose:Skeleton.Pose,input:Input) -> Skeleton.Pose {
    let b=input.bodyAngles, h=input.headAngles
    guard [b.x,b.y,b.z,b.w,h.x,h.y,h.z,input.neckRoll,input.ribYaw].allSatisfy(\.isFinite),
          simd_length_squared(b)+simd_length_squared(h)+abs(input.neckRoll)+abs(input.ribYaw)>0.000001 else {
      return pose
    }
    var locals=pose.locals
    func rotation(_ yaw:Float,_ pitch:Float,_ roll:Float) -> simd_quatf {
      simd_quatf(angle:max(-0.9,min(0.9,yaw)),axis:[0,1,0]) *
      simd_quatf(angle:max(-0.35,min(0.35,pitch)),axis:[1,0,0]) *
      simd_quatf(angle:max(-0.18,min(0.18,-roll)),axis:[0,0,1])
    }
    func add(_ index:Int,_ extra:simd_quatf) {
      let old=locals[index]
      if let t=Skeleton.Transform(translation:old.translation,
          rotationXYZW:simd_normalize(extra*simd_quatf(vector:old.rotationXYZW)).vector,scale:old.scale) {
        locals[index]=t
      }
    }
    add(2,rotation(0,b.y,b.x))
    add(3,rotation(input.ribYaw,0,0))
    add(4,rotation(0.55*b.z,0.45*b.w,input.neckRoll))
    add(5,rotation(h.x,h.y,h.z))
    return skeleton.pose(localTransforms:locals) ?? pose
  }

  /// Supplemental deep stance: lower the pelvis while preserving the ankle
  /// positions of the low posture through AEGIS's two-bone fit.
  private func deepSquat(_ pose:Skeleton.Pose, amount:Float) -> Skeleton.Pose {
    guard let before = skeleton.globalMatrices(for:pose) else { return pose }
    var locals = pose.locals
    let root = locals[0]
    guard let lowered = Skeleton.Transform(translation:root.translation-SIMD3(0,amount,0),
                                          rotationXYZW:root.rotationXYZW,scale:root.scale) else { return pose }
    locals[0] = lowered
    var value = skeleton.pose(localTransforms:locals) ?? pose
    for tip in footIndices {
      let p = before[tip].columns.3
      value = skeleton.fitting(value,tip:tip,to:[p.x,p.y,p.z],bendDirection:[0,0,1],
                                tipOrientation:simd_quatf(before[tip]).vector) ?? value
    }
    return value
  }

  func palette(input: Input) -> [simd_float4x4]? {
    guard let pose = pose(input:input) else { return nil }
    return skeleton.skinningMatrices(for:pose)
  }

  /// Fit both planted ankles together, preserving their captured rotations.
  /// Reject an unreachable pair rather than lowering the actor without limit.
  func doubleSupport(_ pose: Skeleton.Pose, gaps: [Float], matrices: [simd_float4x4]) -> SkeletalBody.Stance? {
    guard gaps.count == 2, gaps.allSatisfy({ (-0.045...0.015).contains($0) }),
          gaps.contains(where: { abs($0) > 0.002 }),
          matrices.count == skeleton.joints.count else { return nil }
    var contacts = [SkeletalBody.Contact]()
    for (leg, tip) in footIndices.enumerated() {
      let p = matrices[tip].columns.3
      guard let contact = SkeletalBody.Contact(landmarkID:skeleton.joints[tip].id,
        target:[p.x,p.y-gaps[leg],p.z], orientationXYZW:simd_quatf(matrices[tip]).vector,
        bendDirection:[0,0,1]) else { return nil }
      contacts.append(contact)
    }
    return stanceBody.fittingStance(pose, contacts:contacts, horizontalShiftMetres:.zero,
      reserveMetres:0, maximumDropMetres:0.015, positionToleranceMetres:0.002, angleToleranceRadians:0.01)
  }

  // The fitted clips alternate strikes half a cycle apart. Recover the two
  // contact patches from each retargeted shoe, in distance-from-strike space.
  // No mutable foot history survives a reset, camera pass or actor replacement.
  private func plantTargets(_ name: String, gait: Float) -> simd_float4x4? {
    guard let clip = clips[name] else { return nil }
    var targets = matrix_identity_float4x4
    for leg in 0..<2 {
      for end in 0..<2 {
        let t: Float = end == 0 ? 0.19 : (gait == 0 ? 0.48 : 0.34)
        let phase = t + Float(leg)*0.5
        guard let pose = clip.sample(at:Double(phase)*clip.durationSeconds,wrap:.loop),
              let palette = skeleton.skinningMatrices(for:pose) else { return nil }
        let i = leg*2+end
        targets[i] = shoeContacts(palette,model:matrix_identity_float4x4)[i]
        targets[i].z += t*cycleDistance(gait:gait)
      }
    }
    return targets
  }

  private func transferWeight(_ pose: Skeleton.Pose, input: Input,
                              matrices: [simd_float4x4], gapAt: (Int,SIMD2<Float>) -> Float) -> SkeletalBody.Stance? {
    guard anchors.count == 3 else { return nil }
    let gait = min(2,max(0,input.gait))
    let run = min(1,gait)
    let distance = cycleDistance(gait:gait)
    let phase = input.cycle-floor(input.cycle)
    let lower = gait < 1 ? 0 : 1
    let blend = gait-Float(lower)
    let release: Float = 0.55-0.15*run-0.025*max(0,gait-1)
    let load = sin(2*Float.pi*(phase+0.045*run))
    let lateral = (0.022-0.012*run)*load
    var contacts = [SkeletalBody.Contact]()
    for leg in 0..<2 {
      let tip = footIndices[leg]
      let ankle = matrices[tip]
      let p = ankle.columns.3
      let relative = phase-Float(leg)*0.5
      let t = relative-floor(relative+0.06)
      let strike = simd_smoothstep(Float(-0.055),0.065,t)
      let roll = simd_smoothstep(Float(0.35)-0.17*run,0.50-0.20*run,t)
      let push = simd_smoothstep(release-0.04,release+0.055,t)
      let hold = strike*(1-push)
      func correction(_ end: Int) -> SIMD2<Float> {
        let i = leg*2+end
        let a = anchors[lower][i], b = anchors[lower+1][i]
        let target = a+(b-a)*blend
        let point = solePoint(leg,end,matrices)
        return [target.x-point.x,target.z-t*distance-point.z]
      }
      let heel = correction(0), toe = correction(1)
      var offset = (heel+(toe-heel)*roll)*hold
      offset *= min(1,0.075/max(0.0001,simd_length(offset)))
      // Clear the road during recovery and leave captured flight intact.
      // Fade the recovery arc to zero before wrapping around the next strike.
      let swing = simd_smoothstep(release,release+0.13,t)*(1-simd_smoothstep(Float(0.82),0.94,t))
      let clearance = (0.046+0.024*run)*swing
      let gap = gapAt(leg,offset)
      guard abs(gap)<0.55 else { return nil }
      let settle = (1-simd_smoothstep(Float(0.04),0.105,gap))*hold
      let lift = max(clearance-gap,-gap*settle)
      guard abs(lift)<0.16, let contact = SkeletalBody.Contact(landmarkID:skeleton.joints[tip].id,
          target:[p.x+offset.x,p.y+lift,p.z+offset.y],orientationXYZW:simd_quatf(ankle).vector,
          bendDirection:[0,0,1]) else { return nil }
      contacts.append(contact)
    }
    return stanceBody.fittingStance(pose,contacts:contacts,horizontalShiftMetres:[lateral,0],
      reserveMetres:0,maximumDropMetres:0.075,positionToleranceMetres:0.002,angleToleranceRadians:0.01)
  }

  private func solePoint(_ leg:Int,_ end:Int,_ matrices:[simd_float4x4]) -> SIMD4<Float> {
    let ankle = footIndices[leg]
    let joint = end == 0 ? ankle : toeIndices[leg]
    let bind = skeleton.inverseBindMatrices[ankle].inverse.columns.3 + SIMD4(soles[leg][end],0)
    return matrices[joint] * (skeleton.inverseBindMatrices[joint]*bind)
  }

  private func groundFitted(_ source: Skeleton.Pose, input: Input,
                            onDoubleSupport: ((SkeletalBody.Stance) -> Void)?) -> Skeleton.Pose {
    // The current fitted shoe is predicted in actor space. Hold a stance
    // against the actual local floor, not a single y=0 flat plane.
    func footGap(_ leg:Int, _ matrices:[simd_float4x4], offset: SIMD2<Float> = .zero) -> Float {
      var gaps:[Float] = []
      for end in 0..<2 {
        let local = solePoint(leg,end,matrices) + SIMD4(offset.x,0,offset.y,0)
        let world = input.model.map { $0 * local } ?? local
        let nominal = input.model?.columns.3.y ?? 0
        let height = input.model == nil ? 0 : QuarterSession.floor(at:[world.x,world.z])
        let floorHeight = abs(height-nominal) < 0.32 ? height : nominal
        gaps.append(world.y-floorHeight)
      }
      return gaps.min() ?? 0
    }
    guard let first = skeleton.globalMatrices(for:source) else { return source }
    let action = max(input.crouch,input.squat,input.seat,abs(input.jump),input.gesture,input.turn)
    let weight = simd_smoothstep(Float(0.30),0.92,input.weight)*(1-simd_smoothstep(Float(0),0.45,action))
    if weight > 0, input.jump == 0, input.seat == 0,
       let stance = transferWeight(source,input:input,matrices:first,gapAt:{footGap($0,first,offset:$1)}) {
      if weight >= 1 {
        if let report = onDoubleSupport, let fitted = skeleton.globalMatrices(for:stance.pose),
           abs(footGap(0,fitted)) <= 0.015, abs(footGap(1,fitted)) <= 0.015 {
          report(stance)
        }
        return stance.pose
      }
      let base = verticalFit(source,input:input,first:first,footGap:{footGap($0,$1)},onDoubleSupport:nil)
      return skeleton.blendedPose(from:base,to:stance.pose,weight:weight) ?? base
    }
    return verticalFit(source,input:input,first:first,footGap:{footGap($0,$1)},onDoubleSupport:onDoubleSupport)
  }

  private func verticalFit(_ source: Skeleton.Pose,input: Input,first:[simd_float4x4],
                           footGap:(Int,[simd_float4x4])->Float,
                           onDoubleSupport: ((SkeletalBody.Stance) -> Void)?) -> Skeleton.Pose {
    var pose = source
    let gaps = (0..<2).map { footGap($0,first) }
    // Flight in run/sprint and leg recovery must remain airborne; correct only
    // contact or penetration. At idle/slow walk at least one foot supports.
    let minimum = gaps.min() ?? 0
    let slow = input.gait < 0.55 || input.weight < 0.55
    if input.gait < 0.55, input.jump == 0, input.seat == 0,
       let stance = doubleSupport(source, gaps:gaps, matrices:first) {
      onDoubleSupport?(stance)
      return stance.pose
    }
    if slow && minimum > 0.015 && minimum < 0.18 {
      var locals = pose.locals
      let root = locals[0]
      if let lower = Skeleton.Transform(translation:root.translation-SIMD3(0,minimum,0),
                                        rotationXYZW:root.rotationXYZW,scale:root.scale) {
        locals[0] = lower
        pose = skeleton.pose(localTransforms:locals) ?? pose
      }
    }
    for leg in 0..<2 {
      guard let matrices = skeleton.globalMatrices(for:pose) else { continue }
      let gap = footGap(leg,matrices)
      // Do not pull a naturally swinging foot toward a distant floor.
      guard gap < 0.045, abs(gap) <= 0.24 else { continue }
      let tip = footIndices[leg]
      let p = matrices[tip].columns.3
      let amount = max(-0.18,min(0.18,-gap))
      guard abs(amount) > 0.002 else { continue }
      let orientation = simd_quatf(matrices[tip]).vector
      if let fitted = skeleton.fitting(pose,tip:tip,to:[p.x,p.y+amount,p.z],
        bendDirection:[0,0,1],tipOrientation:orientation) { pose = fitted }
    }
    return pose
  }
}
