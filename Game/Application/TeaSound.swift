import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Deterministic stereo mixer shared by replay and interactive playback.
struct TeaSound {
  private var rain = DirectSoundPath.Filter()
  private var tap = DirectSoundPath.Filter()
  private var seed: UInt32 = 73
  private var rumble: Float = 0
  private(set) var pcm = Data()
  static let rate = 24000

  private mutating func noise() -> Float {
    seed = seed &* 1664525 &+ 1013904223
    return Float(seed >> 8) / 8388608 - 1
  }

  mutating func append(_ s: QuarterSession) throws {
    // Fixed 60 Hz replay only. Refuse a runaway route before growing the buffer.
    let frames = Self.rate / 60
    guard pcm.count + frames*4 <= Self.rate*4*120 else { throw QuarterMotionQA.Failure.route }
    let samples = try block(s, referenceRoute: true)
    samples.withUnsafeBytes { pcm.append(contentsOf: $0) }
  }

  /// Exactly one fixed tick. Live mixing never grows the replay archive.
  mutating func block(_ s: QuarterSession, referenceRoute: Bool = false) throws -> [Int16] {
    let frames = Self.rate / 60
    let p = s.scene.controlledPose.position
    let right = SIMD3(cos(s.yaw),Float(0),sin(s.yaw))
    // Only the original replay follows a fixed path across the threshold.
    // In free play, route rain through the shop opening only inside that room.
    let inShop = s.layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(p) == true
    let atOpening = referenceRoute || inShop
    let shelter: Float
    if atOpening {
      shelter = min(1,max(0,(p.x-9.45)/1.4))
    } else {
      shelter = s.scene.driving || PhotoCastPreview.sheltered(p, layout: s.layout) ? 0.8 : 0
    }
    let near = SIMD3(atOpening ? min(0,9.25-p.x) : 0,1.2,Float(0))
    let nozzle = SIMD3(19.676-p.x,-0.4,4.25-p.y)
    guard let roof = DirectSoundPath(offsetMeters:near,listenerRight:right,obstruction:shelter),
          let stream = DirectSoundPath(offsetMeters:nozzle,listenerRight:right,obstruction:atOpening ? 1-shelter : 1)
    else { throw QuarterMotionQA.Failure.route }
    var a = [Float](), b = [Float]()
    a.reserveCapacity(frames)
    b.reserveCapacity(frames)
    for _ in 0..<frames {
      let n = noise()
      rumble = 0.95*rumble + 0.05*n
      a.append(s.weather.rain*(0.24*n + 0.3*rumble))
      b.append(s.dispensing ? 0.26*noise() : 0)
    }
    guard let rainMix = rain.render(a,path:roof,sampleRate:Self.rate),
          let tapMix = tap.render(b,path:stream,sampleRate:Self.rate)
    else { throw QuarterMotionQA.Failure.route }
    var samples = [Int16]()
    samples.reserveCapacity(frames*2)
    for i in 0..<frames {
      let pair = rainMix[i] + tapMix[i]
      for channel in [pair.x,pair.y] {
        samples.append(Int16(max(-1,min(1,channel))*32767).littleEndian)
      }
    }
    return samples
  }

  func wave() -> Data {
    var file = Data()
    func tag(_ text: String) { file.append(contentsOf: text.utf8) }
    func word(_ value: UInt32) {
      withUnsafeBytes(of:value.littleEndian) { file.append(contentsOf:$0) }
    }
    tag("RIFF"); word(36+UInt32(pcm.count)); tag("WAVEfmt "); word(16)
    word(0x00020001); word(UInt32(Self.rate)); word(UInt32(Self.rate*4)); word(0x00100004)
    tag("data"); word(UInt32(pcm.count)); file.append(pcm)
    return file
  }
}
