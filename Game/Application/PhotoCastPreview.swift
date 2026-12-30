import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import simd

enum PhotoCastPreview {
  /// The bundled photo cast is now the ordinary regional character lane.
  /// Preserve explicit preview overrides and all nonregional defaults.
  static func isEnabled(environment: [String:String], bundled: Bool, regional: Bool = false) -> Bool {
    environment["MONSOON_PHOTO_CAST"].map { $0 == "1" } ?? (bundled || regional)
  }

  static func isolatesPlayerSaves(environment: [String:String], bundled: Bool) -> Bool {
    bundled || environment["MONSOON_PHOTO_CAST"] == "1"
  }

  private static let processEnvironment = ProcessInfo.processInfo.environment
  private static let bundled = Bundle.main.object(forInfoDictionaryKey:"MonsoonPhotoCast") as? Bool == true
  static func isEnabled(in layout: StreetLayout) -> Bool {
    isEnabled(environment: processEnvironment, bundled: bundled, regional: layout.footprint == RegionalAtlas.bounds)
  }
  static let isolatesPlayerSaves = isolatesPlayerSaves(environment: processEnvironment, bundled: bundled)

  private static let teaAwning: Bounds? = {
    guard let mesh = try? DistrictDecoration.roomAwning(),
          let canopy = try? DistrictDecoration.roomAwningCameraVolume(for:mesh) else { return nil }
    return Bounds([canopy.lower.x,canopy.lower.z],[canopy.upper.x,canopy.upper.z])
  }()

  static func sheltered(_ at: SIMD2<Float>, layout: StreetLayout) -> Bool {
    if KavyaBungalow.isLayout(layout) &&
      (KavyaBungalow.house.contains(at) || KavyaBungalow.verandaRoof.contains(at)) { return true }
    if teaAwning?.contains(at) == true { return true }
    if layout.footprint == RegionalAtlas.bounds {
      // Open market bays have roofs but are represented by obstacle strips.
      if RegionalAtlas.CoastMarket.floor(at: at) != nil { return true }
      if InhabitedRooms.regionalBounds(at: at, layout: layout) != nil || SagarWorkShelter.roof.contains(at) {
        return true
      }
      return SangamStorefront.canopyBounds(RegionalShops.sangam).contains(at)
    }
    if layout.interiors.values.contains(where: { $0.bounds.contains(at) }) { return true }
    let shop = RegionalShops.sangam
    return SangamStorefront.canopyBounds(shop).contains(at)
      && layout.interiors.values.contains(where: { $0.bounds == shop.interior.bounds })
  }
}

/// Wetting belongs to a character, not to the outdoor road material. Passing
/// under a roof cuts exposure immediately and leaves accumulated water to dry.
struct CastClimate {
  // Keep the game’s drying rates while AEGIS integrates the same model
  // exactly over each interval. Shelter changes the rate, never the history.
  private static let outdoors = SceneAtmosphereExposure.Configuration(
    exposureTimeConstantSeconds:1, wettingRatePerSecond:0.23, dryingRatePerSecond:0.039)!
  private static let indoors = SceneAtmosphereExposure.Configuration(
    exposureTimeConstantSeconds:1, wettingRatePerSecond:0.23, dryingRatePerSecond:0.068)!
  private var retained: Double = 0
  var moisture: Float { Float(retained) }
  private(set) var wind = SIMD2<Float>.zero
  private var cloth = DampedResponse3()
  private var billow: Float { min(1,simd_length(cloth.value)) }

  // Only shirt draws receive delayed displacement. Hair keeps the current
  // airflow and legacy characters reserve the fourth channel for a greeting.
  var rigUniforms: SIMD4<Float> { [cloth.value.x,cloth.value.y,moisture,billow] }

  init() {}

  // Combine two observed states for a matched material or groom comparison.
  init(windFrom air: Self, moistureFrom fabric: Self, clothFrom panel: Self? = nil) {
    wind = air.wind
    cloth = (panel ?? air).cloth
    retained = fabric.retained
  }

  mutating func advance(weather: QuarterWeather, covered: Bool, dt: Float, velocity: SIMD2<Float> = .zero) {
    guard dt > 0, velocity.x.isFinite, velocity.y.isFinite,
          var surface = SurfaceMoisture(configuration:covered ? Self.indoors : Self.outdoors,
                                        initialWetness:retained),
          surface.advance(weather:weather.state.weather, exposure:covered ? 0 : 1,
                          seconds:Double(dt)) else { return }
    retained = surface.wetness
    let phase = weather.seconds * (.pi/90)
    let bearing = 0.48 + 0.84*sin(phase)
    let gust = 0.35 + 0.65*(0.5+0.5*sin(phase*7-0.5))
    let force = (0.06+0.74*weather.cover+0.20*weather.rain)*gust*(covered ? 0.075 : 1)
    // In still air loose hair trails the wearer. World-space velocity keeps
    // that direction consistent while strafing or changing camera heading.
    let airflow = SIMD2<Float>(cos(bearing), sin(bearing)) * force - velocity * 0.12
    let desired = airflow / max(1, simd_length(airflow))
    // Sample airflow halfway through each cloth step. A delayed frame
    // must still unload the panel before it billows in the opposite direction.
    // Ordinary 60 Hz updates take one step. Bound catch-up for long absences.
    let duration = min(dt,4)
    let steps = max(1,Int(ceil(min(duration*60,16))))
    let step = duration / Float(steps)
    let half = -expm1(-3 * step)
    for _ in 0..<steps {
      wind += (desired - wind) * half
      let target = SIMD3<Float>(wind,0)*(1-0.62*moisture)
      cloth.advance(toward:target,angularFrequency:14-5*moisture,seconds:step)
      wind += (desired - wind) * half
    }
  }

  var uniforms: SIMD4<Float> { [wind.x,wind.y,moisture,0] }
}

/// Private regional clip controls use their own uniform block so household
/// posture values can never select photo-cast turns or greetings.
struct PhotoCastPosture {
  var turn: Float
  var speed: Float
  var greeting: Float

  var uniform: SIMD4<Float> {
    func bounded(_ value: Float, maximum: Float) -> Float {
      value.isFinite ? min(maximum, max(0, value)) : 0
    }
    return [bounded(turn, maximum: 1), bounded(speed, maximum: 4.2), 1,
            bounded(greeting, maximum: 1)]
  }
}
