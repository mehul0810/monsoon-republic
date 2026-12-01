import AegisCore
import Foundation
import simd

/// Model-space lateral and forward lean, followed by neck yaw and pitch in radians.
struct QuarterUpperBody {
  private(set) var angles = V4.zero

  mutating func advance(_ dt: Float, acceleration: SIMD2<Float>, facing: Float,
                        viewYaw: Float, viewPitch: Float, reaching: Bool) {
    let forward = Pose(position: .zero, heading: facing).forward
    let lateral = SIMD2(forward.y, -forward.x)
    // When looking directly behind, return toward neutral instead of flipping
    // the head from one shoulder to the other at the ±π seam.
    let target = reaching ? V4.zero : V4(
      max(-0.075, min(0.075, simd_dot(acceleration, lateral) * 0.009)),
      max(-0.09, min(0.09, simd_dot(acceleration, forward) * 0.008)),
      0.64 * sin(facing - viewYaw),
      max(-0.26, min(0.32, (viewPitch - 0.21) * 0.70)))
    let rate = V4(8, 8, 7, 6)
    angles += (target - angles) * simd_min(V4(repeating: 1), rate * dt)
  }
}

/// Two original rig landmarks per baked key. Their positions follow the same
/// moving pose as the clothes, head and hair, including crouch and landing.
struct QuarterLookRig {
  struct Pivots {
    let waist, neck: V3
    func blend(_ other: Self, _ amount: Float) -> Self {
      let t = V3(repeating: amount)
      return Self(waist: simd_mix(waist, other.waist, t), neck: simd_mix(neck, other.neck, t))
    }
  }
  private let keys: [Pivots]
  static let byteCount = 16 + 144 * 2 * 6

  init?(data: Data) {
    guard data.count == Self.byteCount, data.prefix(4) == Data("KLA1".utf8) else { return nil }
    let decoded = data.withUnsafeBytes { bytes -> [Pivots]? in
      func field(_ at: Int) -> UInt32 { bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self) }
      guard field(4) == 144, field(8) == 2, field(12) == 6 else { return nil }
      func point(_ at: Int) -> V3 {
        func component(_ i: Int) -> Float {
          Float(bytes.loadUnaligned(fromByteOffset: at + i * 2, as: Int16.self)) * 0.001
        }
        return [component(0), component(1), component(2)]
      }
      return (0..<144).map {
        let at = 16 + $0 * 12
        return Pivots(waist: point(at), neck: point(at + 6))
      }
    }
    guard let decoded, decoded.allSatisfy({
      simd_length($0.waist) < 4 && simd_length($0.neck) < 4
        && (0.12...0.8).contains($0.neck.y - $0.waist.y)
    }) else { return nil }
    keys = decoded
  }

  func pivots(_ s: QuarterSession) -> Pivots {
    let gait = QuarterGaitSample(s)
    func sample(_ clip: Int, _ cycle: Float) -> Pivots {
      let phase = (cycle - floor(cycle)) * 12
      let k = min(11, Int(phase)), t = phase - Float(k)
      func key(_ delta: Int) -> Pivots { keys[12 * clip + (k + 12 + delta) % 12] }
      let a = key(0), b = key(1)
      guard QuarterGaitSample.curved(clip) else { return a.blend(b, t) }
      let p = key(-1), n = key(2)
      func arc(_ p: V3, _ a: V3, _ b: V3, _ n: V3) -> V3 {
        MonotoneCubic.sample(previous: p, start: a, end: b, next: n, progress: t) ?? a
      }
      return Pivots(waist: arc(p.waist, a.waist, b.waist, n.waist),
                    neck: arc(p.neck, a.neck, b.neck, n.neck))
    }
    var result = gait.locomotion(sample, blend: { $0.blend($1, $2) })
    if s.squat > 0 { result = result.blend(sample(7, gait.breath), s.squat) }
    let air = s.legPosePhase
    if air > 0 {
      let weight = simd_smoothstep(0, 0.14, air) * (1 - simd_smoothstep(0.85, 1, air))
      result = result.blend(sample(8, air * (11 / 12)), weight)
    } else if air < 0 { result = result.blend(sample(11, 0), -air) }
    if s.teaReach > 0 { result = result.blend(sample(6, gait.breath), s.teaReach) }
    return result
  }
}
