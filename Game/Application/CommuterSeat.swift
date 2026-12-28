import AegisCore
import simd

/// Match the pelvis to the same cabin socket used for player entry. Fit
/// each wrist to the turned wheel with the real lengths of the seated rig.
struct CommuterSeat {
  let pose: Skeleton.Pose
  let pelvis: V3

  init?(_ motion: RegionalSkeletalMotion, steering: Float, look: RegionalSkeletalMotion.Input = .init()) {
    let rig = motion.skeleton
    var input = look
    input.seat = 1
    guard steering.isFinite, rig.joints.count == 52,
          var seated = motion.steeringPose(input),
          let m = rig.globalMatrices(for:seated) else { return nil }
    func point(_ v: V4) -> V3 { [v.x,v.y,v.z] }
    let hip = point(m[1].columns.3)
    let steer = DriverSteeringPose(frontWheelAngle:steering).transform
    let cabin = V3(-1,1,-1)
    for (wrist,sign) in [(9,Float(1)),(13,Float(-1))] {
      let middle = wrist == 9 ? 28 : 43
      let aim = DriverSteeringPose.center + V3(-sign * 0.1735,0,0)
      let hub = point(steer * V4(aim,1))
      let target = hip + (hub-DriverEntry.seat)*cabin
      let before = point(m[middle].columns.3 - m[wrist].columns.3)
      let hand = simd_normalize(V3(-0.24*sign,0.14,1))
      let palm = simd_quatf(from:simd_normalize(before),to:hand)
      let wristGoal = target - palm.act(before)
      let pole = simd_normalize(V3(0.36*sign,-1,-0.35))
      let orientation = (palm*simd_quatf(m[wrist])).vector
      guard let result = rig.fitting(seated,tip:wrist,to:wristGoal,bendDirection:pole,
                                      tipOrientation:orientation) else { return nil }
      seated = result
    }
    self.pelvis = hip
    self.pose = seated
  }
}
