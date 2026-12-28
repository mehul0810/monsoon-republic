import AegisCore
import simd

/// Keep the flask hand on the handle when checking the phone en route.
/// The existing handset and screen use the opposing palm. Every pass
/// consumes the one solved pose and handset transform for this frame.
struct DeliveryHandset {
  let pose: Skeleton.Pose
  let socket: simd_float4x4

  init?(_ motion: RegionalSkeletalMotion, holding: Skeleton.Pose, weight: Float) {
    let rig = motion.skeleton
    guard rig.joints.count == 52, (0...1).contains(weight),
          let initial = rig.globalMatrices(for:holding) else { return nil }
    func position(_ m: simd_float4x4) -> V3 {
      let p = m.columns.3
      return [p.x,p.y,p.z]
    }
    // Index and little knuckles bound the palm. Orient the long edge
    // up the hand rather than assuming a fixed world-space hand normal.
    func frame(_ joints: [simd_float4x4]) -> simd_float3x3? {
      let axis = position(joints[43])-position(joints[13])
      let breadth = position(joints[40])-position(joints[49])
      let n = simd_cross(breadth,axis)
      guard simd_length_squared(n)>1e-8 else { return nil }
      let up = simd_normalize(axis), face = simd_normalize(n)
      return simd_float3x3(columns:(simd_cross(up,face),up,face))
    }
    guard let rest = frame(initial) else { return nil }
    let center = V3(-0.183,1.214,0.355)
    let facing = simd_normalize(V3(0,1.54,0.12)-center)
    let across = simd_normalize(simd_cross(V3(0,1,0),facing))
    let wanted = simd_float3x3(columns:(across,simd_cross(facing,across),facing))
    let turn = simd_quatf(wanted*rest.transpose)*simd_quatf(initial[13])
    let distance = simd_distance(position(initial[43]),position(initial[13]))*0.73
    let wrist = center - wanted.columns.1*distance - facing*0.031
    guard let lifted = rig.fitting(holding,tip:13,to:wrist,
      bendDirection:simd_normalize(V3(-0.63,-0.87,-0.2)),tipOrientation:turn.vector),
      let result = rig.blendedPose(from:holding,to:lifted,subtreeRoot:11,weight:weight),
      let m = rig.globalMatrices(for:result), let basis = frame(m) else { return nil }
    let p = position(m[13])+basis.columns.1*distance
    var offset: Float = 0.024
    // Allow the thumb to wrap the edge while keeping the glass in
    // front of the load-bearing knuckles and curled proximal links.
    for i in [40,41,43,44,46,47,49,50] {
      let delta = position(m[i])-p
      if abs(simd_dot(delta,basis.columns.0))<0.041,
         abs(simd_dot(delta,basis.columns.1))<0.081 {
        offset = max(offset,simd_dot(delta,basis.columns.2)+0.016)
      }
    }
    guard offset <= 0.075 else { return nil }
    pose = result
    socket = simd_float4x4(columns:(V4(basis.columns.0,0),V4(basis.columns.1,0),
      V4(basis.columns.2,0),V4(p+basis.columns.2*offset,1)))
  }
}
