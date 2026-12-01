import AegisCore
import Darwin
import Foundation
import MonsoonWorld
import simd

/// The three corrective transforms for each leg, in the character's posed space.
struct QuarterFootFit {
  private static let identity = matrix_identity_float4x4
  var leftThigh = identity, leftShin = identity, leftShoe = identity
  var rightThigh = identity, rightShin = identity, rightShoe = identity
  var enabled = SIMD4<Float>.zero
}

func readExactPoseBytes(from url: URL, expected: Int) throws -> Data? {
  let descriptor = url.path.withCString { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
  guard descriptor >= 0 else { return nil }
  let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  defer { try? file.close() }
  var info = stat()
  guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
        info.st_size == expected else { return nil }
  var data = Data()
  data.reserveCapacity(expected)
  while data.count <= expected {
    guard let part = try file.read(upToCount: expected + 1 - data.count), !part.isEmpty else { break }
    data.append(part)
  }
  return data.count == expected ? data : nil
}

struct QuarterFootContact {
  struct Leg {
    let hip: V3
    let knee: V3
    let ankle: V3
    let heel: V3
    let toe: V3

    func blended(with next: Leg, weight: Float) -> Leg {
      let t = V3(repeating: weight)
      return Leg(
        hip: simd_mix(hip, next.hip, t), knee: simd_mix(knee, next.knee, t),
        ankle: simd_mix(ankle, next.ankle, t), heel: simd_mix(heel, next.heel, t),
        toe: simd_mix(toe, next.toe, t))
    }
  }

  let weights: Data
  private let samples: [Leg]

  static func read(from url: URL, vertices: Int, hasSamples: Bool) throws -> Self? {
    guard (1...4096).contains(vertices) else { return nil }
    let expected = 16 + (hasSamples ? 12 * 12 * 60 : 0) + vertices * 8
    guard let data = try readExactPoseBytes(from: url, expected: expected) else { return nil }
    return Self(data: data, vertices: vertices, hasSamples: hasSamples)
  }

  init?(data: Data, vertices: Int, hasSamples: Bool) {
    let frames = hasSamples ? 12 * 12 : 0
    let weightStart = 16 + frames * 60
    guard (1...4096).contains(vertices), data.count == weightStart + vertices * 8,
          data.prefix(4) == Data("KFC1".utf8) else { return nil }
    let samples = data.withUnsafeBytes { bytes -> [Leg]? in
      guard bytes.loadUnaligned(fromByteOffset: 4, as: UInt32.self) == vertices,
            bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self) == frames,
            bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self) == 8 else { return nil }
      for i in stride(from: weightStart, to: bytes.count, by: 8) {
        guard bytes[i..<(i + 6)].reduce(0, { $0 + Int($1) }) <= 255,
              bytes[i + 6] == 0, bytes[i + 7] == 0 else { return nil }
      }
      return (0..<(frames * 2)).map { index in
        func point(_ corner: Int) -> V3 {
          let start = 16 + index * 30 + corner * 6
          return V3(
            Float(bytes.loadUnaligned(fromByteOffset: start, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: start + 2, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: start + 4, as: Int16.self))) / 1000
        }
        return Leg(hip: point(0), knee: point(1), ankle: point(2), heel: point(3), toe: point(4))
      }
    }
    guard let samples else { return nil }
    self.samples = samples
    weights = data.suffix(vertices * 8)
  }

  private func sample(_ leg: Int, _ clip: Int, _ cycle: Float) -> Leg {
    let phase = (cycle - floor(cycle)) * 12
    let index = min(11, Int(phase))
    let base = 24 * clip
    func key(_ delta: Int) -> Leg { samples[base + 2 * ((index + delta + 12) % 12) + leg] }
    let fraction = phase - Float(index)
    let start = key(0), end = key(1)
    guard QuarterGaitSample.curved(clip) else {
      return start.blended(with: end, weight: fraction)
    }
    // The Metal skin pass samples the same bounded curve between gait keys.
    let previous = key(-1), next = key(2)
    func point(_ p: V3, _ a: V3, _ b: V3, _ n: V3) -> V3 {
      MonotoneCubic.sample(previous: p, start: a, end: b, next: n, progress: fraction) ?? a
    }
    return Leg(hip: point(previous.hip, start.hip, end.hip, next.hip),
               knee: point(previous.knee, start.knee, end.knee, next.knee),
               ankle: point(previous.ankle, start.ankle, end.ankle, next.ankle),
               heel: point(previous.heel, start.heel, end.heel, next.heel),
               toe: point(previous.toe, start.toe, end.toe, next.toe))
  }

  func stance(_ leg: Int, _ session: QuarterSession) -> Leg {
    var result = stance(leg, QuarterGaitSample(session))
    if session.squat > 0 { result = result.blended(with: sample(leg, 7, session.time / 3.4), weight: session.squat) }
    if session.legPosePhase < 0 {
      result = result.blended(with: sample(leg, 11, 0), weight: -session.legPosePhase)
    }
    return result
  }

  private func stance(_ leg: Int, _ gait: QuarterGaitSample) -> Leg {
    gait.locomotion({ sample(leg, $0, $1) }, blend: { $0.blended(with: $1, weight: $2) })
  }

  private struct Turn {
    var offset = V3.zero
    var yaw: Float = 0

    func sole(_ point: V3, about ankle: V3) -> V3 {
      ankle + offset + simd_quatf(angle: yaw, axis: [0, 1, 0]).act(point - ankle)
    }
  }

  private func turn(_ leg: Int, base: Leg, plant: QuarterFootPlant?, weight: Float,
                    root: Pose, gait: QuarterGaitSample) -> Turn {
    guard let plant, weight > 0.001 else { return Turn() }
    let strike = stance(leg, plant.gait)
    let heelToToe = min(1, max(0, (plant.lastPhase / gait.support - 0.25) / 0.20))
    let mix = V3(repeating: heelToToe)
    let reference = simd_mix(strike.heel, strike.toe, mix)
    let pivot = simd_mix(base.heel, base.toe, mix)
    let atStrike = plant.root.forward
    let forward = root.forward
    let across = SIMD2(forward.y, -forward.x)
    let goal = plant.root.position - root.position + atStrike * reference.z
      + SIMD2(atStrike.y, -atStrike.x) * reference.x
    let angle = (root.heading - plant.root.heading).remainder(dividingBy: 2 * .pi)
    var result = Turn()
    result.yaw = max(-0.42, min(0.42, angle)) * weight
    let rotated = result.sole(pivot, about: base.ankle)
    var shift = SIMD2(simd_dot(goal, across) - rotated.x, simd_dot(goal, forward) - rotated.z)
    shift *= weight * min(1, 0.15 / max(0.0001, simd_length(shift)))
    // Let a boot release on a tight reversal before it crosses under the other leg.
    let side: Float = base.ankle.x >= 0 ? 1 : -1
    shift.x = side * max(0.055, side * (base.ankle.x + shift.x)) - base.ankle.x
    result.offset = [shift.x, 0, shift.y]
    return result
  }

  /// Fit both legs to their ground contacts. Collision and input remain in simulation.
  func solve(_ session: QuarterSession, model: simd_float4x4, floorHeight: Float)
    -> (fit: QuarterFootFit, hipOffset: Float)
  {
    let root = session.scene.player
    guard session.jumpHeight == 0, session.transfer == nil, !session.scene.driving,
          session.teaReach == 0 else { return (QuarterFootFit(), 0) }
    let gait = QuarterGaitSample(session)
    let leftWeight = session.leftPlant?.weight(at: root, gait: gait) ?? 0
    let rightWeight = session.rightPlant?.weight(at: root, gait: gait) ?? 0
    let turning = max(leftWeight, rightWeight) > 0.001
    let nearCurb = abs(abs(root.position.x) - 8.5) < 1.90
    // The city interior is flat except at these curb bands. Probe both sides
    // of its boundary as well as regional road and terrain surfaces.
    let regional = !CityPlan.bounds.contains(root.position, margin: -1)
    guard nearCurb || regional || turning else { return (QuarterFootFit(), 0) }
    let left = stance(0, session)
    let right = stance(1, session)
    let leftTurn = turn(0, base: left, plant: session.leftPlant, weight: leftWeight, root: root, gait: gait)
    let rightTurn = turn(1, base: right, plant: session.rightPlant, weight: rightWeight, root: root, gait: gait)
    func height(_ local: V3) -> Float {
      guard nearCurb || regional else { return floorHeight }
      let world = model * V4(local, 1)
      let sample = QuarterSession.floor(at: [world.x, world.z])
      // A nearby bridge edge can expose water many metres below the deck.
      // Treat discontinuities larger than a step as unsupported, not as an
      // instruction to pull the whole character toward that lower surface.
      return abs(sample - floorHeight) <= 0.32 ? sample : floorHeight
    }
    let leftHeel = height(leftTurn.sole(left.heel, about: left.ankle))
    let leftToe = height(leftTurn.sole(left.toe, about: left.ankle))
    let rightHeel = height(rightTurn.sole(right.heel, about: right.ankle))
    let rightToe = height(rightTurn.sole(right.toe, about: right.ankle))
    let high = max(leftHeel, leftToe, rightHeel, rightToe, floorHeight)
    let low = min(leftHeel, leftToe, rightHeel, rightToe, floorHeight)
    guard high - low > 0.003 || turning else { return (QuarterFootFit(), 0) }
    let hipOffset = max(-0.32, min(0, min(max(leftHeel, leftToe), max(rightHeel, rightToe)) - floorHeight))
    let rootHeight = floorHeight + hipOffset
    let l = correction(left, turn: leftTurn, heelHeight: leftHeel - rootHeight, toeHeight: leftToe - rootHeight)
    let r = correction(right, turn: rightTurn, heelHeight: rightHeel - rootHeight, toeHeight: rightToe - rootHeight)
    return (QuarterFootFit(
      leftThigh: l.0, leftShin: l.1, leftShoe: l.2,
      rightThigh: r.0, rightShin: r.1, rightShoe: r.2, enabled: [1, 0, 0, 0]), hipOffset)
  }

  private func correction(_ base: Leg, turn: Turn, heelHeight: Float, toeHeight: Float)
    -> (simd_float4x4, simd_float4x4, simd_float4x4)
  {
    let identity = matrix_identity_float4x4
    let onSlope = max(abs(heelHeight), abs(toeHeight)) > 0.003
    guard onSlope || turn.offset != .zero || turn.yaw != 0 else { return (identity, identity, identity) }
    let length = max(0.10, simd_length(SIMD2(base.toe.x - base.heel.x, base.toe.z - base.heel.z)))
    // Let ankles follow shallow slopes without twisting the boot onto a steep curb face.
    let pitch = max(-0.28, min(0.28, -atan2(toeHeight - heelHeight, length)))
    let shoe = simd_quatf(angle: turn.yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
    let heel = base.ankle + shoe.act(base.heel - base.ankle)
    let toe = base.ankle + shoe.act(base.toe - base.ankle)
    let lift = max(heelHeight - heel.y, toeHeight - toe.y) + min(base.heel.y, base.toe.y)
    let axis = simd_normalize(base.ankle - base.hip)
    let thigh = base.knee - base.hip
    let kneePlane = thigh - axis * simd_dot(thigh, axis)
    guard let solved = TwoBoneReach.solve(
      root: base.hip, joint: base.knee, tip: base.ankle,
      target: base.ankle + turn.offset + V3(0, lift, 0), bendDirection: onSlope ? [0, 0, 1] : kneePlane)
    else { return (identity, identity, identity) }
    func delta(_ rotation: simd_quatf, from: V3, to: V3) -> simd_float4x4 {
      var matrix = simd_float4x4(rotation)
      matrix.columns.3 = V4(to - rotation.act(from), 1)
      return matrix
    }
    let upper = simd_quatf(from: simd_normalize(base.knee - base.hip),
                           to: simd_normalize(solved.joint - base.hip))
    let lower = simd_quatf(from: simd_normalize(base.ankle - base.knee),
                           to: simd_normalize(solved.tip - solved.joint))
    return (delta(upper, from: base.hip, to: base.hip),
            delta(lower, from: base.knee, to: solved.joint),
            delta(shoe, from: base.ankle, to: solved.tip))
  }
}
