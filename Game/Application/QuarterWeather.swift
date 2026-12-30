import AegisCore
import Foundation

/// Live sessions vary the fronts. An unseeded recording retains the authored shower.
struct QuarterWeather {
  let seed: UInt64?
  private(set) var seconds: Float = 0
  private(set) var state = sample(0, nil)
  private var elapsed: Double = 0
  private var front: Front?
  private var frontTime: Float = 0

  // Map a variable arrival and duration to the authored rain, cloud and drying curves.
  // Even the last, longest front dries before the next one can arrive.
  private struct Front {
    let arrival, duration, strength, gust: Float

    init(seed: UInt64, index: UInt64) {
      let key = seed &+ (index &* 0x9e3779b97f4a7c15)
      let timing = ProgressiveScatter2D(seed: key).point(at: 0)
      let intensity = ProgressiveScatter2D(seed: key ^ 0xace8).point(at: 0)
      arrival = 3 + 34 * timing.x
      duration = 94 + 45 * timing.y
      strength = intensity.x < 0.15 ? 0 : 0.24 + 0.76 * intensity.x
      gust = 2.2 + intensity.y * 5.8
    }

    func phase(_ t: Float) -> Float { (t - arrival) * 180 / duration }
  }

  init(seed: UInt64? = nil) {
    self.seed = seed
    if let seed {
      elapsed = Double(ProgressiveScatter2D(seed: seed ^ 0x7ac3).point(at: 0).x) * 180
      updateFront(seed)
    }
  }

  private mutating func updateFront(_ seed: UInt64) {
    let index = UInt64(elapsed / 180)
    frontTime = Float(elapsed - Double(index) * 180)
    front = Front(seed: seed, index: index)
    state = Self.sample(frontTime, front)
  }

  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0 else { return }
    seconds = (seconds + dt).truncatingRemainder(dividingBy: 180)
    if let seed {
      // Bound skipped time without iterating over missed fronts or overflowing conversions.
      elapsed = (elapsed + Double(dt)).truncatingRemainder(dividingBy: 180 * 4_294_967_296)
      updateFront(seed)
    } else {
      state = Self.sample(seconds, nil)
    }
  }

  private static func ramp(_ time: Float, _ start: Float, _ end: Float) -> Float {
    let t = max(0, min(1, (time - start) / (end - start)))
    return t * t * (3 - 2 * t)
  }

  // The game authors the curves. Sample on the absolute clock to avoid per-tick rounding.
  private static func key(_ seconds: Float, _ front: Front?) -> EnvironmentWeather {
    let t = front?.phase(seconds) ?? seconds
    let strength = front?.strength ?? 1
    let rain = strength * ramp(t, 15, 41) * (1 - ramp(t, 76, 99))
    let wet = sqrt(strength) * ramp(t, 18, 58) * (1 - ramp(t, 97, 174))
    let wind = front.map { 1.5 + $0.gust * cloud(seconds, $0) } ?? 0
    return EnvironmentWeather(windXCentimetersPerSecond: Int((wind * 100).rounded()), windZCentimetersPerSecond: 0,
      rainPermille: Int((rain * 1000).rounded()), wetnessPermille: Int((wet * 1000).rounded()))!
  }

  private static func sample(_ seconds: Float, _ front: Front?) -> EnvironmentState {
    let ms = Int((seconds * 1000).rounded())
    let start = ms / 250 * 250
    let segment = EnvironmentTransition(startMillisecondOfDay: start, durationMilliseconds: 250,
      from: key(Float(start)/1000, front), to: key(Float(start+250)/1000, front))!
    return segment.sample(elapsedMilliseconds: UInt64(ms-start))
  }

  var rain: Float { Float(state.weather.rainPermille) / 1000 }
  private static func cloud(_ seconds: Float, _ front: Front?) -> Float {
    let t = front?.phase(seconds) ?? seconds
    let density = front.map { 0.34 + 0.66 * $0.strength } ?? 1
    return density * ramp(t, 1, 28) * (1 - ramp(t, 89, 130))
  }
  var cover: Float { Self.cloud(front == nil ? seconds : frontTime, front) }
  var wetness: Float { Float(state.weather.wetnessPermille) / 1000 }

  /// Bind the deterministic authored weather clock to the engine's shared
  /// consequence state. Keep the established wetting/drying curve so fixed
  /// replay, planar reflections and vehicle contact use the same wetness.
  var consequences: WeatherConsequenceState {
    WeatherConsequenceState(rainIntensity: rain, fogDensity: cover * 0.08,
      windSpeedMPS: front == nil ? 1.5 + 4 * cover : Float(state.weather.windXCentimetersPerSecond) / 100,
      puddleWetness: wetness) ?? .clear
  }

  /// Retain the authored clear-day grade. Blend in the engine's denser
  /// airborne mist during showers without adding two full fog layers.
  func regionalExtinction(_ atmosphere: SceneAtmosphere) -> Float {
    let base = atmosphere.extinctionPerMeter * (0.52 + 0.42 * cover)
    return base + 0.25 * max(0, consequences.fogExtinctionPerMeter - base)
  }

  private static let lowland = SceneAtmosphereProfile(
    clear: .init(dayHazeColor: [0.53,0.59,0.60], nightHazeColor: [0.24,0.21,0.23],
                 extinctionPerMeter: 0.0033)!,
    storm: .init(dayHazeColor: [0.43,0.49,0.53], nightHazeColor: [0.17,0.18,0.21],
                 extinctionPerMeter: 0.0048)!)

  func atmosphere(dusk: Float, exposure: Float = 1) -> SceneAtmosphere? {
    Self.lowland.sample(state: state, outdoorExposure: exposure, daylight: 1 - dusk)
  }
}
