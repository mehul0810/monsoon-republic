import AegisCore
import Foundation
import simd

/// Simulation ticks can outnumber audio pulls. Only retain recent contacts.
struct RegionalFootfalls {
  static let limit = 4
  static let rangeSquared: Float = 8 * 8
  struct Event {
    let actor: String
    let cue: SurfaceStep.Cue
    var age: Float = 0
  }
  private(set) var events: [Event] = []
  private var sequence: UInt64 = 0
  private var shopCycle: Float?
  private var shopShoe = SurfaceStep(seed:71)

  // Dev's shop animation has a signed cycle because he backs up to the stool.
  mutating func shopStep(_ dev: TeaResident, working: Bool, audible: Bool, dt: Float) {
    defer { shopCycle = working ? dev.cycle : nil }
    shopShoe.advance(seconds:dt)
    guard working, audible, let previous = shopCycle, dev.seated == 0, dev.stride > 0.2,
          floor(2*previous) != floor(2*dev.cycle), sequence < .max,
          let cue = shopShoe.contact(id:sequence+1, grounded:true, at:dev.position,
            heading:dev.heading, material:.stone, wetness:0, force:0.42*dev.stride,
            footwear:.hard, action:.walk, optionalVoice:false) else { return }
    append(cue, actor:"tea.dev")
  }

  mutating func advance(_ dt: Float, audible: Bool) {
    guard audible else { events.removeAll(keepingCapacity:true); return }
    for i in events.indices { events[i].age += dt }
    events.removeAll { $0.age > 0.1 }
  }

  mutating func record(_ motion: inout RegionalLocomotion, actor: String, at point: SIMD2<Float>,
                       wetness: Float, seed: UInt32, audible: Bool = true) {
    guard sequence < .max, let cue = motion.contact(id:sequence+1, at:point, wetness:wetness, seed:seed)
    else { return }
    if audible { append(cue, actor:actor) }
    else { sequence += 1 }
  }

  private mutating func append(_ cue: SurfaceStep.Cue, actor: String) {
    sequence = cue.id
    if events.count == Self.limit { events.removeFirst() }
    events.append(Event(actor:actor,cue:cue))
  }
}

/// Eight short, game-synthesized impacts. The engine owns clip selection,
/// stereo placement, pitch and bounded playback. The player has a separate voice.
struct PedestrianSound {
  private struct Bank {
    let sounds: SurfaceStepSoundCatalog
    let clips: AudioCueRuntime.Catalog

    static func make() throws -> Self {
      var clips: [UInt64:AudioCueMixer.Clip] = [:]
      var rules = [SurfaceStepSoundCatalog.Rule]()
      for wet in [false,true] {
        var ids = [UInt64]()
        for variant in 0..<4 {
          let id = UInt64(clips.count+1)
          var seed = UInt32(97+variant*31)
          var samples = [Float]()
          var noise: Float = 0
          for i in 0..<3840 {
            let t = Float(i)/48000
            seed = seed &* 1664525 &+ 1013904223
            noise += 0.34 * (Float(seed >> 8)/8388608 - 1 - noise)
            let thud = sin(2 * Float.pi * Float(235+variant*12) * t)
            let impact = (0.14*thud+0.17*noise)*exp(-79*t)
            let film: Float = wet ? 0.23*noise*exp(-24*t) : 0
            samples.append((impact+film)*min(1,(0.08-t)*240))
          }
          clips[id] = try AudioCueMixer.Clip(monoSamples:samples,sampleRate:48000)
          ids.append(id)
        }
        guard let variants = SurfaceStepSoundCatalog.Variants(sampleIDs:ids) else {
          throw AudioCueRuntime.Failure.invalidConfiguration
        }
        rules.append(.init(material:.stone, action:.walk, footwear:.hard,
                           moisture:wet ? .wet : .dry, samples:variants))
      }
      guard let sounds = SurfaceStepSoundCatalog(rules:rules,wetThreshold:0.25),
            let catalog = AudioCueRuntime.Catalog(clips:clips,maximumLogicalBytes:8*3840*4)
      else { throw AudioCueRuntime.Failure.invalidConfiguration }
      return Self(sounds:sounds,clips:catalog)
    }
  }

  private static let bank = try? Bank.make()
  static func prepare() { _ = bank }
  private var runtime: AudioCueRuntime?
  private var cursors: [String:SurfaceStepSoundCursor] = [:]
  private(set) var lastID: UInt64 = 0
  var voices: Int { runtime?.activeVoices ?? 0 }
  var residentBytes: Int { runtime?.residentLogicalBytes ?? 0 }

  mutating func mix(_ contacts: RegionalFootfalls, listener: SIMD2<Float>, right: SIMD3<Float>,
                    layout: StreetLayout, audible: Bool, into mix: inout [SIMD2<Float>]) {
    guard audible else { self = Self(); return }
    guard mix.count == TeaSound.rate/60 else { return }
    do {
      if let latest = contacts.events.last, latest.cue.id > lastID, let bank = Self.bank {
        if runtime == nil {
          runtime = try AudioCueRuntime(generation:1,catalog:bank.clips,
            maximumVoices:RegionalFootfalls.limit,maximumPending:RegionalFootfalls.limit)
        }
        cursors = cursors.filter { entry in contacts.events.contains { $0.actor == entry.key } }
        let room = InhabitedRooms.regionalBounds(at:listener,layout:layout)
        for event in contacts.events where event.cue.id > lastID {
          let cue = event.cue
          lastID = cue.id
          guard simd_distance_squared(listener,cue.center) <= RegionalFootfalls.rangeSquared else { continue }
          let sameRoom = InhabitedRooms.regionalBounds(at:cue.center,layout:layout) == room
          _ = try runtime?.enqueueSurfaceStep(cue, cursor:&cursors[event.actor,default:SurfaceStepSoundCursor()],
            soundCatalog:bank.sounds, firstSequence:cue.id, generation:1, height:0,
            listener:[listener.x,1.5,listener.y], listenerRight:right, obstruction:sameRoom ? 0 : 0.8,
            impactPriority:1)
        }
        _ = try runtime?.drain(maximumEvents:RegionalFootfalls.limit)
      }
      guard voices > 0, let block = try runtime?.render(frames:mix.count*2) else { return }
      // Convert 48 kHz to the game's 24 kHz bus with a five-tap low-pass.
      for i in mix.indices {
        let j = i*2
        let a = block[max(0,j-2)] + block[min(block.count-1,j+2)]
        let b = block[max(0,j-1)] + block[j+1]
        mix[i] += (a + 4*b + 6*block[j]) / 16
      }
    } catch {
      // A rejected pedestrian cue must never silence the player or rain.
      runtime = nil
    }
  }
}
