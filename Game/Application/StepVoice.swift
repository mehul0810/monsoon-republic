import AegisCore
import Foundation
import simd

/// One synthesized player voice. Never re-trigger a contact across audio blocks.
struct StepVoice {
  private var lastID: UInt64?
  private var active: SurfaceStep.Cue?
  private var cursor = 0
  private var seed: UInt32 = 0
  private var filter = DirectSoundPath.Filter()

  mutating func mix(_ event: SurfaceStep.Cue?, listener: SIMD2<Float>, right: SIMD3<Float>,
                    into mix: inout [SIMD2<Float>]) {
    if let event, event.id != lastID {
      lastID = event.id
      active = event
      cursor = 0
      seed = UInt32(71 + event.variant * 43)
    }
    guard let cue = active else { return }
    let delta = cue.center - listener
    guard let path = DirectSoundPath(offsetMeters:[delta.x,-1.1,delta.y],listenerRight:right,obstruction:0)
    else { active = nil; return }
    let hz: Float
    switch cue.material {
    case .timber: hz = 154
    case .stone: hz = 282
    case .shallowWater: hz = 96
    }
    let duration = TeaSound.rate / 10
    var source = [Float]()
    source.reserveCapacity(mix.count)
    for _ in mix.indices {
      let t = Float(cursor) / Float(TeaSound.rate)
      let fade = max(0,1-Float(cursor)/Float(duration))
      seed = seed &* 1664525 &+ 1013904223
      let n = Float(seed >> 8) / 8388608 - 1
      let tone = sin(2 * Float.pi * hz * cue.pitch * t)
      let dry = (0.17*tone + 0.11*n)*exp(-75*t)
      let splash = 0.19*n*cue.wetness*exp(-22*t)
      source.append(fade * (cue.gain * (dry + splash) + cue.rustle*n))
      cursor += 1
    }
    if cursor >= duration { active = nil }
    guard let block = filter.render(source,path:path,sampleRate:TeaSound.rate) else { return }
    for i in mix.indices { mix[i] += block[i] }
  }
}
