import AegisCore
import Foundation
import MonsoonWorld
import simd

enum TravelMapScale: Int { case region, city }

struct TravelDestination: Equatable {
  let id, name, kind: String
  let point: SIMD2<Float>
  let scale: TravelMapScale

  static let city = CityAddresses.all.map {
    Self(id: $0.id, name: $0.name, kind: $0.kind.label, point: $0.approach, scale: .city)
  }.sorted { $0.name < $1.name }

  static let region = RegionalAtlas.stops.map {
    Self(id: "stop/" + $0.name, name: $0.name, kind: "Regional road", point: $0.point, scale: .region)
  } + RegionalFootways.routes.compactMap {
    guard let point = $0.points.last else { return nil }
    return Self(id: "footway/" + $0.name, name: $0.name, kind: "Footpath", point: point, scale: .region)
  }
}

/// Route geometry doubles as directions in the HUD when the player closes the map.
struct TravelGuidance {
  let destination: TravelDestination
  let path: [SIMD2<Float>]
  private(set) var index: Int = 0
  init(destination: TravelDestination, path: [SIMD2<Float>]) {
    self.destination = destination
    self.path = path
  }

  mutating func update(at position: SIMD2<Float>) {
    while index < path.count, simd_distance_squared(position, path[index]) < 3 * 3 { index += 1 }
  }

  func hint(at position: SIMD2<Float>, driving: Bool) -> String {
    let delta = destination.point - position
    let distance = simd_length(delta)
    if distance < 2 { return destination.name + " · Arrived" }
    let onFoot = !driving && index < path.count
    let toward = onFoot ? path[index] - position : delta
    let octant = (Int((atan2(toward.x, -toward.y) / (.pi / 4)).rounded()) + 8) % 8
    let compass = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][octant]
    let metres = distance >= 1000 ? String(format: "%.1f km", distance / 1000) : "\(Int(distance.rounded())) m"
    return "\(destination.name) · \(metres) · \(onFoot ? "Path" : "Bearing") \(compass)"
  }
}
