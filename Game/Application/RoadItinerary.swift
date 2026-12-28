import AegisCore
import Foundation
import MonsoonWorld
import simd

/// A small graph of connected through streets and the surveyed regional road.
/// Use centre lines for directions only. Wheel clearance and right of way
/// always remain with the driving simulation.
enum RoadItinerary {
  typealias Point = SIMD2<Float>
  private struct Edge {
    let a, b: Int
    let span: Point
    let length: Float
    let urban: Bool
  }
  private struct Network {
    var nodes: [Point] = []
    var incident: [[Int]] = []
    var edges: [Edge] = []
    mutating func insert(_ p: Point) -> Int {
      if let index = nodes.firstIndex(of: p) { return index }
      nodes.append(p)
      incident.append([])
      return nodes.count - 1
    }
    mutating func connect(_ from: Point, _ to: Point, urban: Bool) {
      let a = insert(from), b = insert(to)
      guard a != b else { return }
      let span = to - from
      incident[a].append(edges.count)
      incident[b].append(edges.count)
      edges.append(Edge(a: a, b: b, span: span, length: simd_length(span), urban: urban))
    }
  }

  private static let network: Network = {
    var net = Network()
    let columns = (CityPlan.ringRoads + [0]).sorted()
    let rows = CityPlan.avenueCrossings.sorted()
    for x in columns {
      for (a,b) in zip(rows,rows.dropFirst()) { net.connect([x,a],[x,b],urban:true) }
    }
    for z in rows {
      for (a,b) in zip(columns,columns.dropFirst()) { net.connect([a,z],[b,z],urban:true) }
    }
    let road = RegionalAtlas.road.map { Point($0.x,$0.z) }
    for (a,b) in zip(road,road.dropFirst()) {
      // Split the old long city segment at the real street intersections.
      if a.x == CityPlan.bounds.upper.x && b.x == CityPlan.bounds.lower.x {
        net.connect(a,[columns.last!,a.y],urban:true)
        net.connect(b,[columns.first!,b.y],urban:true)
      } else {
        net.connect(a,b,urban:false)
      }
    }
    return net
  }()

  static let streets: [(Point,Point)] = network.edges.map { (network.nodes[$0.a],network.nodes[$0.b]) }

  // A straight instruction may span several city blocks or continue
  // across the city limit. Evaluate its width at the driver's road foot.
  static func reach(foot: Point, span: Point) -> Float {
    if !CityPlan.bounds.contains(foot) { return 6.4 }
    return foot.x == 0 && span.x == 0 ? 8 : 4.5
  }

  /// Snap only when on a known road. Do not direct a driver across an
  /// unverified field or through a building to get back onto the graph.
  static func route(from pose: Pose, to destination: TravelDestination) -> [Point]? {
    let net = network
    guard destination.scale == .region, destination.id.hasPrefix("stop/"),
          let end = net.nodes.firstIndex(of: destination.point),
          pose.position.x.isFinite, pose.position.y.isFinite, pose.heading.isFinite else { return nil }
    let origin = pose.position
    var best: (edge: Edge, foot: Point, score: Float)?
    let facing = pose.forward
    for edge in net.edges {
      let a = net.nodes[edge.a]
      let t = min(1, max(0, simd_dot(origin-a, edge.span) / (edge.length*edge.length)))
      let foot = a + t * edge.span
      let distance = simd_distance(origin, foot)
      guard distance < reach(foot:foot,span:edge.span) else { continue }
      let score = distance + 1.8 * (1 - abs(simd_dot(facing, edge.span) / edge.length))
      if score < (best?.score ?? .infinity) { best = (edge,foot,score) }
    }
    guard let (start,foot,_) = best else { return nil }
    var distance = [Float](repeating: .infinity, count: net.nodes.count)
    var parent = [Int](repeating: -1, count: net.nodes.count)
    var settled = [Bool](repeating: false, count: net.nodes.count)
    let alignment = simd_dot(start.span, facing) / start.length
    let through = start.urban && abs(alignment) > 0.62
      && abs(net.nodes[start.a].x) < 250 && abs(net.nodes[start.b].x) < 250
      && min(simd_distance(foot,net.nodes[start.a]),simd_distance(foot,net.nodes[start.b])) > 4
    for vertex in [start.a,start.b] {
      let length = simd_distance(net.nodes[vertex],foot)
      // Start forward if the city offers a block to go around. At the
      // junction itself the driver is free to choose a different street.
      if through && (alignment > 0 ? vertex == start.a : vertex == start.b) {
        continue
      }
      distance[vertex] = length
    }
    // The fixed network has fewer than 128 junctions. Select by index on
    // ties so a replay never changes streets due to dictionary order.
    for _ in net.nodes.indices {
      var current = -1
      for i in net.nodes.indices where !settled[i] && distance[i].isFinite {
        if current == -1 || distance[i] < distance[current] { current = i }
      }
      guard current >= 0 else { return nil }
      if current == end { break }
      settled[current] = true
      for index in net.incident[current] {
        let edge = net.edges[index]
        if through && edge.a == start.a && edge.b == start.b { continue }
        let next = edge.a == current ? edge.b : edge.a
        guard !settled[next] else { continue }
        let cost = distance[current] + edge.length
        if cost < distance[next] {
          distance[next] = cost
          parent[next] = current
        }
      }
    }
    var reverse = [Point]()
    var cursor = end
    while cursor >= 0 {
      reverse.append(net.nodes[cursor])
      cursor = parent[cursor]
    }
    var points = [foot]
    for step in reverse.reversed() where simd_distance(step, points.last!) > 0.05 {
      if points.count >= 2 {
        let last = points[points.count - 1], before = points[points.count - 2]
        if simd_dot(simd_normalize(last-before),simd_normalize(step-last)) > 0.999999 {
          points.removeLast()
        }
      }
      points.append(step)
    }
    return points
  }
}

