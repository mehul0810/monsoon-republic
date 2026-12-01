import AegisCore
import MonsoonWorld
import simd

/// Connect an occupied regional room to the authored outdoor footways.
/// Targets are outdoor map destinations.
enum RegionalWalkingDirections {
  private static let clearance: Float = 0.29

  static func route(from start: SIMD2<Float>, to destination: SIMD2<Float>) -> [SIMD2<Float>]? {
    guard start.x.isFinite, start.y.isFinite, destination.x.isFinite, destination.y.isFinite else {
      return nil
    }
    if let home = RegionalHomes.home(at: start) {
      return route(from: start, to: destination, room: home.interior,
                   outside: home.outside, entry: home.entry, aisle: home.aisle, furniture: home.furniture)
    }
    if let shop = RegionalShops.shop(at: start) {
      return route(from: start, to: destination, room: shop.interior,
                   outside: shop.outside, entry: shop.entry, aisle: shop.aisle, furniture: shop.furniture)
    }
    return RegionalFootways.route(from: start, to: destination)
  }

  private static func route(from start: SIMD2<Float>, to destination: SIMD2<Float>,
                            room: StreetInterior, outside: SIMD2<Float>,
                            entry: SIMD2<Float>, aisle: SIMD2<Float>, furniture: [Bounds]) -> [SIMD2<Float>]? {
    guard !room.bounds.contains(destination), furniture.count <= 32,
          let exterior = RegionalFootways.route(from: outside, to: destination) else { return nil }

    // Neighboring building footprints and the actual room walls are blockers.
    // The room footprint itself is replaced by its walls so the door remains open.
    let nearby = RegionalAtlas.sites.map(\.bounds).filter {
      $0 != room.bounds && $0.lower.x <= room.bounds.upper.x + 1
        && $0.upper.x >= room.bounds.lower.x - 1 && $0.lower.y <= room.bounds.upper.y + 1
        && $0.upper.y >= room.bounds.lower.y - 1
    }
    let blockers = nearby + room.walls + furniture
    let pad = clearance + 0.02
    var nodes = [start, outside, entry, aisle]
    for box in furniture {
      let lo = box.lower - SIMD2<Float>(repeating: pad)
      let hi = box.upper + SIMD2<Float>(repeating: pad)
      for corner: SIMD2<Float> in [[lo.x,lo.y], [lo.x,hi.y], [hi.x,lo.y], [hi.x,hi.y]]
        where room.bounds.contains(corner, margin: -clearance) {
        nodes.append(corner)
      }
    }
    var cost = [Float](repeating: .infinity, count: nodes.count)
    var previous = [Int](repeating: -1, count: nodes.count)
    var visited = [Bool](repeating: false, count: nodes.count)
    cost[0] = 0
    for _ in nodes.indices {
      guard let current = nodes.indices.filter({ !visited[$0] && cost[$0].isFinite })
        .min(by: { cost[$0] < cost[$1] }) else { break }
      if current == 1 { break }
      visited[current] = true
      for next in nodes.indices where !visited[next] && next != current {
        guard clear(nodes[current], nodes[next], blockers) else { continue }
        let distance = cost[current] + simd_distance(nodes[current], nodes[next])
        if distance < cost[next] {
          cost[next] = distance
          previous[next] = current
        }
      }
    }
    guard previous[1] >= 0 else { return nil }
    var prefix = [nodes[1]]
    var cursor = 1
    while cursor != 0 {
      cursor = previous[cursor]
      prefix.append(nodes[cursor])
    }
    return Array(prefix.reversed()) + Array(exterior.dropFirst())
  }

  private static func clear(_ start: SIMD2<Float>, _ end: SIMD2<Float>, _ blockers: [Bounds]) -> Bool {
    let length = simd_distance(start, end)
    guard length > 0, !blockers.contains(where: { $0.contains(end, margin: clearance) }) else { return false }
    return FollowCamera.clearDistance(from: start, toward: end, blockers: blockers,
                                      padding: clearance) >= length - 0.0001
  }
}
