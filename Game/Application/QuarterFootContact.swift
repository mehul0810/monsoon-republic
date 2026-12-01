import AegisCore
import Darwin
import Foundation
import simd

/// The three corrective transforms for each leg, in the character's posed space.
struct QuarterFootFit {
  private static let identity = matrix_identity_float4x4
  var leftThigh = identity, leftShin = identity, leftShoe = identity
  var rightThigh = identity, rightShin = identity, rightShoe = identity
  var enabled = SIMD4<Float>.zero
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
    return samples[base + 2 * index + leg].blended(
      with: samples[base + 2 * ((index + 1) % 12) + leg], weight: phase - Float(index))
  }

  func stance(_ leg: Int, _ session: QuarterSession) -> Leg {
    let breath = session.time / 3.4
    let cycle = session.gait / (2 * .pi)
    let pace = session.gaitBlend
    let from = pace <= 1 ? 1 : 10
    let to = pace <= 1 ? 10 : 2
    let fraction = pace <= 1 ? pace : pace - 1
    var moving = sample(leg, from, cycle)
    if fraction > 0 { moving = moving.blended(with: sample(leg, to, cycle), weight: fraction) }
    var result = sample(leg, 0, breath).blended(with: moving, weight: session.stride)
    if session.crouch > 0 {
      let crouching = sample(leg, 3, breath).blended(
        with: sample(leg, 4, cycle), weight: session.stride)
      result = result.blended(with: crouching, weight: session.crouch)
    }
    if session.squat > 0 { result = result.blended(with: sample(leg, 7, breath), weight: session.squat) }
    if session.legPosePhase < 0 {
      result = result.blended(with: sample(leg, 11, 0), weight: -session.legPosePhase)
    }
    return result
  }

  /// Fit the visual legs to the authored pavement. Collision and input remain in simulation.
  func solve(_ session: QuarterSession, model: simd_float4x4, floorHeight: Float)
    -> (fit: QuarterFootFit, hipOffset: Float)
  {
    let position = session.scene.player.position
    // The two curb bands are the only variable ground height in the current route.
    guard abs(abs(position.x) - 8.5) < 1.90, session.jumpHeight == 0, session.transfer == nil,
          !session.scene.driving, session.teaReach == 0 else { return (QuarterFootFit(), 0) }
    let left = stance(0, session)
    let right = stance(1, session)
    func height(_ local: V3) -> Float {
      let world = model * V4(local, 1)
      return QuarterSession.floor(at: [world.x, world.z])
    }
    let lh = height(left.heel), lt = height(left.toe)
    let rh = height(right.heel), rt = height(right.toe)
    let minimum = min(lh, lt, rh, rt, floorHeight)
    let maximum = max(lh, lt, rh, rt, floorHeight)
    guard maximum - minimum > 0.003 else { return (QuarterFootFit(), 0) }
    let hipOffset = min(0, min(max(lh, lt), max(rh, rt)) - floorHeight)
    let rootHeight = floorHeight + hipOffset
    let l = correction(left, heelHeight: lh - rootHeight, toeHeight: lt - rootHeight)
    let r = correction(right, heelHeight: rh - rootHeight, toeHeight: rt - rootHeight)
    return (QuarterFootFit(
      leftThigh: l.0, leftShin: l.1, leftShoe: l.2,
      rightThigh: r.0, rightShin: r.1, rightShoe: r.2, enabled: [1, 0, 0, 0]), hipOffset)
  }

  private func correction(_ base: Leg, heelHeight: Float, toeHeight: Float)
    -> (simd_float4x4, simd_float4x4, simd_float4x4)
  {
    let identity = matrix_identity_float4x4
    guard max(abs(heelHeight), abs(toeHeight)) > 0.003 else { return (identity, identity, identity) }
    let length = max(0.10, simd_length(SIMD2(base.toe.x - base.heel.x, base.toe.z - base.heel.z)))
    // Let ankles follow shallow slopes without twisting the boot onto a steep curb face.
    let pitch = max(-0.28, min(0.28, -atan2(toeHeight - heelHeight, length)))
    let shoe = simd_quatf(angle: pitch, axis: [1, 0, 0])
    let heel = base.ankle + shoe.act(base.heel - base.ankle)
    let toe = base.ankle + shoe.act(base.toe - base.ankle)
    let lift = max(heelHeight - heel.y, toeHeight - toe.y) + min(base.heel.y, base.toe.y)
    guard let solved = TwoBoneReach.solve(
      root: base.hip, joint: base.knee, tip: base.ankle,
      target: base.ankle + V3(0, lift, 0), bendDirection: [0, 0, 1])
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
