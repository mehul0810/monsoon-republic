import AegisCore
import Foundation
import simd

struct QuarterUpperBody {
  private var lean = DampedResponse3()
  // X is yaw, Y is pitch and Z is roll, in model space.
  private var cervical = DampedResponse3()
  private var gaze = DampedResponse3()
  private var thoracic = DampedResponse3()
  var angles: V4 { V4(lean.value.x, lean.value.y, cervical.value.x, cervical.value.y) }
  var neckRoll: Float { cervical.value.z }
  var ribYaw: Float { thoracic.value.x }
  var headAngles: V3 { gaze.value }

  mutating func advance(_ dt: Float, acceleration: SIMD2<Float>, facing: Float,
                        turnRate: Float, stride: Float, viewYaw: Float, viewPitch: Float,
                        reaching: Bool, speaker: SIMD2<Float>? = nil,
                        travelDirection: SIMD2<Float>? = nil) {
    let forward = Pose(position: .zero, heading: facing).forward
    let lateral = simd_dot(acceleration, SIMD2(forward.y, -forward.x))
    let longitudinal = simd_dot(acceleration, forward)
    let leanTarget = SIMD2(max(-0.075, min(0.075, lateral * 0.009)),
                           max(-0.09, min(0.09, longitudinal * 0.008)))
    // Carry torso velocity through a braking or turning impulse. Use the
    // same bounded target as before, independent of simulation step size.
    lean.advance(toward: reaching ? .zero : V3(leanTarget,0), angularFrequency:16, seconds:dt)

    // Looking behind returns smoothly through neutral at the camera's ±π seam.
    // Small glances retain their sensitivity. A full side look recruits more
    // neck rotation while the slower rib cage follows a sustained turn.
    let sideLook: Float
    if let path = travelDirection {
      let side = simd_dot(path, SIMD2(forward.y, -forward.x))
      if simd_dot(path, forward) < 0 {
        // Keep looking into a U-turn until the route comes alongside. At the
        // antipode use the side the movement controller has started turning.
        let turn = abs(side) > 0.001 ? side : -turnRate
        sideLook = turn == 0 ? 0 : copysign(1, turn)
      } else { sideLook = side }
    } else { sideLook = sin(facing - viewYaw) }
    let lookYaw = sideLook * (0.64 + 0.21 * sideLook * sideLook)
    let yaw = max(-0.85, min(0.85, (speaker?.x ?? lookYaw) - 0.032 * turnRate * stride))
    let pitch = max(-0.26, min(0.32, speaker?.y ?? ((viewPitch - 0.21) * 0.70)))
    let sideLoad = max(-1, min(1, lateral / 15))
    let forwardLoad = max(-1, min(1, longitudinal / 15))
    // Let the neck tip into an established side look. Small glances stay
    // nearly level and a change of target does not instantly flip the bend.
    let neckYaw = cervical.value.x
    let sideBend = 0.125 * neckYaw * abs(neckYaw)
    cervical.advance(toward: reaching ? .zero : V3(yaw, pitch, sideBend - 0.055 * sideLoad),
                     angularFrequency: 13, seconds: dt)
    thoracic.advance(toward: reaching ? .zero : V3(0.23 * cervical.value.x, 0, 0),
                     angularFrequency: 8, seconds: dt)
    // The skull partly levels the eyes against the neck's actual tilt. Keep
    // some banking from a change in walking direction.
    let headRoll = -0.4 * cervical.value.z - 0.047 * sideLoad
    gaze.advance(toward: reaching ? .zero : V3(0.45 * yaw, 0.55 * pitch - 0.035 * forwardLoad, headRoll),
                 angularFrequency: 25, seconds: dt)
  }
}

/// Most face and groom vertices are fully attached to the skull. Their two
/// joint rotations compose into one rigid transform shared by every render pass.
struct QuarterSkullTransform {
  let rotation: V4
  let origin: V3

