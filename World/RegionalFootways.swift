import Foundation
import simd

/// Game-authored walking approaches. Coordinates are local metres in the
/// regional X/Z plane; endpoints stay outside the closed destination buildings.
public enum RegionalFootways {
  public struct Route: Sendable {
    public let name: String
    public let points: [SIMD2<Float>]
  }

  /// Paths connect road shoulders to frontages or branch from another path.
  public static let routes: [Route] = {
    func door(_ number: Int) -> SIMD2<Float> {
      let id = String(format: "regional.sangam.courtyard-%02d", number)
      guard let home = RegionalHomes.homes.first(where: { $0.id == id }) else {
        preconditionFailure("Missing Sangam home: \(id)")
      }
      return home.outside
    }
    func home(_ region: String, _ kind: String, _ number: Int) -> SIMD2<Float> {
      let id = String(format: "regional.%@.%@-%02d", region, kind, number)
      guard let result = RegionalHomes.homes.first(where: { $0.id == id }) else {
        preconditionFailure("Missing regional home: \(id)")
      }
      return result.outside
    }
    let westernEast = home("western", "courtyard", 6).x
    let e = door(7), m = door(5), w = door(3), far = door(1)
    let east = SIMD2<Float>(e.x, -1275), middle = SIMD2<Float>(m.x, -1275)
    let west = SIMD2<Float>(w.x, -1275), farWest = SIMD2<Float>(far.x, -1275)
    var result: [Route] = [
    Route(name: "Sangam Station", points: [[734, -1233], [730, -1241], [728, -1253]]),
    Route(name: "Western Courtyards south", points: [[-2106, -1144], [-2115, -1150], [westernEast, -1165], [-2128, -1165], [-2190, -1165], [-2240, -1165]]),
    Route(name: "Western Courtyards north", points: [[-2240, -1165], [-2256, -1165], [-2256, -1210], [-2190, -1210], [-2135, -1210], [westernEast, -1210]]),
    Route(name: "Foothill Homes south", points: [[1566, -1802], [1561, -1809], [1555, -1814], [1530, -1814]]),
    Route(name: "Foothill Homes east", points: [[1555, -1814], [1580, -1814]]),
    Route(name: "Foothill Homes north", points: [[1530, -1814], [1523, -1814], [1523, -1844], [1555, -1844], [1580, -1844]]),
    ]
    result.append(Route(name: "Sangam homes east", points: [[734,-1233],[768,-1233],[768,-1253],[768,RegionalAtlas.sangamShopCenter.y],[768,-1275],east,e]))
    result.append(Route(name: "Sangam Provisions", points: RegionalShops.sangam.approachPath))
    result.append(Route(name: "Sangam homes middle", points: [east,middle,m]))
    result.append(Route(name: "Sangam homes west", points: [middle,west,farWest,far]))
    result.append(Route(name: "Sangam courtyard 03", points: [west,w]))
    for (number, junction) in [(2,farWest), (4,west), (6,middle), (8,east)] {
      let target = door(number)
      result.append(Route(name: "Sangam courtyard \(number)", points: [junction,[target.x,-1275],target]))
    }
    for number in 1...6 {
      let target = home("western", "courtyard", number)
      let lane: Float = number.isMultiple(of: 2) ? -1165 : -1210
      result.append(Route(name: "Western home \(number)", points: [[target.x, lane], target]))
    }
    for number in 1...6 {
      let target = home("foothill", "hut", number)
      let lane: Float = number <= 3 ? -1814 : -1844
      if number == 1 {
        result.append(Route(name: "Foothill home \(number)", points: [[1530,lane], [target.x,lane], target]))
      } else {
        result.append(Route(name: "Foothill home \(number)", points: [[target.x,lane], target]))
      }
    }
    return result
  }()
}

// The regional paths are a small, fixed set of authored segments. Split them at
// junctions once, then insert the two projections for each walking request.
extension RegionalFootways {
  private struct Segment {
    let start, end: SIMD2<Float>
    var direction: SIMD2<Float> { end - start }

    func projection(_ point: SIMD2<Float>) -> (point: SIMD2<Float>, fraction: Float) {
      let d = direction
      let t = max(0, min(1, simd_dot(point - start, d) / simd_length_squared(d)))
      return (start + d * t, t)
    }
  }

  private static let segments: [Segment] = routes.flatMap { route in
    zip(route.points, route.points.dropFirst()).compactMap { a, b in
      simd_distance_squared(a, b) > 0.000001 ? Segment(start: a, end: b) : nil
    }
  }

