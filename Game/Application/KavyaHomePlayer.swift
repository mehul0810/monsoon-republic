import CryptoKit
import Foundation
import simd

/// Private, bounded baked vertex animation for the bungalow player.
struct KavyaHomePlayer {
  enum Failure: LocalizedError {
    case invalidPack
    var errorDescription: String? { "The Kavya home animation pack is malformed or exceeds its limits." }
  }
  private struct Clip {
    let frames: Int
    let duration: Float
    let offset: Int
  }
  struct Sample {
    let clip: String
    let firstOffset: Int
    let secondOffset: Int
    let blend: Float
  }
  struct Part {
    let layer: BungalowAppearance.Layer?
    let range: Range<Int>
    var skin: SkinMaterial? = nil
    var variant: String? = nil
  }
  enum SkinMaterial: String, CaseIterable {
    case face, torso, arms, legs, lips
    var textureIndex: Int {
      switch self { case .face, .lips: 0; case .torso: 1; case .arms: 2; case .legs: 3 }
    }
    var finish: Float {
      switch self { case .face: 70; case .torso: 71; case .arms: 72; case .legs: 73; case .lips: 74 }
    }
  }
  private struct LayerManifest: Decodable {
    struct Entry: Decodable { let id: String; let firstIndex: Int; let indexCount: Int }
    struct Variant: Decodable { let id: String; let layer: String; let firstIndex: Int; let indexCount: Int }
    struct HandTrack: Decodable { let id: String; let duration: Float; let left: [[Float]]; let right: [[Float]] }
    struct Skin: Decodable {
      struct Range: Decodable { let material: String; let firstIndex: Int; let indexCount: Int }
      let sha256: String
      let vertexCount: Int
      let size: Int
      let ranges: [Range]
    }
    let version: Int
    let vertexCount: Int
    let indexCount: Int
    let packSHA256: String
    let layers: [Entry]
    let variants: [Variant]?
    let handTracks: [HandTrack]?
    let skin: Skin?
  }
  private struct HandTrack { let left: [SIMD3<Float>]; let right: [SIMD3<Float>] }
  static let maximumBytes = 256 * 1024 * 1024
  static let maximumVertices = 16_000
  static let maximumIndices = 150_000
  static let requiredClips: Set<String> = [
    "idle", "walk", "jog", "run", "sprint", "back", "left", "right",
    "crouch", "squat", "jump", "pushDoor", "pullDoor", "reach", "washHands"
  ]
  private static let looping: Set<String> = ["idle", "walk", "jog", "run", "sprint", "back", "left", "right",
                                            "washDishes", "eatFood", "cookFood", "shower", "swim"]
  private var data: Data?
  private var colors: [SIMD3<Float>]
  private let clips: [String: Clip]
  private var handTracks: [String: HandTrack] = [:]
  private var skinData: Data?
  private var skinUVs: [SIMD2<Float>] = []
  private var skinManifest: LayerManifest.Skin?
  private(set) var indices: [UInt16]
  let vertexCount: Int
  let indexCount: Int
  private(set) var parts: [Part]
  var clipNames: [String] { Array(clips.keys) }

  func staticVertices() -> [QuarterVertex] {
    vertices(clip: "idle", time: 0).enumerated().map { index, vertex in
      let uv = index < skinUVs.count ? skinUVs[index] : SIMD2(vertex.p.x,vertex.p.y)
      var output = QuarterVertex(.zero, [0,1,0], uv, [vertex.tint.x,vertex.tint.y,vertex.tint.z])
      // Fade the rest-space head mask into the neck, away from shoulders.
      let height = min(1,max(0,(vertex.p.y-1.42)/0.08))
      let lateral = min(1,max(0,(0.19-abs(vertex.p.x))/0.06))
      output.uv.z = height*lateral
      return output
    }
  }

  var hasSkinTextures: Bool { skinData != nil }
  func skinMap(_ index: Int) -> Data? {
    guard let skinData, (0..<4).contains(index) else { return nil }
    let start = 20 + skinUVs.count * 8 + index * 1024 * 1024 * 4
    return skinData.subdata(in: start..<(start + 1024 * 1024 * 4))
  }

  func withClipBytes<T>(_ name: String, _ body: (UnsafeRawBufferPointer) -> T) -> T? {
    guard let clip = clips[name], let data else { return nil }
    let count = clip.frames * vertexCount * 12
    return data.withUnsafeBytes { bytes in
      body(UnsafeRawBufferPointer(rebasing: bytes[clip.offset..<(clip.offset + count)]))
    }
  }

  /// Metadata remains available for playback after the immutable GPU upload.
  mutating func discardUploadData() {
    data = nil
    colors = []
    indices = []
    skinData = nil
    skinUVs = []
  }

