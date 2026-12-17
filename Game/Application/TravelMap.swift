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

  static let parkedCarID = "coast/parked-car"
  static let coast: [Self] = {
    let shops = RegionalAtlas.CoastMarket.openShops.enumerated().map { index, x in
      Self(id:"coast/shop-\(index)", name:index == 0 ? "Silk shop" : "Bookshop", kind:"Shop",
           point:[x, RegionalAtlas.CoastMarket.front + 1.1], scale:.region)
    }
    let market = Self(id:"coast/market", name:"Coastal Market", kind:"Promenade",
                      point:[1184, RegionalAtlas.CoastMarket.front + 4], scale:.region)
    return ([market] + shops + region).filter {
      DenseCoast.bounds.contains($0.point, margin:-0.28) && RegionalAtlas.passable($0.point, radius:0.28)
    }
  }()

  static func coastLocations(for session: QuarterSession) -> [Self] {
    // Use the current door position and the same clearance as boarding.
    var places = coast
    if let door = session.parkedCarApproach {
      places.append(Self(id:parkedCarID, name:"Your hatchback", kind:"Driver’s door", point:door, scale:.region))
    }
    return places.filter { destination in
      !session.layout.pedestrianObstacles.contains { $0.contains(destination.point, margin:0.28) }
    }
  }

  /// Keep a connected route intact. Dropping individual out-of-bounds turns
  /// would draw a shortcut across walls. Fall back to a bearing instead.
  static func coastRoute(_ path: [SIMD2<Float>]) -> [SIMD2<Float>] {
    path.allSatisfy { DenseCoast.bounds.contains($0, margin:-0.28) } ? path : []
  }
}

/// Route geometry doubles as directions in the HUD when the player closes the map.
struct TravelGuidance {
  let destination: TravelDestination
  let path: [SIMD2<Float>]
  private(set) var index: Int = 0
  private let preciseThrough: Int?
  private let metresAfterWaypoint: [Float]
  init(destination: TravelDestination, path: [SIMD2<Float>], preciseThrough: Int? = nil) {
    self.destination = destination
    self.path = path
    self.preciseThrough = preciseThrough
    var distances = [Float](repeating:0,count:path.count)
    for i in path.indices.dropLast().reversed() {
      distances[i] = distances[i+1] + simd_distance(path[i],path[i+1])
    }
    metresAfterWaypoint = distances
  }

  mutating func update(at position: SIMD2<Float>) {
    while index < path.count {
      // Interior turns and the doorway must not be skipped merely because
      // they are close: a wall or furnishing may lie between waypoints.
      let precise = destination.scale == .region || preciseThrough.map { index <= $0 } == true
      let radius: Float = precise ? 0.45 : 3
      guard simd_distance_squared(position, path[index]) < radius * radius else { break }
      index += 1
    }
  }

  func hint(at position: SIMD2<Float>, driving: Bool) -> String {
    let delta = destination.point - position
    let directDistance = simd_length(delta)
    let onFoot = !driving && index < path.count
    let toward = onFoot ? path[index] - position : delta
    let distance = onFoot ? simd_length(toward) + metresAfterWaypoint[index] : directDistance
    // A player may take a shortcut or arrive by car with unvisited waypoints.
    // A regional frontage is only 0.7 m outside its wall; require a closer
    // approach if the walking route still has turns to go.
    let door = destination.id == TravelDestination.parkedCarID
    let arrivalRadius: Float = door || (onFoot && destination.scale == .region && distance >= 2) ? 0.55 : 2
    if directDistance < arrivalRadius { return destination.name + " · Arrived" }
    let octant = (Int((atan2(toward.x, -toward.y) / (.pi / 4)).rounded()) + 8) % 8
    let compass = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][octant]
    let metres = distance >= 1000 ? String(format: "%.1f km", distance / 1000) : "\(Int(distance.rounded())) m"
    return "\(destination.name) · \(metres) · \(onFoot ? "Path" : "Bearing") \(compass)"
  }
}
