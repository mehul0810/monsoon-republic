import AegisAssets
import AegisCore
import Foundation
import MonsoonAssets
import simd

/// Immutable, verified character assets. Every visible identity uses the same
/// semantic skeleton contract but its own mesh, fitted limb lengths and skin.
struct RegionalSkinnedCast: Sendable {
  static let identities = Set(["kavya", "idris", "dev", "mei", "amara", "ritu",
                              "elena", "mahesh", "lin", "bisi", "omar", "sofia"])
  static let bodyJointNames = ["root", "pelvis", "lumbar", "chest", "neck", "head",
                           "collar.L", "upper_arm.L", "forearm.L", "hand.L",
                           "collar.R", "upper_arm.R", "forearm.R", "hand.R",
                           "thigh.L", "shin.L", "foot.L", "toe.L",
                           "thigh.R", "shin.R", "foot.R", "toe.R"]
  static let digits = ["thumb","index","middle","ring","little"]
  static let digitJointNames = [".L",".R"].flatMap { side in
    digits.flatMap { digit in (1...3).map { part in "\(digit).\(part)"+side } }
  }
  static let jointNames = bodyJointNames + digitJointNames
  static let bodyJointCount = 22
  static let articulatedJointCount = 52
  static func supportedJointCount(_ count:Int)->Bool {
    count == bodyJointCount || count == articulatedJointCount
  }
  static func validHierarchy(_ rig:Skeleton)->Bool {
    guard supportedJointCount(rig.joints.count) else {return false}
    if rig.joints.count==bodyJointCount {return true}
    for (side,wrist) in [(0,9),(1,13)] {
      for digit in 0..<5 {
        let index=bodyJointCount+side*15+digit*3
        for i in 0..<3 where rig.joints[index+i].parentIndex != (i==0 ? wrist : index+i-1) {
          return false
        }
      }
    }
    return true
  }
  // Launch-time flags are immutable; never rebuild Foundation's environment
  // dictionary for every resident on every simulation tick.
  static let enabled: Bool = {
    let env = ProcessInfo.processInfo.environment
    return env["MR_REGIONAL_SKELETAL"] != "0" &&
      env["MONSOON_PHOTO_CAST"] == nil && env["MONSOON_PHOTO_CAST_QA"] != "1" &&
      env["MONSOON_PHONE_QA"] != "1" && env["MR_PERFORMER_STUDY"] != "1" &&
      DistrictDecoration.localKavyaPack == nil
  }()
  struct Actor: Sendable {
    let parts: [SkinnedMeshPack.Asset]
    let skin: String
    let motion: RegionalSkeletalMotion
  }
  let actors: [String: Actor]
  enum Failure: Error { case manifest, invalidActor(String), invalidMotion, missingPart(String), budget }
  private struct Manifest: Decodable {
    struct Entry: Decodable { let parts: [String]; let skin: String }
    let version: Int
    let actors: [String: Entry]
  }
  private static let limits = SkinnedMeshPack.Limits(
    maximumBytes: 2 * 1024 * 1024, maximumJoints: articulatedJointCount,
    maximumKeyframes: 4096, maximumJSONTokens: 400_000)!
  // Only a trusted launch flag admits the separately cooked hero experiment.
  // Other eleven identities keep the existing conservative pack policy.
  static let highFidelityHero = ProcessInfo.processInfo.environment["MR_KAVYA_HIGH_FIDELITY"] == "1"
  private static let heroLimits = SkinnedMeshPack.Limits(
    maximumBytes: 2 * 1024 * 1024, maximumJoints: articulatedJointCount,
    maximumKeyframes: 4096, maximumJSONTokens: 400_000, trianglePolicy: .fineDetail)!
  private static let cached: Result<Self?, Error> = Result {
    guard let directory = DistrictDecoration.regionalCastDirectory,
          FileManager.default.fileExists(atPath: directory.appendingPathComponent("manifest.json").path)
    else { return nil }
    let url = try DistrictDecoration.quarterResource("RegionalMotion", extension: "json")
    return try Self(directory: directory, motionURL: url, useHighFidelityHero: highFidelityHero)
  }
  static func load() throws -> Self? { enabled ? try cached.get() : nil }

  static func cycleDistance(_ identity: String, gait: Float = 0, crouch: Float = 0) -> Float? {
    guard enabled, let cast = try? cached.get(), let actor = cast.actors[identity] else { return nil }
    return actor.motion.cycleDistance(gait:gait,crouch:crouch)
  }

