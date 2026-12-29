import AegisCore
import simd

/// Consumer-side motion controller for the regional cast. World position remains
/// authoritative; animation is advanced only by accepted travel and body turns.
/// AEGIS supplies the critically damped response and velocity/IK kernels.
/// This clock is shared by the fitted skeletal cast and the vertex-clip fallback.
struct RegionalLocomotion {
  static let walkSpeed: Float = 1.25
  static let runSpeed: Float = 2.75
  static let sprintSpeed: Float = 4.20

  struct Sample {
    var cycle, weight, turn, idlePhase, heading: Float
  }
  private var response = DampedResponse3()
  private var previous: Pose?
  // Apparent wind uses accepted world travel, never a stream-in or a teleport.
  func garmentVelocity(to point: SIMD2<Float>, seconds: Float) -> SIMD2<Float> {
    guard let previous, seconds > 0, seconds <= 0.1 else { return .zero }
    let velocity = (point - previous.position) / seconds
    return simd_length_squared(velocity) <= 36 ? velocity : .zero
  }
  private var phase: Float = 0
  private(set) var stepped = false
  private var shoe: SurfaceStep?

  mutating func contact(id: UInt64, at point: SIMD2<Float>, wetness: Float, seed: UInt32) -> SurfaceStep.Cue? {
    guard stepped else { return nil }
    stepped = false
    if shoe == nil { shoe = SurfaceStep(seed:seed) }
    return shoe?.contact(id:id, grounded:true, at:point, heading:sample.heading,
                         material:.stone, wetness:wetness, force:0.42*sample.weight,
                         footwear:.hard, action:.walk, optionalVoice:false)
  }
  private var idle: Float = 0
  private(set) var sample = Sample(cycle: 0, weight: 0, turn: 0, idlePhase: 0, heading: 0)

  /// Use a bounded phase advance for a shortened, partially blended step.
  /// A fixed gait clock at low speed makes a planted foot slide with the root.
  static func phaseAdvance(distance: Float, turnRadians: Float, cycleDistance: Float,
                           weight: Float, seconds: Float) -> Float {
    let equivalent = distance + abs(turnRadians) * 0.14
    let shortened = max(0.30, weight) * max(0.5, cycleDistance)
    return min(seconds * 2.3, equivalent / shortened)
  }

  static func gait(for speed: Float) -> Float {
    min(1, max(0, (speed - walkSpeed) / (runSpeed - walkSpeed))) +
      min(1, max(0, (speed - runSpeed) / (sprintSpeed - runSpeed)))
  }

  /// Render samples have separate identities and clocks, including residents
  /// sharing a mesh. Seed after a teleport/stream-in rather than animating a jump.
  mutating func advance(root: Pose, seconds: Float, cycleDistance: Float,
                        seedCycle: Float, idleOffset: Float, expectedWeight: Float) -> Sample {
    stepped = false
    guard seconds > 0, seconds <= 0.1, seconds.isFinite,
          cycleDistance > 0, cycleDistance.isFinite, root.heading.isFinite,
          seedCycle.isFinite, idleOffset.isFinite, expectedWeight.isFinite,
          root.position.x.isFinite, root.position.y.isFinite else { return sample }
    let old = previous
    previous = root
    let distance = old.map { simd_distance($0.position, root.position) } ?? 0
    if old == nil || distance > seconds * 6 + 0.02 {
      shoe = nil
      phase = seedCycle - floor(seedCycle)
      idle = idleOffset
      response = DampedResponse3()
      let initial = old == nil ? min(1, max(0, expectedWeight)) : 0
      if initial > 0 { response.advance(toward: [initial, 0, 0], angularFrequency: 21, seconds: 1) }
      sample = Sample(cycle: phase, weight: initial, turn: 0, idlePhase: idle, heading: root.heading)
      return sample
    }
    let angle = atan2(sin(root.heading - sample.heading), cos(root.heading - sample.heading))
    let turnRadians = min(3.8 * seconds, max(-3.8 * seconds, angle))
    let heading = (sample.heading + turnRadians).remainder(dividingBy: 2 * .pi)
    let speed = distance / seconds
    let turnTarget = min(1, abs(turnRadians) / seconds / 3.0) * (1 - min(1, speed / 0.75))
    let travelWeight = min(1, speed / 0.72)
    let weight = max(travelWeight, 0.34 * turnTarget)
    // Never use schedule pace alone: collision waits can hold the root still.
    // Allow the authored pace to soften a stride, but not to suppress a real step.
    let target = max(weight * 0.88, min(1, expectedWeight) * weight)
    response.advance(toward: [target, turnTarget, 0], angularFrequency: 21, seconds: seconds)
    let blend = min(1, max(0, response.value.x))
    shoe?.advance(seconds:seconds)
    let priorPhase = phase
    phase = (phase + Self.phaseAdvance(distance: distance, turnRadians: turnRadians,
      cycleDistance: cycleDistance, weight: blend, seconds: seconds))
      .truncatingRemainder(dividingBy: 1)
    // Half-cycle crossings on accepted travel. A turn alone can also
    // advance the animation, but cannot sound a walking contact.
    stepped = speed > 0.2 && blend > 0.35 && (phase < priorPhase || (priorPhase < 0.5 && phase >= 0.5))
    idle = (idle + seconds / 3.8).truncatingRemainder(dividingBy: 1)
    sample = Sample(cycle: phase, weight: blend < 0.005 ? 0 : blend,
                    turn: min(1, max(0, response.value.y)), idlePhase: idle, heading: heading)
    return sample
  }
}
