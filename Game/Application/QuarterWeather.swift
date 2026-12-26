import AegisCore
import Foundation

/// One repeatable monsoon shower. The road stays wet after the falling rain clears.
struct QuarterWeather {
  private(set) var seconds: Float = 0
  private(set) var state = sample(0)

  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0 else { return }
    seconds = (seconds + dt).truncatingRemainder(dividingBy: 180)
    state = Self.sample(seconds)
  }

  private static func ramp(_ time: Float, _ start: Float, _ end: Float) -> Float {
    let t = max(0, min(1, (time - start) / (end - start)))
    return t * t * (3 - 2 * t)
  }

  // The game authors the curves. Sample on the absolute clock to avoid per-tick rounding.
  private static func key(_ t: Float) -> EnvironmentWeather {
    let rain = ramp(t, 15, 41) * (1 - ramp(t, 76, 99))
    let wet = ramp(t, 18, 58) * (1 - ramp(t, 97, 174))
    return EnvironmentWeather(windXCentimetersPerSecond: 0, windZCentimetersPerSecond: 0,
      rainPermille: Int((rain * 1000).rounded()), wetnessPermille: Int((wet * 1000).rounded()))!
  }

  private static func sample(_ seconds: Float) -> EnvironmentState {
    let ms = Int((seconds * 1000).rounded())
    let start = ms / 250 * 250
    let segment = EnvironmentTransition(startMillisecondOfDay: start, durationMilliseconds: 250,
      from: key(Float(start)/1000), to: key(Float(start+250)/1000))!
    return segment.sample(elapsedMilliseconds: UInt64(ms-start))
  }

  var rain: Float { Float(state.weather.rainPermille) / 1000 }
  var cover: Float { Self.ramp(seconds, 1, 28) * (1 - Self.ramp(seconds, 89, 130)) }
  var wetness: Float { Float(state.weather.wetnessPermille) / 1000 }

  /// Bind the deterministic authored weather clock to the engine's shared
  /// consequence state. Keep the established wetting/drying curve so fixed
  /// replay, planar reflections and vehicle contact use the same wetness.
  var consequences: WeatherConsequenceState {
    WeatherConsequenceState(rainIntensity: rain, fogDensity: cover * 0.08,
      windSpeedMPS: 1.5 + 4 * cover, puddleWetness: wetness) ?? .clear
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