  static func loadIfAvailable(from override: URL? = nil) throws -> KavyaHomePlayer? {
    let environment = ProcessInfo.processInfo.environment["MONSOON_KAVYA_HOME"]
    let directory = override ?? environment.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
      ?? Bundle.main.resourceURL?.appendingPathComponent("KavyaHome", isDirectory: true)
    guard let directory else { return nil }
    let url = directory.appendingPathComponent("kavya-home.bin")
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    guard let size = (attributes[.size] as? NSNumber)?.intValue,
          size > 0, size <= maximumBytes else { throw Failure.invalidPack }
    guard let bytes = try readExactDistrictBytes(from: url, expected: size) else {
      throw Failure.invalidPack
    }
    var player = try KavyaHomePlayer(data: bytes)
    let layerURL = directory.appendingPathComponent("kavya-home-layers.json")
    if FileManager.default.fileExists(atPath: layerURL.path) {
      let attributes = try FileManager.default.attributesOfItem(atPath: layerURL.path)
      guard let length = (attributes[.size] as? NSNumber)?.intValue,
            (1...65_536).contains(length),
            let sidecar = try readExactDistrictBytes(from: layerURL, expected: length) else { throw Failure.invalidPack }
      try player.applyLayers(sidecar, pack: bytes)
      if let skin = player.skinManifest {
        let skinURL = directory.appendingPathComponent("kavya-home-skin.bin")
        guard skin.size == 1024, (1...player.vertexCount).contains(skin.vertexCount) else { throw Failure.invalidPack }
        let expected = 20 + skin.vertexCount * 8 + 4 * 1024 * 1024 * 4
        guard let payload = try readExactDistrictBytes(from: skinURL, expected: expected) else { throw Failure.invalidPack }
        try player.applySkin(payload, manifest: skin)
      }
    }
    return player
  }

  init(data: Data) throws {
    guard data.startIndex == 0, data.count <= Self.maximumBytes else { throw Failure.invalidPack }
    var cursor = 0
    func take(_ length: Int) throws -> Int {
      guard length >= 0, cursor <= data.count, length <= data.count - cursor else { throw Failure.invalidPack }
      let start = cursor
      cursor += length
      return start
    }
    func u16(_ at: Int) -> UInt16 {
      UInt16(data[at]) | UInt16(data[at + 1]) << 8
    }
    func u32(_ at: Int) -> UInt32 {
      UInt32(u16(at)) | UInt32(u16(at + 2)) << 16
    }
    guard data.count >= 20, String(data: data[0..<8], encoding: .ascii) == "KAVYAH01" else { throw Failure.invalidPack }
    cursor = 8
    let vertices = Int(u32(try take(4)))
    let indexCount = Int(u32(try take(4)))
    let clipCount = Int(u32(try take(4)))
    guard (1...Self.maximumVertices).contains(vertices), (3...Self.maximumIndices).contains(indexCount),
          indexCount.isMultiple(of: 3), (1...48).contains(clipCount) else { throw Failure.invalidPack }
    var colors = [SIMD3<Float>]()
    colors.reserveCapacity(vertices)
    for _ in 0..<vertices {
      let offset = try take(12)
      let color = SIMD3<Float>(Float(bitPattern: u32(offset)), Float(bitPattern: u32(offset+4)), Float(bitPattern: u32(offset+8)))
      guard color.x.isFinite, color.y.isFinite, color.z.isFinite,
            (0...1).contains(color.x), (0...1).contains(color.y), (0...1).contains(color.z) else { throw Failure.invalidPack }
      colors.append(color)
    }
    var indices = [UInt16]()
    indices.reserveCapacity(indexCount)
    for _ in 0..<indexCount {
      let index = u16(try take(2))
      guard Int(index) < vertices else { throw Failure.invalidPack }
      indices.append(index)
    }
    var clips = [String: Clip]()
    for _ in 0..<clipCount {
      let nameOffset = try take(16)
      let nameBytes = Array(data[nameOffset..<(nameOffset+16)])
      let end = nameBytes.firstIndex(of: 0) ?? 16
      guard end > 0, nameBytes[end...].allSatisfy({ $0 == 0 }),
            let name = String(bytes: nameBytes[..<end], encoding: .ascii), clips[name] == nil else { throw Failure.invalidPack }
      let frames = Int(u32(try take(4)))
      let duration = Float(bitPattern: u32(try take(4)))
      guard (1...10_000).contains(frames), duration.isFinite, duration > 0, duration <= 600 else { throw Failure.invalidPack }
      let start = try take(frames * vertices * 12)
      clips[name] = Clip(frames: frames, duration: duration, offset: start)
    }
    guard cursor == data.count, Self.requiredClips.isSubset(of: Set(clips.keys)) else { throw Failure.invalidPack }
    self.data = data
    self.colors = colors
    self.indices = indices
    self.vertexCount = vertices
    self.indexCount = indexCount
    self.clips = clips
    self.parts = [Part(layer: nil, range: 0..<indexCount)]
  }

