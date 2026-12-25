import AegisCore
import simd

/// Inputs shared by the authored gait sample and the pose at foot strike.
struct QuarterGaitSample {
  let breath, cycle, pace, stride, crouch: Float

  init(_ session: QuarterSession) {
    breath = session.time / 3.4
    cycle = session.gait / (2 * .pi)
    pace = session.gaitBlend
    stride = session.stride
    crouch = session.crouch
  }

  // These are the support fractions and run strike offset in bake-kavya-motion.py.
  var support: Float {
    let upright = pace <= 1 ? 0.62 - 0.17 * pace : 0.45 - 0.08 * (pace - 1)
    return upright + (0.64 - upright) * crouch
  }

  func phase(of leg: Int) -> Float {
    let runWeight = 1 - abs(pace - 1)
    let t = cycle + 0.055 * runWeight * (1 - crouch) + Float(leg) * 0.5
    return t - floor(t)
  }

  /// CPU landmarks must use the same clip and blend order as the rendered player.
  func locomotion<T>(_ sample: (Int, Float) -> T, blend: (T, T, Float) -> T) -> T {
    var result = sample(0, breath)
    if stride > 0 && crouch < 1 {
      let slow = pace <= 1, fraction = slow ? pace : pace - 1
      var moving = sample(slow ? 1 : 10, cycle)
      if fraction > 0 { moving = blend(moving, sample(slow ? 10 : 2, cycle), fraction) }
      result = blend(result, moving, stride)
    }
    if crouch > 0 {
      var low = sample(3, breath)
      if stride > 0 { low = blend(low, sample(4, cycle), stride) }
      result = blend(result, low, crouch)
    }
    return result
  }

  static func curved(_ clip: Int) -> Bool { clip == 1 || clip == 10 || clip == 2 || clip == 4 }
}

/// A support foot remembers its ground reference across simulation ticks, including
/// ticks that are never rendered. The two feet have independent strike times.
struct QuarterFootPlant {
  let root: Pose
  let gait: QuarterGaitSample
  var lastPhase: Float

  static func advance(_ previous: Self?, root: Pose, gait: QuarterGaitSample, leg: Int) -> Self? {
    let phase = gait.phase(of: leg)
    guard gait.stride > 0.025, phase < gait.support + 0.12 else { return nil }
    if var plant = previous, phase >= plant.lastPhase - 0.5 {
      plant.lastPhase = phase
      return plant
    }
    guard phase < gait.support else { return nil }
    return Self(root: root, gait: gait, lastPhase: phase)
  }

  func weight(at root: Pose, gait: QuarterGaitSample, regional: Bool = false) -> Float {
    // Straight travel already matches the authored stance. Ease the correction
    // in as the pelvis turns and release the ground reference during toe-off.
    let angle = abs((root.heading - self.root.heading).remainder(dividingBy: 2 * .pi))
    let turn = min(1, angle / 0.24)
    let release = min(1, max(0, (gait.support + 0.12 - lastPhase) / 0.15))
    let turning = turn * turn * (3 - 2 * turn)
    // The blended short first/last steps need contact correction even when
    // the pelvis has not turned. Keep full-speed straight gait on its source curve.
    let shortStep = regional ? 0.65 * max(0, 1 - gait.stride) : 0
    return max(turning, shortStep) * release * release * (3 - 2 * release) * gait.stride
  }
}
