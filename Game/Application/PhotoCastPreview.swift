import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import simd

enum PhotoCastPreview {
  static func isEnabled(environment: [String:String], bundled: Bool) -> Bool {
    environment["MONSOON_PHOTO_CAST"].map { $0 == "1" } ?? bundled
  }

  static let enabled = isEnabled(environment: ProcessInfo.processInfo.environment,
                                 bundled: Bundle.main.object(forInfoDictionaryKey:"MonsoonPhotoCast") as? Bool == true)

  private static let teaAwning: Bounds? = {
    guard let mesh = try? DistrictDecoration.roomAwning(),
          let canopy = try? DistrictDecoration.roomAwningCameraVolume(for:mesh) else { return nil }
    return Bounds([canopy.lower.x,canopy.lower.z],[canopy.upper.x,canopy.upper.z])
  }()

  static func sheltered(_ at: SIMD2<Float>, layout: StreetLayout) -> Bool {
    if KavyaBungalow.isLayout(layout) &&
      (KavyaBungalow.house.contains(at) || KavyaBungalow.verandaRoof.contains(at)) { return true }
    if teaAwning?.contains(at) == true { return true }
    if layout.interiors.values.contains(where: { $0.bounds.contains(at) }) { return true }
    if layout.footprint == RegionalAtlas.bounds && SagarWorkShelter.roof.contains(at) { return true }
    let shop = RegionalShops.sangam
    return SangamStorefront.canopyBounds(shop).contains(at)
      && layout.interiors.values.contains(where: { $0.bounds == shop.interior.bounds })
  }
}

/// Wetting belongs to a character, not to the outdoor road material. Passing
/// under a roof cuts exposure immediately and leaves accumulated water to dry.
struct CastClimate {
  private(set) var moisture: Float = 0
  private(set) var wind = SIMD2<Float>.zero

  init() {}

  // Combine two observed states for a matched material or groom comparison.
  init(windFrom air: Self, moistureFrom fabric: Self) {
    wind = air.wind
    moisture = fabric.moisture
  }

  mutating func advance(weather: QuarterWeather, covered: Bool, dt: Float, velocity: SIMD2<Float> = .zero) {
    let rain = covered ? 0 : weather.rain
    moisture += dt * (0.23 * rain * (1-moisture) - (covered ? 0.068 : 0.039) * moisture)
    moisture = min(1,max(0,moisture))
    let phase = weather.seconds * (.pi/90)
    let bearing = 0.48 + 0.84*sin(phase)
    let gust = 0.35 + 0.65*(0.5+0.5*sin(phase*7-0.5))
    let force = (0.06+0.74*weather.cover+0.20*weather.rain)*gust*(covered ? 0.075 : 1)
    // In still air loose hair trails the wearer. World-space velocity keeps
    // that direction consistent while strafing or changing camera heading.
    let airflow = SIMD2<Float>(cos(bearing), sin(bearing)) * force - velocity * 0.12
    let desired = airflow / max(1, simd_length(airflow))
    wind += (desired - wind) * min(1, dt * 6)
  }

  var uniforms: SIMD4<Float> { [wind.x,wind.y,moisture,0] }
}