  mutating func applyLayers(_ data: Data, pack: Data) throws {
    guard data.count <= 65_536,
          let manifest = try? JSONDecoder().decode(LayerManifest.self, from: data),
          manifest.version == 1, manifest.vertexCount == vertexCount, manifest.indexCount == indexCount,
          manifest.packSHA256 == SHA256.hash(data: pack).map({ String(format: "%02x", $0) }).joined(),
          (4...5).contains(manifest.layers.count) else { throw Failure.invalidPack }
    var seen = Set<BungalowAppearance.Layer>()
    var entries = [(BungalowAppearance.Layer, Range<Int>, String?)]()
    for item in manifest.layers {
      guard let layer = BungalowAppearance.Layer(rawValue: item.id), seen.insert(layer).inserted,
            item.firstIndex >= 0, item.firstIndex.isMultiple(of: 3), item.indexCount > 0,
            item.indexCount.isMultiple(of: 3), item.firstIndex <= indexCount,
            item.indexCount <= indexCount - item.firstIndex else { throw Failure.invalidPack }
      entries.append((layer, item.firstIndex..<(item.firstIndex + item.indexCount), nil))
    }
    guard Set([BungalowAppearance.Layer.innerTop, .innerBottom, .outerTop, .outerBottom]).isSubset(of: seen)
    else { throw Failure.invalidPack }
    let variants = manifest.variants ?? []
    guard variants.count <= 4 else { throw Failure.invalidPack }
    let allowed: [String:BungalowAppearance.Layer] = ["waistcoat":.outerTop,"denimShorts":.outerBottom]
    var seenVariants = Set<String>()
    for item in variants {
      guard let layer = BungalowAppearance.Layer(rawValue:item.layer), allowed[item.id] == layer,
            seenVariants.insert(item.id).inserted, item.firstIndex >= 0, item.firstIndex.isMultiple(of:3),
            item.indexCount > 0, item.indexCount.isMultiple(of:3), item.firstIndex <= indexCount,
            item.indexCount <= indexCount-item.firstIndex else { throw Failure.invalidPack }
      entries.append((layer,item.firstIndex..<(item.firstIndex+item.indexCount),item.id))
    }
    entries.sort { $0.1.lowerBound < $1.1.lowerBound }
    var cursor = 0
    var parts = [Part]()
    for (layer, range, variant) in entries {
      guard range.lowerBound >= cursor else { throw Failure.invalidPack }
      if cursor < range.lowerBound { parts.append(Part(layer: nil, range: cursor..<range.lowerBound)) }
      parts.append(Part(layer: layer, range: range, variant: variant))
      cursor = range.upperBound
    }
    if cursor < indexCount { parts.append(Part(layer: nil, range: cursor..<indexCount)) }
    var tracks = [String: HandTrack]()
    let inputTracks = manifest.handTracks ?? []
    guard inputTracks.count <= 32 else { throw Failure.invalidPack }
    for track in inputTracks {
      guard let clip = clips[track.id], tracks[track.id] == nil,
            track.duration.isFinite, abs(track.duration - clip.duration) < 0.0001,
            track.left.count == clip.frames, track.right.count == clip.frames else { throw Failure.invalidPack }
      func points(_ samples: [[Float]]) throws -> [SIMD3<Float>] {
        try samples.map { sample in
          guard sample.count == 3, sample.allSatisfy({ $0.isFinite && abs($0) <= 4 }) else { throw Failure.invalidPack }
          return SIMD3(sample[0],sample[1],sample[2])
        }
      }
      tracks[track.id] = try HandTrack(left: points(track.left), right: points(track.right))
    }
    self.parts = parts
    self.handTracks = tracks
    self.skinManifest = manifest.skin
  }

