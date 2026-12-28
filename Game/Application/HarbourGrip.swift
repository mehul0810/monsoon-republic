import AegisCore
import MonsoonMissions
import simd

/// Final arm layer for the two existing, articulated harbour actors.
/// Pose the arm once and read the actual grip back after joint clamping.
/// A skipped render or additional depth pass never advances a grip clock.
struct HarbourGrip {
  enum Action {
    case flask(recipient: Bool, reach: V3?, amount: Float, blend: Float = 1)
    case haul(progress: Float, release: Float = 0)
  }
  let pose: Skeleton.Pose
  let contact: V3

  init?(_ motion: RegionalSkeletalMotion, input: RegionalSkeletalMotion.Input,
        action: Action) {
    let rig = motion.skeleton
    guard rig.joints.count == 52, let base = motion.pose(input:input) else { return nil }
    let recipient: Bool
    switch action {
    case let .flask(other,_,_,_): recipient = other
    case .haul: recipient = false
    }
    let wrist = recipient ? 13 : 9
    let side: Float = recipient ? -1 : 1
    guard let curved = motion.closing(base, wrist:wrist),
          let initial = rig.globalMatrices(for:curved) else { return nil }
    func point(_ matrix: simd_float4x4) -> V3 {
      let v = matrix.columns.3
      return [v.x,v.y,v.z]
    }
    func grip(_ matrices: [simd_float4x4]) -> V3 {
      let thumb = recipient ? 37 : 22
      let proximal = point(matrices[thumb+6])
      let fold = point(matrices[thumb+7])
      return proximal*0.42 + fold*0.33 + point(matrices[thumb])*0.25
    }
    let shoulder = point(initial[wrist-2])
    let offset = grip(initial)-point(initial[wrist])
    let span = simd_length(offset)
    guard (0.05...0.23).contains(span) else { return nil }
    let desired: V3, axis: V3, mix: Float
    switch action {
    case let .flask(_,reach,amount,blend):
      let sway = sin(input.cycle * 2 * Float.pi) * input.weight
      var rest = shoulder + V3(side*0.126,-0.505,0.138+0.046*sway)
      rest.y = max(rest.y,0.38)
      let lift = simd_clamp(amount,0,1)
      desired = rest + ((reach ?? rest)-rest)*lift
      axis = V3(-side*0.075,-0.92+0.70*lift,0.30+0.66*lift)
      mix = simd_clamp(blend,0,1)
    case let .haul(progress,release):
      let lift = simd_smoothstep(0.13,0.45,progress)
      let tug = simd_smoothstep(0.39,0.83,progress)
      desired = shoulder + V3(-0.018,-0.32+lift*0.23,0.385-0.16*tug)
      axis = V3(-0.21,-0.38,0.89)
      mix = simd_smoothstep(0,0.16,progress) * (1-simd_smoothstep(0,0.32,release))
    }
    let pole = simd_normalize(V3(side*0.54,-0.80,-0.45))
    func reach(along direction: V3) -> Skeleton.Pose? {
      let q = simd_quatf(from:offset/span,to:direction)
      let orientation = q * simd_quatf(initial[wrist])
      return rig.fitting(curved,tip:wrist,to:desired-span*direction,
                         bendDirection:pole,tipOrientation:orientation.vector)
    }
    let direction = simd_normalize(axis)
    guard var held = reach(along:direction) else { return nil }
    // Fit once more toward the actual forearm, keeping the knuckles on
    // the same handle. Leave carrying, hauling and unreachable poses alone.
    if case let .flask(_,target,amount,_) = action, target != nil, amount > 0,
       let joints = rig.globalMatrices(for:held) {
      let arm = point(joints[wrist])-point(joints[wrist-1])
      let blend = 0.68 * simd_smoothstep(Float(0.25),1,amount)
      let relaxed = simd_normalize(direction*(1-blend)+simd_normalize(arm)*blend)
      if let corrected = reach(along:relaxed), let result = rig.globalMatrices(for:corrected),
         simd_distance(grip(result),desired) < 0.001 {
        held = corrected
      }
    }
    guard let fitted = rig.blendedPose(from:base,to:held,subtreeRoot:wrist-2,weight:mix),
          let m = rig.globalMatrices(for:fitted) else { return nil }
    pose = fitted
    contact = grip(m)
  }
}

extension QuarterSession {
  /// The flask changes hands only once. Both palms briefly share the
  /// same rigid handle at distinct points on either side of its centre.
  var flaskRecipient: Bool? {
    if harbourRun.stage == .available { return nil }
    if harbourRun.stage == .delivering { return false }
    return true
  }

  func harbourGrip(recipient: Bool, model: simd_float4x4) -> HarbourGrip.Action? {
    guard let holder = flaskRecipient else { return nil }
    if !recipient {
      if harbourRun.handling != nil { return .haul(progress:harbourRun.progress) }
      if harbourRun.releaseAge < 0.32 { return .haul(progress:1,release:harbourRun.releaseAge) }
    }
    guard let swap = chaiExchange else {
      return holder == recipient ? .flask(recipient:recipient,reach:nil,amount:0) : nil
    }
    let age = time-swap.started
    let weight = swap.weight(age)
    let extending = swap.armBlend(age,recipient:recipient,holder:holder)
    guard extending > 0 || holder == recipient else { return nil }
    let f = swap.direction
    let handle = swap.grip + V3(f.x,0,f.y)*(recipient ? Float(0.040) : -0.040)
    let local = model.inverse * V4(handle,1)
    return .flask(recipient:recipient,reach:[local.x,local.y,local.z],amount:weight,blend:extending)
  }
}
