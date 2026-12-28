import AegisCore
import Foundation
import MonsoonMissions
import MonsoonWorld
import simd

/// Two spatial sources: the line at the player's hands and the launch.
/// All transients follow simulation time. Reopening audio never retriggers
/// the horn, and walking inland leaves no persistent voice or growing queue.
struct HarbourSound {
  private var linePath = DirectSoundPath.Filter()
  private var boatPath = DirectSoundPath.Filter()
  private var seed: UInt32 = 0x6E1B93
  private var chafe: Float = 0
  private var wake: Float = 0
  private var rotation: Float = 0
  private var active = false
  private var bellClock: Float = 0
  private var boatClock: Float = 0
  private var ringing: HarbourRun.Line?

  // A live device can request several blocks after a single game tick.
  // Maintain sample continuity across that short lead, and resync after
  // a genuine pause or a late activation without replaying the event.
  private static func align(_ cursor: Float, with time: Float) -> Float {
    abs(cursor-time) > 0.09 ? time : cursor
  }

  private mutating func noise() -> Float {
    seed = seed &* 1664525 &+ 1013904223
    return Float(seed >> 8) / 8388608 - 1
  }

  mutating func mix(_ run: HarbourRun, listener: SIMD2<Float>, right: V3,
                    shelter: Float, into mix: inout [SIMD2<Float>]) {
    guard mix.count == TeaSound.rate/60 else { return }
    let boat = run.launch
    let distance = simd_distance(boat.center,listener)
    let handle = run.handling ?? (run.releaseAge < 0.52 ? run.lastReleased : nil)
    let power = run.stage == .departing || run.stage == .complete
    let motor = power && distance < 124 && boat.speed > 0
    guard handle != nil || motor else {
      if active { self = Self() }
      return
    }
    active = true
    let hz = Float(TeaSound.rate)
    func path(_ point: SIMD2<Float>, _ y: Float) -> DirectSoundPath? {
      let d = point-listener
      return DirectSoundPath(offsetMeters:[d.x,y,d.y],listenerRight:right,obstruction:shelter)
    }
    if let line = handle, let at = path(line.bollard,-0.8) {
      var samples = [Float]()
      samples.reserveCapacity(mix.count)
      let holding = run.handling != nil
      if !holding {
        bellClock = ringing == line ? Self.align(bellClock,with:run.releaseAge) : run.releaseAge
        ringing = line
      } else {
        ringing = nil
      }
      let amount = holding ? sin(.pi * run.progress) : 0
      for i in mix.indices {
        let t = bellClock+Float(i)/hz
        let n = noise()
        chafe += (n-chafe)*0.28
        if holding {
          let age = run.progress*HarbourRun.releaseDuration+Float(i)/hz
          let pull = 0.78+0.22*sin(age*19)
          samples.append(amount*pull*(0.19*chafe + 0.036*(n-chafe)))
        } else {
          // A rope slap followed by the short ring of the steel crossbar.
          let impact = 0.48*chafe*exp(-36*t)
          let ring = 0.13*sin(1470*t)+0.062*sin(3531*t)+0.036*sin(5882*t)
          samples.append(impact+ring*exp(-13*t))
        }
      }
      if !holding { bellClock += Float(mix.count)/hz }
      if let signal = linePath.render(samples,path:at,sampleRate:TeaSound.rate) {
        for i in mix.indices { mix[i] += signal[i] }
      }
    }
    if motor, let at = path(boat.center,1) {
      boatClock = Self.align(boatClock,with:run.elapsed)
      let gain = 1-simd_smoothstep(82,124,distance)
      let north = SIMD2(cos(boat.heading),sin(boat.heading))
      let radial = simd_dot(boat.center-listener,north)*boat.speed/max(1,distance)
      let step = 2*Float.pi*(14+4*boat.speed)/hz * (343/(343+radial))
      var samples = [Float]()
      samples.reserveCapacity(mix.count)
      for i in mix.indices {
        let t = boatClock + Float(i)/hz
        let n = noise()
        wake += (n-wake)*0.082
        let envelope = simd_smoothstep(0.43,0.50,t)*(1-simd_smoothstep(1.55,1.81,t))
        let horn = sin(1044*t) + 0.32*sin(2088*t) + 0.12*sin(3132*t)
        let hum = sin(2*rotation)+0.54*sin(3*rotation)+0.29*sin(5*rotation)
        let wash = wake*(0.14+0.055*boat.speed)
        let idle = simd_smoothstep(0,0.36,t) * (0.17*hum+wash)
        samples.append(min(1,max(-1,gain*(0.44*envelope*horn+idle))))
        rotation += step
        if rotation >= 2 * .pi { rotation -= 2 * .pi }
      }
      boatClock += Float(mix.count)/hz
      if let signal = boatPath.render(samples,path:at,sampleRate:TeaSound.rate) {
        for i in mix.indices { mix[i] += signal[i] }
      }
    }
  }
}
