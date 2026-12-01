import AegisAssets
import AegisCore
import Foundation
import simd

/// The private player rig uses five independently bounded, ordered mesh packs.
struct KavyaSkeletalPlayer {
  static let stems = ["kavya-photo", "kavya-photo-face", "kavya-photo-outfit",
                      "kavya-photo-shoes", "kavya-photo-groom"]
  private static let limits = SkinnedMeshPack.Limits(
    maximumBytes: 8 * 1024 * 1024, maximumJoints: 64,
    maximumKeyframes: 4096, maximumJSONTokens: 500_000)!

  struct Influence {
    let joints: SIMD4<UInt16>
    let weights: SIMD4<Float>
  }

  let skeleton: Skeleton
  let clip: SkeletalClip
  let influences: [Influence]

  static var directory: URL? {
    if let path = ProcessInfo.processInfo.environment["MONSOON_KAVYA_SKELETON"], !path.isEmpty {
      return URL(fileURLWithPath: path, isDirectory: true)
    }
    guard Bundle.main.object(forInfoDictionaryKey: "MonsoonLocalKavyaSkeleton") as? Bool == true,
          let resources = Bundle.main.resourceURL else { return nil }
    return resources.appendingPathComponent("KavyaSkeleton", isDirectory: true)
  }

  init(directory: URL, meshes: [SceneMesh]) throws {
    guard meshes.count == Self.stems.count else { throw QuarterDrawError.invalidPose }
    let files = Self.stems.map { directory.appendingPathComponent($0 + ".rig.json") }
    let assets = try files.map { try SkinnedMeshPack.read(from: $0, limits: Self.limits) }
    let first = assets[0]
    let rig = first.binding.skeleton
    guard rig.id == 5401, rig.joints.count <= 64,
          rig.joints.enumerated().allSatisfy({ $0.element.id == UInt32($0.offset) }),
          first.clip.durationSeconds == 4 else {
      throw QuarterDrawError.invalidPose
    }
    for (index, asset) in assets.enumerated() {
      let binding = asset.binding
      let expected = meshes[index]
      guard binding.skeleton.id == rig.id, binding.skeleton.joints == rig.joints,
            binding.mesh.indices == expected.indices,
            binding.mesh.vertices.count == expected.vertices.count,
            zip(binding.mesh.vertices, expected.vertices).allSatisfy({
              simd_distance($0.position, $1.position) < 0.0001
            }), asset.clip.durationSeconds == first.clip.durationSeconds else {
        throw QuarterDrawError.invalidPose
      }
      // A shared palette requires all chunks to encode the same animation.
      for key in 0...48 {
        guard let a = first.clip.sample(at: Double(key) / 12),
              let b = asset.clip.sample(at: Double(key) / 12), a.locals == b.locals else {
          throw QuarterDrawError.invalidPose
        }
      }
    }
    skeleton = rig
    clip = first.clip
    influences = assets.flatMap { asset in
      asset.binding.influences.map { Influence(joints: $0.jointIndices, weights: $0.weights) }
    }
  }

  static func supported(stridePace: Float, seated: Float, gesture: Float, tea: Float,
                        jump: Float, legPose: Float, squat: Float) -> Bool {
    seated == 0 && gesture == 0 && tea == 0 && jump == 0 && legPose == 0 &&
      squat == 0 && stridePace <= 0.01
  }

  func pose(time: Float, cycle: Float, stride: Float, crouch: Float, phone: Float) -> Skeleton.Pose? {
    func sample(_ frame: Float) -> Skeleton.Pose? { clip.sample(at: Double(frame / 12)) }
    func fraction(_ value: Float) -> Float { value - floor(value) }
    guard let idle = sample(fraction(time / 3.4) * 11),
          let walk = sample(12 + fraction(cycle) * 12) else { return nil }
    let weight = min(1, max(0, stride))
    let locals = zip(idle.locals, walk.locals).compactMap { a, b -> Skeleton.Transform? in
      let rotation = simd_slerp(simd_quatf(vector: a.rotationXYZW), simd_quatf(vector: b.rotationXYZW), weight)
      return Skeleton.Transform(translation: simd_mix(a.translation, b.translation, V3(repeating: weight)),
                                rotationXYZW: rotation.vector,
                                scale: simd_mix(a.scale, b.scale, V3(repeating: weight)))
    }
    guard let movement = skeleton.pose(localTransforms: locals) else { return nil }
    if phone > 0 { return sample(37 + 11 * min(1, max(0, phone))) }
    if crouch > 0 { return sample(25 + 11 * min(1, max(0, crouch))) }
    return movement
  }

  /// Maps the donor mesh basis into the authored canonical phone socket.
  static func phoneTransform(socket: simd_float4x4, weight: Float) -> simd_float4x4? {
    guard weight.isFinite, weight > 0.55 else { return nil }
    let basis = simd_float4x4(columns: (
      V4(PhoneProp.across, 0), V4(PhoneProp.lengthwise, 0),
      V4(PhoneProp.facing, 0), V4(0, 0, 0, 1)))
    let t = min(1, max(0, (weight - 0.55) / 0.20))
    let reveal = t * t * (3 - 2 * t)
    let scale = simd_float4x4(diagonal: [reveal, reveal, reveal, 1])
    var center = matrix_identity_float4x4
    center.columns.3 = V4(-PhoneProp.center, 1)
    return socket * scale * basis.transpose * center
  }

  func transforms(time: Float, cycle: Float, stride: Float, crouch: Float, phone: Float)
    -> (palette: [simd_float4x4], phone: simd_float4x4)? {
    guard let pose = pose(time: time, cycle: cycle, stride: stride, crouch: crouch, phone: phone),
          let palette = skeleton.skinningMatrices(for: pose),
          let globals = skeleton.globalMatrices(for: pose), let phone = globals.last else { return nil }
    return (palette, phone)
  }
}
