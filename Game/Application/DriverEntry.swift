import AegisCore
import simd

/// The closed handle, hinge and seated pelvis use coordinates of the shipped hatch mesh.
struct DriverEntry {
  static let handle = SIMD3<Float>(0.876, 0.8062, 0.26)
  static let hinge = SIMD3<Float>(0.843, 0.78, -0.70)
  static let seat = SIMD3<Float>(0.365, 0.56, 0.20)
  // Point on Kavya's right hand in clip 9, with her chest facing the driver's door.
  static let grip = SIMD3<Float>(-0.212, 0.807, 0.327)
  let start: SIMD2<Float>
  let initialTurn: Float
  let cameraTurn: Float
  let corner: SIMD2<Float>
  let approachLength: Float
  let approachTime: Float
  var duration: Float { approachTime + 1.78 }
  static func ease(_ t: Float) -> Float {
    let s = min(1, max(0, t))
    return s * s * (3 - 2 * s)
  }
  static func swungHandle(_ angle: Float) -> SIMD3<Float> {
    let r = handle - hinge
    return hinge + [r.x * cos(angle) + r.z * sin(angle), r.y, -r.x * sin(angle) + r.z * cos(angle)]
  }
  static func stance(_ angle: Float) -> SIMD2<Float> {
    let h = swungHandle(angle)
    return [h.x + grip.z, h.z - grip.x]
  }
  init(car: Pose, outside: SIMD2<Float>, facing: Float, yaw: Float) {
    let d = outside - car.position
    let f = car.forward
    start = [simd_dot(d, [-f.y, f.x]), -simd_dot(d, f)]
    // A rear approach rounds the bumper before moving along the door.
    corner = start.x < 1.12 ? [1.42, start.y] : start
    approachLength = simd_distance(start, corner) + simd_distance(corner, Self.stance(0))
    approachTime = max(0.38, approachLength / 2)
    initialTurn = .pi + atan2(sin(car.heading - facing), cos(car.heading - facing))
    cameraTurn = atan2(sin(car.heading - yaw), cos(car.heading - yaw))
  }
  struct Frame {
    let root: SIMD3<Float>
    let turn: Float
    let walk: Float
    let cycle: Float
    let reach: Float
    let seat: Float
    let door: Float
    let chase: Float
  }
  func frame(_ progress: Float) -> Frame {
    let elapsed = min(1, max(0, progress)) * duration
    let t = elapsed - approachTime
    let step = min(approachLength, elapsed / approachTime * approachLength)
    let first = simd_distance(start, corner)
    let last = simd_distance(corner, Self.stance(0))
    let onFirst = first > 0.001 && step < first
    let from = onFirst ? start : corner
    let to = onFirst ? corner : Self.stance(0)
    let fraction = onFirst ? step / first : (step - first) / max(0.001, last)
    var feet = from + (to - from) * min(1, max(0, fraction))
    func blendAngle(_ a: Float, _ b: Float, _ u: Float) -> Float {
      a + atan2(sin(b - a), cos(b - a)) * u
    }
    let alongDoor = Self.stance(0) - corner
    let endTurn = last > 0.01 ? atan2(alongDoor.x, alongDoor.y) : -.pi / 2
    let walkTurn =
      first > 0.01
      ? blendAngle(.pi / 2, endTurn, Self.ease((step - first + 0.32) / 0.64))
      : endTurn
    let facing = blendAngle(initialTurn, walkTurn, Self.ease(elapsed / 0.35))
    var turn = blendAngle(facing, -.pi / 2, Self.ease((t + 0.25) / 0.42))
    let latch = Self.ease(t / 0.33) * (1 - Self.ease((t - 0.66) / 0.21))
    // Release the latch first. Draw the handle outward before stepping round the free door edge.
    let crack = 0.13 * Self.ease((t - 0.38) / 0.27)
    let swing = crack + 0.93 * Self.ease((t - 0.65) / 0.35)
    let door = swing * (1 - Self.ease((t - 1.48) / 0.30))
    if t >= 0 {
      feet = Self.stance(crack)
      feet += (SIMD2<Float>(1.51, 0.64) - feet) * Self.ease((t - 0.65) / 0.32)
    }
    let seat = Self.ease((t - 0.97) / 0.51)
    turn = blendAngle(turn, -.pi, seat)
    let root = SIMD3(feet.x, 0, feet.y)
    let gait = Self.ease(elapsed / 0.14) * (1 - Self.ease((t + 0.16) / 0.16))
    return Frame(
      root: root + (Self.seat - root) * seat, turn: turn,
      walk: gait * min(1, approachLength / 0.15), cycle: step / 1.53,
      reach: latch, seat: seat, door: door, chase: Self.ease((t - 0.32) / 1.30))
  }
}