  /// A bounded source read, never a symlink or a path outside the asset directory.
  static func bounded(_ url: URL, maximumBytes: Int) throws -> Data {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    guard attrs[.type] as? FileAttributeType == .typeRegular,
          let bytes = attrs[.size] as? NSNumber, bytes.intValue > 0,
          bytes.intValue <= maximumBytes else { throw Failure.budget }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let data = try file.read(upToCount: maximumBytes + 1) ?? Data()
    guard data.count == bytes.intValue, data.count <= maximumBytes else { throw Failure.budget }
    return data
  }

  init(directory: URL, motionURL: URL, useHighFidelityHero: Bool = false) throws {
    let manifest = try JSONDecoder().decode(Manifest.self, from: Self.bounded(
      directory.appendingPathComponent("manifest.json"), maximumBytes: 32_768))
    guard manifest.version == 1, Set(manifest.actors.keys) == Self.identities else {
      throw Failure.manifest
    }
    let heroDirectory = directory.appendingPathComponent("HeroKavya", isDirectory: true)
    var heroEntry: Manifest.Entry?
    if useHighFidelityHero {
      let resolvedDirectory = directory.resolvingSymlinksInPath().standardizedFileURL
      guard heroDirectory.resolvingSymlinksInPath().standardizedFileURL.deletingLastPathComponent() == resolvedDirectory,
            try FileManager.default.attributesOfItem(atPath: heroDirectory.path)[.type] as? FileAttributeType == .typeDirectory else {
        throw Failure.manifest
      }
      let heroManifest = try JSONDecoder().decode(Manifest.self, from: Self.bounded(
        heroDirectory.appendingPathComponent("manifest.json"), maximumBytes: 32_768))
      guard heroManifest.version == 1, Set(heroManifest.actors.keys) == Set(["kavya"]),
            let entry = heroManifest.actors["kavya"], entry.skin == "kavya-photo" else {
        throw Failure.manifest
      }
      heroEntry = entry
    }
    let library = try RegionalSkeletalMotion.Library(data: Self.bounded(motionURL, maximumBytes: 4 * 1024 * 1024))
    var loaded: [String: Actor] = [:]
    var completeFiles = Set<String>()
    var distinctRigs = Set<UInt64>()
    var totalVertices = 0
    for (identity, standardEntry) in manifest.actors.sorted(by: {$0.key < $1.key}) {
      let useHero = identity == "kavya" && heroEntry != nil
      let entry = (identity == "kavya" ? heroEntry : nil) ?? standardEntry
      let partDirectory = useHero ? heroDirectory : directory
      let limits = useHero ? Self.heroLimits : Self.limits
      guard ["kavya-photo","idris-photo"].contains(entry.skin),
            (1...24).contains(entry.parts.count) else { throw Failure.invalidActor(identity) }
      var parts: [SkinnedMeshPack.Asset] = []
      var vertexCount = 0
      for filename in entry.parts {
        guard filename.hasPrefix(identity + "-"), filename.hasSuffix(".rig.json"),
              filename.utf8.count <= 80,
              filename.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
              completeFiles.insert(filename).inserted else { throw Failure.invalidActor(identity) }
        let asset = try SkinnedMeshPack.read(from: partDirectory.appendingPathComponent(filename), limits: limits)
        let skin = asset.binding
        guard Self.validHierarchy(skin.skeleton),
              skin.skeleton.joints.enumerated().allSatisfy({$0.element.id == UInt32($0.offset)}),
              skin.mesh.materials.allSatisfy({$0.handle.rawValue <= 9}),
              skin.skeleton.joints.allSatisfy({$0.restLocal.scale == SIMD3<Float>(repeating:1)}) else {
          throw Failure.invalidActor(identity)
        }
        if let previous = parts.first?.binding.skeleton {
          guard previous.id == skin.skeleton.id, previous.joints == skin.skeleton.joints else {
            throw Failure.invalidActor(identity)
          }
        }
        vertexCount += skin.mesh.vertices.count
        guard vertexCount <= 64_000 else { throw Failure.budget }
        parts.append(asset)
      }
      guard let rig = parts.first?.binding.skeleton, distinctRigs.insert(rig.id).inserted else {
        throw Failure.invalidActor(identity)
      }
      totalVertices += vertexCount
      guard totalVertices <= 500_000 else { throw Failure.budget }
      let motion = try RegionalSkeletalMotion(rig: rig, parts: parts, library: library)
      loaded[identity] = Actor(parts: parts, skin: entry.skin, motion: motion)
    }
    self.actors = loaded
  }
}