  private mutating func applySkin(_ bytes: Data, manifest: LayerManifest.Skin) throws {
    let expected = 20 + manifest.vertexCount * 8 + 4 * 1024 * 1024 * 4
    guard bytes.count == expected, String(data: bytes[0..<8], encoding: .ascii) == "KAVSKN01",
          manifest.sha256 == SHA256.hash(data: bytes).map({ String(format:"%02x",$0) }).joined() else { throw Failure.invalidPack }
    func u32(_ offset: Int) -> UInt32 {
      UInt32(bytes[offset]) | UInt32(bytes[offset+1]) << 8 | UInt32(bytes[offset+2]) << 16 | UInt32(bytes[offset+3]) << 24
    }
    guard Int(u32(8)) == manifest.vertexCount, u32(12) == 1024, u32(16) == 4,
          manifest.ranges.count == SkinMaterial.allCases.count else { throw Failure.invalidPack }
    var uv = [SIMD2<Float>]()
    uv.reserveCapacity(manifest.vertexCount)
    for i in 0..<manifest.vertexCount {
      let point = SIMD2(Float(bitPattern:u32(20+i*8)),Float(bitPattern:u32(24+i*8)))
      guard point.x.isFinite, point.y.isFinite, (0...1).contains(point.x), (0...1).contains(point.y)
      else { throw Failure.invalidPack }
      uv.append(point)
    }
    var entries = parts.filter { $0.layer != nil }
    var seen = Set<SkinMaterial>()
    for item in manifest.ranges {
      guard let material = SkinMaterial(rawValue:item.material), seen.insert(material).inserted,
            item.firstIndex >= 0, item.firstIndex.isMultiple(of:3), item.indexCount > 0,
            item.indexCount.isMultiple(of:3), item.firstIndex <= indexCount,
            item.indexCount <= indexCount-item.firstIndex,
            indices[item.firstIndex..<(item.firstIndex+item.indexCount)].allSatisfy({ Int($0) < manifest.vertexCount })
      else { throw Failure.invalidPack }
      entries.append(Part(layer:nil,range:item.firstIndex..<(item.firstIndex+item.indexCount),skin:material))
    }
    entries.sort { $0.range.lowerBound < $1.range.lowerBound }
    var joined = [Part]()
    var cursor = 0
    for entry in entries {
      guard entry.range.lowerBound >= cursor else { throw Failure.invalidPack }
      if cursor < entry.range.lowerBound { joined.append(Part(layer:nil,range:cursor..<entry.range.lowerBound)) }
      joined.append(entry)
      cursor = entry.range.upperBound
    }
    if cursor < indexCount { joined.append(Part(layer:nil,range:cursor..<indexCount)) }
    parts = joined
    skinUVs = uv
    skinData = bytes
  }

  func handPosition(for sample: Sample, right: Bool) -> SIMD3<Float>? {
    guard let track = handTracks[sample.clip] else { return nil }
    let positions = right ? track.right : track.left
    let frameSize = vertexCount * 12
    let first = sample.firstOffset / frameSize, second = sample.secondOffset / frameSize
    guard positions.indices.contains(first), positions.indices.contains(second) else { return nil }
    return simd_mix(positions[first], positions[second], SIMD3(repeating: sample.blend))
  }

  func sample(clip name: String, time: Float) -> Sample? {
    let selected = clips[name] == nil ? "idle" : name
    guard let clip = clips[selected] else { return nil }
    let seconds = time.isFinite ? max(0, time) : 0
    let phase = Self.looping.contains(selected)
      ? seconds.truncatingRemainder(dividingBy: clip.duration) / clip.duration
      : min(seconds / clip.duration, 1)
    let framePosition = phase * Float(max(0, clip.frames - 1))
    let first = min(Int(framePosition), clip.frames - 1)
    let second = min(first + 1, clip.frames - 1)
    return Sample(clip: selected, firstOffset: first * vertexCount * 12,
                  secondOffset: second * vertexCount * 12, blend: framePosition - Float(first))
  }

  /// CPU oracle used by tests to check the packed GPU interpolation.
  func vertices(clip name: String, time: Float) -> [QuarterVertex] {
    guard let data, let sample = sample(clip: name, time: time), let clip = clips[sample.clip] else { return [] }
    func readShort(_ index: Int) -> Float {
      let value = UInt16(data[index]) | UInt16(data[index + 1]) << 8
      return Float(Int16(bitPattern: value))
    }
    var result = [QuarterVertex]()
    result.reserveCapacity(vertexCount)
    for i in 0..<vertexCount {
      let a = clip.offset + sample.firstOffset + i * 12
      let b = clip.offset + sample.secondOffset + i * 12
      func components(_ base: Int, _ scale: Float) -> SIMD3<Float> {
        [readShort(base) * scale, readShort(base+2) * scale, readShort(base+4) * scale]
      }
      let position = simd_mix(components(a, 0.001), components(b, 0.001), SIMD3(repeating: sample.blend))
      let rawNormal = simd_mix(components(a+6, 1/32767), components(b+6, 1/32767), SIMD3(repeating: sample.blend))
      let normal = simd_length_squared(rawNormal) > 1e-8 ? simd_normalize(rawNormal) : SIMD3<Float>(0,1,0)
      result.append(QuarterVertex(position, normal, .zero, colors[i]))
    }
    return result
  }
}
