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
  static let maximumBytes = 256 * 1024 * 1024
  static let maximumVertices = 12_000
  static let maximumIndices = 150_000
  static let requiredClips: Set<String> = [
    "idle", "walk", "jog", "run", "sprint", "back", "left", "right",
    "crouch", "squat", "jump", "pushDoor", "pullDoor", "reach", "washHands"
  ]
  private static let looping: Set<String> = ["idle", "walk", "jog", "run", "sprint", "back", "left", "right"]
  private var data: Data?
  private var colors: [SIMD3<Float>]
  private let clips: [String: Clip]
  private(set) var indices: [UInt16]
  let vertexCount: Int
  let indexCount: Int
  var clipNames: [String] { Array(clips.keys) }

  func staticVertices() -> [QuarterVertex] {
    colors.map { QuarterVertex(.zero, [0,1,0], .zero, $0) }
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
    return try KavyaHomePlayer(data: bytes)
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
          indexCount.isMultiple(of: 3), (1...32).contains(clipCount) else { throw Failure.invalidPack }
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
