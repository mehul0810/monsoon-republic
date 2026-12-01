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

  func weight(at root: Pose, gait: QuarterGaitSample) -> Float {
    // Straight travel already matches the authored stance. Ease the correction
    // in as the pelvis turns and release the ground reference during toe-off.
    let angle = abs((root.heading - self.root.heading).remainder(dividingBy: 2 * .pi))
    let turn = min(1, angle / 0.24)
    let release = min(1, max(0, (gait.support + 0.12 - lastPhase) / 0.15))
    return turn * turn * (3 - 2 * turn) * release * release * (3 - 2 * release) * gait.stride
  }
}