  init(angles: V4, headAngles: V4, neck: V3, head: V3) {
    func rotation(_ yaw: Float, _ pitch: Float, _ roll: Float) -> simd_quatf {
      simd_quatf(angle: -roll, axis: [0, 0, 1])
        * simd_quatf(angle: yaw, axis: [0, 1, 0])
        * simd_quatf(angle: pitch, axis: [1, 0, 0])
    }
    let lower = rotation(0.55 * angles.z, 0.45 * angles.w, headAngles.w)
    self.rotation = (lower * rotation(headAngles.x, headAngles.y, headAngles.z)).vector
    origin = neck + lower.act(head - neck)
  }
}

/// Landmarks share the pose stream's clip, interpolation and blend order.
struct QuarterLookRig {
  struct Pivots {
    let waist, neck, head: V3
    var counterTilt = V3.zero

    func blend(_ other: Self, _ amount: Float) -> Self {
      let t = V3(repeating: amount)
      return Self(waist: simd_mix(waist, other.waist, t), neck: simd_mix(neck, other.neck, t),
                  head: simd_mix(head, other.head, t), counterTilt: simd_mix(counterTilt, other.counterTilt, t))
    }
  }
  private let keys: [Pivots]
  static let byteCount = 16 + 144 * 3 * 6

  init?(data: Data) {
    guard data.count == Self.byteCount, data.prefix(4) == Data("KLA2".utf8) else { return nil }
    let decoded = data.withUnsafeBytes { bytes -> [Pivots]? in
      func field(_ at: Int) -> UInt32 { bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self) }
      guard field(4) == 144, field(8) == 3, field(12) == 6 else { return nil }
      func point(_ at: Int) -> V3 {
        func component(_ i: Int) -> Float {
          Float(bytes.loadUnaligned(fromByteOffset: at + i * 2, as: Int16.self)) * 0.001
        }
        return [component(0), component(1), component(2)]
      }
      return (0..<144).map {
        let at = 16 + $0 * 18
        return Pivots(waist: point(at), neck: point(at + 6), head: point(at + 12))
      }
    }
    guard var decoded, decoded.allSatisfy({
      simd_length($0.waist) < 4 && simd_length($0.neck) < 4
        && simd_length($0.head) < 4 && (0.04...0.19).contains($0.head.y - $0.neck.y)
        && simd_distance($0.head, $0.neck) < 0.22
        && (0.12...0.8).contains($0.neck.y - $0.waist.y)
    }) else { return nil }
    // Measure the cervical axis against each gait's own average posture. This
    // keeps some step motion in the gaze without pulling a running head upright.
    for clip in 0..<12 where QuarterGaitSample.curved(clip) {
      let range = (12 * clip)..<(12 * clip + 12)
      func tilt(_ p: Pivots) -> V3 {
        let axis = p.head - p.neck
        return V3(0, atan2(axis.z, axis.y), atan2(axis.x, axis.y))
      }
      let mean = range.reduce(V3.zero) { $0 + tilt(decoded[$1]) } / 12
      for i in range {
        decoded[i].counterTilt = (mean - tilt(decoded[i])) * V3(0, 0.50, 0.65)
      }
    }
    keys = decoded
  }

  func pivots(_ s: QuarterSession, seatedBlend: Float = 0) -> Pivots {
    // Like the pose shader, sample the seated clip at phase zero. Its
    // landmarks are relative to the seated pelvis, including on the way out.
    let seat = keys[5 * 12]
    if seatedBlend == 1 { return seat }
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
                    neck: arc(p.neck, a.neck, b.neck, n.neck),
                    head: arc(p.head, a.head, b.head, n.head),
                    counterTilt: arc(p.counterTilt, a.counterTilt, b.counterTilt, n.counterTilt))
    }
    var result = gait.locomotion(sample, blend: { $0.blend($1, $2) })
    if s.squat > 0 { result = result.blend(sample(7, gait.breath), s.squat) }
    let air = s.legPosePhase
    if air > 0 {
      let weight = simd_smoothstep(0, 0.14, air) * (1 - simd_smoothstep(0.85, 1, air))
      result = result.blend(sample(8, air * (11 / 12)), weight)
    } else if air < 0 { result = result.blend(sample(11, 0), -air) }
    if s.teaReach > 0 { result = result.blend(sample(6, gait.breath), s.teaReach) }
    return seatedBlend > 0 ? result.blend(seat, seatedBlend) : result
  }
}