/// Map, HUD and replay all use the same polyline. Recompute only after a
/// destination change or a missed turn, never every displayed frame.
struct DrivingDirections {
  private(set) var destination: TravelDestination?
  private(set) var points: [SIMD2<Float>] = []
  private(set) var index = 1
  private var lastAttempt: SIMD2<Float>?

  mutating func track(_ car: Pose, to place: TravelDestination?) {
    let changed = place != destination
    destination = place
    guard let place else {
      points.removeAll(keepingCapacity: true)
      lastAttempt = nil
      index = 1
      return
    }
    if !changed && points.indices.contains(index) {
      while index + 1 < points.count {
        let d = points[index] - car.position
        let outbound = simd_normalize(points[index+1] - points[index])
        let incoming = simd_normalize(points[index] - points[index-1])
        // A lane offset is not a completed turn. Cross the junction plane
        // or actually turn the car before dropping the instruction.
        let passed = simd_dot(-d,incoming) >= 0 && simd_dot(-d,outbound) >= 1.5
        if simd_length(d) > 10 || (!passed && simd_dot(car.forward,outbound) < 0.85) { break }
        index += 1
      }
      let a = points[index-1], span = points[index]-a
      let t = max(0,min(1,simd_dot(car.position-a,span)/simd_length_squared(span)))
      let foot = a + t * span
      if simd_distance(car.position,foot) < RoadItinerary.reach(foot:foot,span:span) { return }
    }
    if !changed, let previous = lastAttempt, points.isEmpty && simd_distance(previous,car.position) < 2 { return }
    lastAttempt = car.position
    let route = RoadItinerary.route(from:car,to:place) ?? []
    // A single foot means the car is already at the destination.
    // Cache it like a failed snap until the car actually moves again.
    points = route.count < 2 ? [] : route
    index = 1
  }

  static func distance(_ metres: Float) -> String {
    metres >= 1000 ? String(format: "%.1f km", metres/1000) : "\(Int(metres.rounded())) m"
  }

  func hint(_ car: Pose) -> String? {
    guard let place = destination else { return nil }
    if simd_distance(car.position, place.point) < 10 { return "\(place.name) · Park safely and stop to exit" }
    guard points.indices.contains(index) else { return nil }
    let a = points[index-1], b = points[index]
    let distance = simd_distance(car.position,b)
    let remaining = points.indices.dropFirst(index+1).reduce(distance) { sum, i in
      sum + simd_distance(points[i-1], points[i])
    }
    let prefix = "\(place.name) · \(Self.distance(remaining))"
    let approaching = simd_normalize(b - a)
    if distance > 12 && simd_dot(approaching, car.forward) < -0.55 {
      return "\(prefix) · Turn around when safe"
    }
    guard index + 1 < points.count else { return "\(prefix) · Follow the road" }
    let leaving = simd_normalize(points[index+1] - b)
    let cross = approaching.x * leaving.y - approaching.y * leaving.x
    let sharp = simd_dot(approaching,leaving) < 0.76
    let direction = cross > 0 ? "right" : "left"
    let action = sharp ? "Turn \(direction)" : "Bear \(direction)"
    return "\(prefix) · \(action)" + (distance <= 9 ? " here" : " in \(Self.distance(distance))")
  }
}