  /// Project onto the same authored segments used for walking directions.
  public static func clear(_ point: SIMD2<Float>, radius: Float) -> Bool {
    guard point.x.isFinite, point.y.isFinite, radius.isFinite, radius>=0 else { return false }
    return !segments.contains { simd_distance_squared(point,$0.projection(point).point) < radius*radius }
  }

  private static let junctions: [[SIMD2<Float>]] = {
    var cuts = segments.map { [$0.start, $0.end] }
    func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x*b.y - a.y*b.x }
    for i in segments.indices {
      let a = segments[i]
      for j in segments.indices where j > i {
        let b = segments[j]
        // Collinear overlaps and branch endpoints are handled explicitly.
        for point in [a.start, a.end] {
          if simd_distance_squared(b.projection(point).point, point) < 0.000004 { cuts[j].append(point) }
        }
        for point in [b.start, b.end] {
          if simd_distance_squared(a.projection(point).point, point) < 0.000004 { cuts[i].append(point) }
        }
        let divisor = cross(a.direction, b.direction)
        guard abs(divisor) > 0.00001 else { continue }
        let offset = b.start - a.start
        let t = cross(offset, b.direction) / divisor
        let u = cross(offset, a.direction) / divisor
        if (0...1).contains(t), (0...1).contains(u) {
          let intersection = a.start + t * a.direction
          cuts[i].append(intersection)
          cuts[j].append(intersection)
        }
      }
    }
    return cuts
  }()

  /// Returns a shortest route on connected paving when both points are within
  /// the clear width of a path. Unconnected settlements return nil.
  public static func route(from origin: SIMD2<Float>, to destination: SIMD2<Float>) -> [SIMD2<Float>]? {
    guard origin.x.isFinite, origin.y.isFinite, destination.x.isFinite, destination.y.isFinite else { return nil }
    func nearest(_ point: SIMD2<Float>) -> (Int, SIMD2<Float>)? {
      var closest: (Int, SIMD2<Float>, Float)?
      for (index, segment) in segments.enumerated() {
        let projected = segment.projection(point).point
        let distance = simd_distance_squared(projected, point)
        if distance < (closest?.2 ?? .infinity) { closest = (index, projected, distance) }
      }
      // Paving is 0.80 m either side of its center. Leave room for the
      // controller's 0.28 m collision radius.
      guard let (index, projected, distance) = closest, distance <= 0.52 * 0.52 else { return nil }
      return (index, projected)
    }
    guard let (firstSegment, first) = nearest(origin),
          let (lastSegment, last) = nearest(destination) else { return nil }
    var cuts = junctions
    cuts[firstSegment].append(first)
    cuts[lastSegment].append(last)
    var nodes: [SIMD2<Float>] = []
    var edges: [[(Int, Float)]] = []
    func node(_ point: SIMD2<Float>) -> Int {
      if let index = nodes.firstIndex(where: { simd_distance_squared($0, point) < 0.000004 }) { return index }
      nodes.append(point)
      edges.append([])
      return nodes.count - 1
    }
    for (index, segment) in segments.enumerated() {
      let sorted = cuts[index].sorted { segment.projection($0).fraction < segment.projection($1).fraction }
      var previous: Int?
      for point in sorted {
        let current = node(point)
        if let previous, current != previous {
          let length = simd_distance(nodes[previous], nodes[current])
          edges[previous].append((current, length))
          edges[current].append((previous, length))
        }
        previous = current
      }
    }
    let start = node(first), end = node(last)
    var distances = [Float](repeating: .infinity, count: nodes.count)
    var previous = [Int?](repeating: nil, count: nodes.count)
    var visited = [Bool](repeating: false, count: nodes.count)
    distances[start] = 0
    for _ in nodes.indices {
      guard let current = nodes.indices.filter({ !visited[$0] && distances[$0].isFinite })
        .min(by: { distances[$0] < distances[$1] }) else { break }
      if current == end { break }
      visited[current] = true
      for (next, length) in edges[current] where distances[current] + length < distances[next] {
        distances[next] = distances[current] + length
        previous[next] = current
      }
    }
    guard distances[end].isFinite else { return nil }
    var path = [nodes[end]]
    var current = end
    while current != start {
      guard let parent = previous[current] else { return nil }
      current = parent
      path.append(nodes[current])
    }
    path.reverse()
    if simd_distance_squared(origin, path[0]) > 0.000001 { path.insert(origin, at: 0) }
    else { path[0] = origin }
    if simd_distance_squared(destination, path[path.count - 1]) > 0.000001 { path.append(destination) }
    else if path.count > 1 || destination == origin { path[path.count - 1] = destination }
    else { path.append(destination) }
    return path
  }
}
