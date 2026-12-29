import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Deterministic stereo mixer shared by replay and interactive playback.
struct TeaSound {
  private var rain = DirectSoundPath.Filter()
  private var tap = DirectSoundPath.Filter()
  private var steps = StepVoice()
  private var pedestrians = PedestrianSound()
  private var hatchback = HatchbackSound()
  private var harbour = HarbourSound()
  private var seed: UInt32 = 73
  private var rumble: Float = 0
  private(set) var pcm = Data()
  static let rate = 24000

  private var regionalRoom = RegionalRoomSound()
  private var room: EarlyReflections?
  private var motors = Array(repeating: DirectSoundPath.Filter(), count: CityCircuit.commuterCount)
  private var phase = [Float](repeating:0,count:CityCircuit.commuterCount)
  private let trafficAudio: Bool

  init(living: Bool? = nil) {
    trafficAudio = living ?? true
    if living ?? LivingStudy.enabled {
      room = EarlyReflections(sampleRate:Self.rate,firstSeconds:0.012,secondSeconds:0.032)
    }
  }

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
    if !referenceRoute && s.awaitingAudioTick { return Array(repeating:0,count:frames*2) }
    let p = s.scene.controlledPose.position
    let right = SIMD3(cos(s.yaw),Float(0),sin(s.yaw))
    // Only the original replay follows a fixed path across the threshold.
    // In free play, route rain through the shop opening only inside that room.
    let inShop = s.layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(p) == true
    let atOpening = (referenceRoute && room == nil) || inShop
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
    // Engine consequence includes lingering road/surface hiss after rain;
    // preserve the historical replay and bungalow lanes exactly.
    let rainGain = s.regionalMovement && !referenceRoute
      ? s.weather.consequences.rainAudioGain : s.weather.rain
    for _ in 0..<frames {
      let n = noise()
      rumble = 0.95*rumble + 0.05*n
      a.append(rainGain*(0.24*n + 0.3*rumble))
      b.append(s.dispensing ? 0.26*noise() : 0)
    }
    guard let rainMix = rain.render(a,path:roof,sampleRate:Self.rate),
          let tapMix = tap.render(b,path:stream,sampleRate:Self.rate)
    else { throw QuarterMotionQA.Failure.route }
    var mix = zip(rainMix,tapMix).map(+)
    let city = trafficAudio && s.avenue.isRegional && !referenceRoute
    if room != nil || city {
      // Keep a phase and a smoothed acoustic path per persistent motor.
      for (j,car) in s.avenue.cars.prefix(motors.count).enumerated() {
        let delta = car.position-p
        let distance = simd_length(delta)
        if city && distance >= 58 { continue }
        guard let path = DirectSoundPath(offsetMeters:[delta.x,-0.9,delta.y],
                                         listenerRight:right,obstruction:shelter)
        else { throw QuarterMotionQA.Failure.route }
        let listener = s.scene.driving ? s.scene.car.forward*s.scene.speed : .zero
        let radial = simd_dot(car.forward*car.speed-listener,delta)/max(1,distance)
        let rate = city ? 343/(343+min(42,max(-42,radial))) : 1
        let fade = city ? 1-simd_smoothstep(36,58,distance) : 1
        let step = rate * 2 * Float.pi * (41 + 4*Float(j) + 5*car.speed) / Float(Self.rate)
        var angle = phase[j]
        var source = [Float]()
        source.reserveCapacity(frames)
        for _ in 0..<frames {
          let engine = 0.094*sin(angle)+0.042*sin(2*angle)+0.019*sin(3*angle)
          source.append(engine*fade)
          angle += step
          if angle >= 2 * .pi { angle -= 2 * .pi }
        }
        phase[j] = angle
        guard let motor = motors[j].render(source,path:path,sampleRate:Self.rate)
        else { throw QuarterMotionQA.Failure.route }
        for i in mix.indices { mix[i] += motor[i] }
      }
    }
    if room != nil {
      for i in mix.indices { mix[i] = simd_clamp(mix[i],SIMD2(repeating:-1),SIMD2(repeating:1)) }
      guard let reflected = room?.render(mix,enclosure:shelter) else { throw QuarterMotionQA.Failure.route }
      mix = reflected
    }
    steps.mix(s.teaStudy.latest, listener:p, right:right, into:&mix)
    if s.regionalMovement && !referenceRoute {
      hatchback.mix(s, into: &mix)
      harbour.mix(s.harbourRun,listener:p,right:right,shelter:shelter,into:&mix)
      pedestrians.mix(s.footfalls, listener:p, right:right, layout:s.layout,
                      audible:!s.scene.driving && s.transfer == nil, into:&mix)
    }
    // The living study already applies its own response before footsteps.
    if s.regionalMovement, !referenceRoute, room == nil {
      if s.scene.driving {
        regionalRoom = RegionalRoomSound()
      } else {
        let bounds = InhabitedRooms.regionalBounds(at: p, layout: s.layout)
        regionalRoom.apply(to: &mix, bounds: bounds, enclosure: shelter)
      }
    }
    var samples = [Int16]()
    samples.reserveCapacity(frames*2)
    for i in 0..<frames {
      let pair = mix[i]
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

/// One stereo delay line per listener. Use room spans as approximate reflected
/// path lengths at 343 m/s, capped at the engine’s 100 ms history limit.
struct RegionalRoomSound {
  private var current: Bounds?
  private var reflections: EarlyReflections?

  mutating func apply(to mix: inout [SIMD2<Float>], bounds: Bounds?, enclosure: Float) {
    if let bounds, bounds != current {
      let span = bounds.upper - bounds.lower
      let first = min(0.05, max(0.001, min(span.x, span.y) / 343))
      let second = min(0.1, max(first + 0.004, simd_length(span) / 343))
      reflections = EarlyReflections(sampleRate: TeaSound.rate, firstSeconds: first, secondSeconds: second)
      current = bounds
    }
    guard reflections != nil else { return }
    for i in mix.indices { mix[i] = simd_clamp(mix[i], SIMD2(repeating: -1), SIMD2(repeating: 1)) }
    // Fade through the last block on exit, then drop the old room's history.
    if let output = reflections?.render(mix, enclosure: bounds == nil ? 0 : enclosure) {
      mix = output
    }
    if bounds == nil { self = RegionalRoomSound() }
  }
}
