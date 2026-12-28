import AegisCore
import MonsoonMissions
import MonsoonWorld
import simd

/// A short exchange in front of the rigger. Only the rigger takes a step.
/// The player can always walk away. No camera or input lock is involved.
struct ChaiExchange {
  let customer: SIMD2<Float>
  let player: SIMD2<Float>
  let started: Float
  let direction: SIMD2<Float>
  let step: Float
  private(set) var interrupted: Float?

  /// Movement never locks the controls or takes the flask away early.
  /// Retract from the reached pose, even if interrupted on the way in.
  mutating func interrupt(at age: Float) {
    guard interrupted == nil, age.isFinite else { return }
    interrupted = simd_clamp(age,0,Self.end)
  }

  var finishedAt: Float {
    min(Self.end,(interrupted ?? Self.end)+0.75)
  }

  private func returning(_ age: Float) -> (sample: Float, scale: Float) {
    guard let stop = interrupted, age >= stop else { return (age,1) }
    let span = max(0.001,finishedAt-stop)
    return (stop,1-simd_smoothstep(0,span,age-stop))
  }

  init?(from player: SIMD2<Float>, to idris: SIMD2<Float>, at time: Float) {
    let delta = idris-player
    let distance = simd_length(delta)
    guard (0.52...1.91).contains(distance), time.isFinite else { return nil }
    customer = idris
    self.player = player
    started = time
    direction = delta/distance
    step = max(0,distance-0.88)
  }

  func offset(at age: Float) -> Float {
    let (t,scale) = returning(age)
    let approach = simd_smoothstep(0.16,0.99,t)
    let leave = simd_smoothstep(1.40,2.31,t)
    return step * (approach-leave) * scale
  }

  var grip: V3 {
    let gap = simd_distance(player,customer)-step
    let p = player + direction*(gap*0.5) + SIMD2(direction.y,-direction.x)*0.154
    return [p.x,QuarterSession.floor(at:p)+1.16,p.y]
  }

  static let transfer: Float = 1.16
  static let end: Float = 2.32

  func weight(_ age: Float) -> Float {
    let (t,scale) = returning(age)
    return simd_smoothstep(0.46,1.02,t)*(1-simd_smoothstep(1.32,1.96,t))*scale
  }

  // A small acknowledgement starts before the transfer. Drive only
  // the face so the greeting animation cannot move either hand.
  func acknowledgement(_ age: Float, recipient: Bool) -> Float {
    let (t,scale) = returning(age)
    let delay: Float = recipient ? 0.32 : 0
    return 0.55 * simd_smoothstep(0.18+delay,0.72+delay,t)
      * (1-simd_smoothstep(Self.transfer,1.72,t)) * scale
  }

  func framing(_ age: Float) -> Float {
    let (t,scale) = returning(age)
    return simd_smoothstep(0,1.05,t)*(1-simd_smoothstep(1.34,Self.end,t))*scale
  }

  func armBlend(_ age: Float, recipient: Bool, holder: Bool) -> Float {
    if holder == recipient { return 1 }
    let (t,scale) = returning(age)
    let reach = recipient ? simd_smoothstep(0.30,0.86,t) : (1-simd_smoothstep(1.36,1.98,t))
    return reach*scale
  }
}
