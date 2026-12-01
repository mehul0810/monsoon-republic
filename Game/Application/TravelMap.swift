import AegisCore
import Foundation
import MonsoonWorld
import simd

enum TravelMapScale: Int { case region, city }

struct TravelDestination: Equatable {
  let id, name, kind: String
  let point: SIMD2<Float>
  let scale: TravelMapScale

  static let city = CityAddresses.all.map { address in
    let family = CityHouseholds.families.first { $0.address == address.id }
    let kind = family.map { "Home · " + $0.surname + " family" } ?? address.kind.label
    return Self(id: address.id, name: address.name, kind: kind, point: address.approach, scale: .city)
  }.sorted { $0.name < $1.name }

  static let region = RegionalAtlas.stops.map {
    Self(id: "stop/" + $0.name, name: $0.name, kind: "Regional road", point: $0.point, scale: .region)
  } + RegionalHomes.homes.map { home in
    let family = CityHouseholds.regionalFamilies.first { $0.address == home.id }
    return Self(id:home.id,name:(family?.surname ?? "Courtyard") + " home",kind:"Home",point:home.outside,scale:.region)
  } + RegionalShops.shops.map { shop in
    Self(id:shop.id,name:shop.name,kind:"Shop",point:shop.outside,scale:.region)
  } + RegionalFootways.routes.compactMap { route in
    guard !RegionalShops.shops.contains(where: { $0.name == route.name }),
          let point = route.points.last else { return nil }
    return Self(id: "footway/" + route.name, name: route.name, kind: "Footpath", point: point, scale: .region)
  }
}

/// Route geometry doubles as directions in the HUD when the player closes the map.
struct TravelGuidance {
  let destination: TravelDestination
  let path: [SIMD2<Float>]
  private(set) var index: Int = 0
  private let preciseThrough: Int?
  init(destination: TravelDestination, path: [SIMD2<Float>], preciseThrough: Int? = nil) {
    self.destination = destination
    self.path = path
    self.preciseThrough = preciseThrough
  }

  mutating func update(at position: SIMD2<Float>) {
    while index < path.count {
      // Interior turns and the doorway must not be skipped merely because
      // they are close: a wall or furnishing may lie between waypoints.
      let radius: Float = preciseThrough.map { index <= $0 } == true ? 0.45 : 3
      guard simd_distance_squared(position, path[index]) < radius * radius else { break }
      index += 1
    }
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
