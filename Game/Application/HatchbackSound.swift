import AegisCore
import Foundation
import simd

/// The driving model is planar. Use its accepted speed and tyre grip to
/// estimate load, engine order and scrub, without claiming measured wheel RPM.
struct HatchbackSound {
  private static let configuration = VehicleAudio.Configuration(
    referenceEngineRPM: 1800, referenceRoadSpeed: 17, referenceSlipSpeed: 3.5,
    referenceTotalLoad: 10800, engineGain: 0.22, rollingGain: 0.19, slipGain: 0.14,
    closedCabinTransmission: 0.48, closedCabinCutoffHz: 2600,
    transitionTimeConstantSeconds: 0.065)!
  private static let catalog = VehicleAudio.Catalog(
    loadedEngine: 1, coastingEngine: 2, surfaces: [
      .init(id: 1, dryRolling: 3, wetRolling: 4, drySlip: 5, wetSlip: 6)
    ], fallbackSurface: 1)!
  private var engine = VehicleAudio(configuration: configuration, catalog: catalog)
  private var angle: Float = 0
  private var rate: Float = 0.5
  private var gains = SIMD8<Float>.zero
  private var tread = SIMD2<Float>.zero
  private var spray = SIMD2<Float>.zero
  private var exhaust: Float = 0
  private var seed: UInt32 = 0xB8D2E813
  private var running = false

  static func telemetry(_ s: QuarterSession) -> VehicleAudio.Telemetry? {
    let speed = abs(s.scene.speed)
    guard speed.isFinite, s.steerAngle.isFinite, speed <= 100 else { return nil }
    let drive = s.scene.driving && s.transfer == nil
    let powered = drive && !s.brakeLights && s.input.axes.y != 0
    let load: Float = powered ? max(0.38, 1 - 0.034 * speed) : 0
    // Successive gears drop the firing frequency. Ramp across the shift so
    // a speed oscillating near the threshold cannot alternate two tones.
    let ratio: Float = s.scene.speed < 0 ? 13.5 :
      14 - 5 * simd_smoothstep(5.8, 7.2, speed) - 3 * simd_smoothstep(11, 12.6, speed)
    let rpm = max(875 + 420 * load, speed * ratio * 60 / (2 * .pi * QuarterSession.tire))
    let grip = s.weather.consequences.tyreGripMultiplier
    let lateral = speed * speed * abs(tan(s.steerAngle)) / QuarterSession.axle
    let scrub = max(0, lateral - 3.8 * grip)
    let slip = s.brakeLights ? min(2, speed * 0.18) * (1.25 - grip) : 0
    var contacts: [VehicleAudio.Contact] = []
    if drive {
      for i in 0..<4 {
        guard let contact = VehicleAudio.Contact(wheelIndex: i, surfaceID: 1, normalLoad: 2700,
          longitudinalSlip: Double(slip), lateralSlip: Double(scrub),
          wetness: Double(s.weather.wetness)) else { return nil }
        contacts.append(contact)
      }
    }
    return VehicleAudio.Telemetry(running: drive, engineRPM: Double(rpm),
      driveLoad: Double(load), groundSpeed: Double(speed), contacts: contacts)
  }

  private mutating func noise() -> Float {
    seed = seed &* 1664525 &+ 1013904223
    return Float(seed >> 8) / 8388608 - 1
  }

  /// Fixed stereo blocks, no audio-thread calls back into the game. The chase
  /// listener stays outside the cabin. Stop synthesizing once the tail retires.
  mutating func mix(_ session: QuarterSession, into samples: inout [SIMD2<Float>]) {
    guard session.scene.driving || running, !samples.isEmpty,
          let telemetry = Self.telemetry(session),
          let plan = engine.advance(telemetry: telemetry, cabinFraction: 0, openingFraction: 0,
            elapsedSeconds: Double(samples.count) / Double(TeaSound.rate), maxActiveLayers: 6)
    else { return }
    var next = SIMD8<Float>.zero
    for layer in plan.layers { next[layer.role.rawValue] = Float(layer.gain) }
    let pitch = Float(plan.layers[0].pitch)
    let increment = (next - gains) / Float(samples.count)
    let pitchStep = (pitch - rate) / Float(samples.count)
    for i in samples.indices {
      gains += increment
      rate += pitchStep
      angle += 2 * Float.pi * 30 * rate / Float(TeaSound.rate)
      if angle >= 2 * .pi { angle -= 2 * .pi }
      let pulse = sin(2 * angle)
      let bark = sin(4 * angle + 0.32 * pulse)
      let air = SIMD2(noise(), noise())
      tread += (air - tread) * 0.093
      spray += (air - spray) * 0.56
      exhaust += (noise() - exhaust) * 0.16
      let loaded = 0.47 * pulse + 0.30 * bark + 0.14 * sin(6 * angle) + 0.19 * exhaust
      let coast = 0.22 * pulse + 0.094 * bark + 0.075 * sin(angle) + 0.09 * exhaust
      let motor = loaded * gains[0] + coast * gains[1]
      let rolling = tread * (0.68 * gains[2] + 0.85 * gains[3])
      let hiss = (spray - tread) * (0.38 * gains[3] + 0.48 * gains[4] + 0.74 * gains[5])
      samples[i] += SIMD2(repeating: motor) + rolling + hiss
    }
    gains = next
    rate = pitch
    running = telemetry.running || next.max() > 0
  }
}
