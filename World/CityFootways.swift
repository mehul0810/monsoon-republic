import AegisCore
import simd

/// A bounded, city-local pedestrian network. Construct once and retain it while
/// the layout is unchanged; moving actors and vehicles need separate avoidance.
public struct CityFootways: Sendable {
    public struct Segment: Sendable {
        public let start, end: SIMD2<Float>
    }
    /// Shared by city UI, commute planning and scenery for the checked-in city.
    public static let shared: CityFootways? = {
        guard let layout = try? DistrictLayout.loadQuarter() else { return nil }
        return CityFootways(layout: layout)
    }()
    private static let lower = -249
    private static let side = 499
    private static let count = side * side
    // Includes the walking controller's 0.28 m radius and a 0.10 m margin.
    private static let clearance: Float = 0.38
    // Prefer pavement edges and intersections. The old quarter and the outer
    // district have different road widths; this is a route cost, not collision.
    private static func roadAxes(_ p: SIMD2<Float>) -> (Bool, Bool) {
        let vertical = abs(p.x) <= 7.9 || CityPlan.ringRoads.contains { abs(p.x - $0) <= 4 }
            || [-65 as Float, 65].contains { abs(p.x - $0) <= 3.1 }
        let horizontal = CityPlan.ringRoads.contains { abs(p.y - $0) <= 3.5 }
            || (abs(p.x) >= 9.46 && CityPlan.crossings.contains { abs(p.y - $0) <= 3.5 })
        return (vertical, horizontal)
    }
    public static func isCrossing(at p: SIMD2<Float>) -> Bool {
        let (v, h) = roadAxes(p); return v && h
    }
    private static func nearRoadEdge(_ p: SIMD2<Float>, distance: Float) -> Bool {
        abs(abs(p.x) - 7.9) <= distance
            || CityPlan.ringRoads.contains { abs(abs(p.x - $0) - 4) <= distance || abs(abs(p.y - $0) - 3.5) <= distance }
            || [-65 as Float, 65].contains { abs(abs(p.x - $0) - 3.1) <= distance }
            || (abs(p.x) >= 9.46 && CityPlan.crossings.contains { abs(abs(p.y - $0) - 3.5) <= distance })
    }
    private static func roadCost(_ p: SIMD2<Float>) -> Int {
        let (vertical, horizontal) = roadAxes(p)
        if vertical || horizontal { return vertical && horizontal ? 3 : 9 }
        return nearRoadEdge(p, distance: 3) ? 1 : 3
    }
    private struct Heap {
        var data = [(Int, Int)]()
        mutating func push(_ node: Int, _ cost: Int) {
            data.append((node, cost)); var i = data.count - 1
            while i > 0 { let p = (i - 1) / 2; if data[p].1 <= cost { break }; data.swapAt(i, p); i = p }
        }
        mutating func pop() -> (Int, Int)? {
            guard !data.isEmpty else { return nil }
            data.swapAt(0, data.count - 1); let result = data.removeLast()
            var i = 0
            while i * 2 + 1 < data.count {
                let l = i * 2 + 1, r = l + 1
                let j = r < data.count && data[r].1 < data[l].1 ? r : l
                if data[i].1 <= data[j].1 { break }; data.swapAt(i, j); i = j
            }
            return result
        }
    }
    private let obstacles: [Bounds]
    private let interiors: [StreetInterior]
    private let blocked: [Bool]
    private let weights: [UInt8]
    private let parent: [Int32]
    private let network: [Bool]
    public let walkways: [Segment]

    /// Outside the +Z lot frontage, clear of its collision footprint. This is
    /// an exterior arrival point; it does not imply an enterable interior.
    public static func frontageDoorX(for lot: CityPlan.Lot) -> Float {
        let industrial = lot.use == .mill || lot.use == .emergency || lot.use == .depot
        let width = lot.bounds.upper.x - lot.bounds.lower.x
        let bays = max(3, Int(width / (industrial ? 6 : 4.2)))
        let pitch = (width - 1.4) / Float(bays)
        return lot.bounds.lower.x + 0.7 + (Float(bays / 2) + 0.5) * pitch
    }
    public static func approach(for lot: CityPlan.Lot) -> SIMD2<Float> {
        [frontageDoorX(for: lot), lot.bounds.upper.y + 0.70]
    }
    private static func point(_ id: Int) -> SIMD2<Float> {
        [Float(id % side + lower), Float(id / side + lower)]
    }
    private static func index(_ x: Int, _ z: Int) -> Int? {
        let x = x - lower, z = z - lower
        guard (0..<side).contains(x), (0..<side).contains(z) else { return nil }
        return z * side + x
    }
    private static func neighbors(_ id: Int) -> [Int] {
        let x = id % side, z = id / side
        var out = [Int]()
        if x > 0 { out.append(id - 1) }
        if x + 1 < side { out.append(id + 1) }
        if z > 0 { out.append(id - side) }
        if z + 1 < side { out.append(id + side) }
        return out
    }
    private static func segmentClear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ obstacles: [Bounds],
                                     margin: Float = clearance) -> Bool {
        for box in obstacles {
            let lo = box.lower - SIMD2<Float>(repeating: margin)
            let hi = box.upper + SIMD2<Float>(repeating: margin)
            var enter: Float = 0, exit: Float = 1
            for axis in 0..<2 {
                let d = b[axis] - a[axis]
                if abs(d) < 0.000001 {
                    if a[axis] < lo[axis] || a[axis] > hi[axis] { enter = 2; break }
                } else {
                    let t0 = (lo[axis] - a[axis]) / d, t1 = (hi[axis] - a[axis]) / d
                    enter = max(enter, min(t0, t1)); exit = min(exit, max(t0, t1))
                }
            }
            if enter <= exit { return false }
        }
        return true
    }
    private static func nearest(_ p: SIMD2<Float>, blocked: [Bool], obstacles: [Bounds]) -> Int? {
        guard p.x.isFinite, p.y.isFinite, CityPlan.bounds.contains(p, margin: -clearance) else { return nil }
        var best: (Int, Float)?
        let x = Int(p.x.rounded()), z = Int(p.y.rounded())
        for dz in -2...2 { for dx in -2...2 {
            guard let id = index(x + dx, z + dz), !blocked[id] else { continue }
            let q = point(id), distance = simd_distance_squared(p, q)
            if distance < (best?.1 ?? .infinity), segmentClear(p, q, obstacles) { best = (id, distance) }
        }}
        return best?.0
    }
    public init(layout: StreetLayout) {
        // The exterior network must not cut across open interiors merely
        // because their walls have doorways. Egress is planned separately.
        let obstacles = layout.buildings.filter {
            $0.upper.x >= -250 && $0.lower.x <= 250 && $0.upper.y >= -250 && $0.lower.y <= 250
        }
        self.obstacles = obstacles
        self.interiors = Array(layout.interiors.values)
        var blocked = [Bool](repeating: false, count: Self.count)
        for b in obstacles {
            // Clamp in Float before integer conversion: a finite world-space
            // obstacle can be much larger than the bounded city grid.
            let x0 = Int(ceil(max(Float(Self.lower), b.lower.x - Self.clearance - 0.5)))
            let x1 = Int(floor(min(Float(-Self.lower), b.upper.x + Self.clearance + 0.5)))
            let z0 = Int(ceil(max(Float(Self.lower), b.lower.y - Self.clearance - 0.5)))
            let z1 = Int(floor(min(Float(-Self.lower), b.upper.y + Self.clearance + 0.5)))
            if x0 <= x1 && z0 <= z1 {
                for z in z0...z1 { for x in x0...x1 { blocked[Self.index(x, z)!] = true } }
            }
        }
        self.blocked = blocked
        let weights = (0..<Self.count).map { UInt8(Self.roadCost(Self.point($0))) }
        self.weights = weights
        var parent = [Int32](repeating: -1, count: Self.count)
        var cost = [Int](repeating: .max, count: Self.count)
        var heap = Heap()
        if let start = Self.nearest([0, 26], blocked: blocked, obstacles: obstacles) {
            parent[start] = Int32(start); cost[start] = 0; heap.push(start, 0)
        }
        while let (id, current) = heap.pop() {
            if current != cost[id] { continue }
            for n in Self.neighbors(id) where !blocked[n] {
                let nextCost = current + Int(weights[n])
                if nextCost < cost[n] {
                    cost[n] = nextCost; parent[n] = Int32(id); heap.push(n, nextCost)
                }
            }
        }
        self.parent = parent
        var network = [Bool](repeating: false, count: Self.count)
        for lot in CityPlan.lots {
            guard var id = Self.nearest(Self.approach(for: lot), blocked: blocked, obstacles: obstacles), parent[id] >= 0 else { continue }
            while !network[id] {
                network[id] = true
                let next = Int(parent[id]); if next == id { break }; id = next
            }
        }
        // Link the approaches to existing road-edge footways in both directions.
        // This gives adjacent destinations local loops instead of forcing a
        // return to the central tree root.
        for id in 0..<Self.count where !blocked[id] && parent[id] >= 0 {
            let p = Self.point(id)
            if weights[id] == 1 && Self.nearRoadEdge(p, distance: 1.5) { network[id] = true }
        }
        // Short local connectors keep nearby destinations connected without
        // forcing a trip through the distant central trunk. Reject blocked
        // connectors and long stretches down a carriageway.
        let destinations = CityPlan.lots.compactMap { Self.nearest(Self.approach(for: $0), blocked: blocked, obstacles: obstacles) }
        func localPath(_ a: Int, _ b: Int, xFirst: Bool) -> [Int]? {
            var x = a % Self.side, z = a / Self.side
            let tx = b % Self.side, tz = b / Self.side
            var path = [a], roadRun = 0
            func append(_ id: Int) -> Bool {
                if blocked[id] { return false }
                if weights[id] == 9 { roadRun += 1 } else { roadRun = 0 }
                if roadRun > 18 { return false }
                path.append(id); return true
            }
            for axis in (xFirst ? [0, 1] : [1, 0]) {
                if axis == 0 {
                    while x != tx { x += x < tx ? 1 : -1; if !append(z * Self.side + x) { return nil } }
                } else {
                    while z != tz { z += z < tz ? 1 : -1; if !append(z * Self.side + x) { return nil } }
                }
            }
            return path
        }
        for i in destinations.indices {
            for j in destinations.indices where j > i {
                let a = destinations[i], b = destinations[j]
                if simd_distance_squared(Self.point(a), Self.point(b)) > 75 * 75 { continue }
                for xFirst in [false, true] {
                    if let path = localPath(a, b, xFirst: xFirst) { for id in path { network[id] = true } }
                }
            }
        }
        // A clear L-shaped line can be blocked by the destination's own
        // footprint. Connect each lot to its closest neighbour with a bounded
        // local A* detour, retaining the same road preferences and clearance.
        for a in destinations {
            guard let b = destinations.filter({ $0 != a }).min(by: {
                simd_distance_squared(Self.point(a), Self.point($0)) < simd_distance_squared(Self.point(a), Self.point($1))
            }) else { continue }
            let ax = a % Self.side, az = a / Self.side, bx = b % Self.side, bz = b / Self.side
            let minX = max(0, min(ax, bx) - 30), maxX = min(Self.side - 1, max(ax, bx) + 30)
            let minZ = max(0, min(az, bz) - 30), maxZ = min(Self.side - 1, max(az, bz) + 30)
            func estimate(_ id: Int) -> Int { abs(id % Self.side - bx) + abs(id / Self.side - bz) }
            var score = [Int](repeating: .max, count: Self.count)
            var prior = [Int32](repeating: -1, count: Self.count)
            var open = Heap(); score[a] = 0; prior[a] = Int32(a); open.push(a, estimate(a))
            var visits = 0
            while let (id, f) = open.pop(), visits < 15000 {
                if score[id] == .max || f != score[id] + estimate(id) { continue }
                visits += 1
                if id == b { break }
                for n in Self.neighbors(id) where !blocked[n] {
                    let x = n % Self.side, z = n / Self.side
                    if x < minX || x > maxX || z < minZ || z > maxZ { continue }
                    let next = score[id] + Int(weights[n])
                    if next < score[n] { score[n] = next; prior[n] = Int32(id); open.push(n, next + estimate(n)) }
                }
            }
            if prior[b] >= 0 {
                var cursor = b
                while cursor != a { network[cursor] = true; cursor = Int(prior[cursor]) }
                network[a] = true
            }
        }
        self.network = network
        // Collapse adjacent footway edges into bounded strips.
        var segments = [Segment]()
        for vertical in [false, true] {
            for fixed in 0..<Self.side {
                var run: Int? = nil
                for moving in 0..<Self.side {
                    let id = vertical ? moving * Self.side + fixed : fixed * Self.side + moving
                    let next = vertical ? id + Self.side : id + 1
                    let edge = moving + 1 < Self.side && network[id] && network[next]
                        && weights[id] < 9 && weights[next] < 9

                    if edge && run == nil { run = moving }
                    if !edge, let start = run {
                        let a = vertical ? start * Self.side + fixed : fixed * Self.side + start
                        segments.append(Segment(start: Self.point(a), end: Self.point(id)))
                        run = nil
                    }
                }
            }
        }
        walkways = segments
    }
    /// Returns nil for invalid or disconnected points. Routes contain bounded
    /// compressed grid steps; callers must handle live blockers and replanning.
    public func route(from: SIMD2<Float>, to: SIMD2<Float>, interiorObstacles: [Bounds] = []) -> [SIMD2<Float>]? {
        guard from.x.isFinite, from.y.isFinite, to.x.isFinite, to.y.isFinite else { return nil }
        if let room = interiors.first(where: { $0.bounds.contains(from) }) {
            guard interiorObstacles.count <= 32 else { return nil }
            let knownFurniture = CityInteriors.room(at: from)?.furniture ?? []
            let furniture = (knownFurniture + interiorObstacles).filter { item in
                item.lower.x <= room.bounds.upper.x && item.upper.x >= room.bounds.lower.x
                  && item.lower.y <= room.bounds.upper.y && item.upper.y >= room.bounds.lower.y
            }
            guard furniture.count <= 32 else { return nil }
            let center = (room.doorway.lower + room.doorway.upper) / 2
            let outside: SIMD2<Float>
            switch room.facing {
            case .lowX: outside = [room.bounds.lower.x - 0.7, center.y]
            case .highX: outside = [room.bounds.upper.x + 0.7, center.y]
            case .lowZ: outside = [center.x, room.bounds.lower.y - 0.7]
            case .highZ: outside = [center.x, room.bounds.upper.y + 0.7]
            }
            // Visibility graph around expanded furniture corners. The exterior
            // footprints remain blockers, except this room uses its true walls.
            let blockers = obstacles.filter { b in
                b != room.bounds && b.lower.x <= room.bounds.upper.x + 1
                  && b.upper.x >= room.bounds.lower.x - 1 && b.lower.y <= room.bounds.upper.y + 1
                  && b.upper.y >= room.bounds.lower.y - 1
            } + room.walls + furniture
            // Furniture anchors are authored for the controller's 0.28 m
            // radius; keep a small numerical margin without excluding them.
            let roomMargin: Float = 0.29
            let pad = roomMargin + 0.02
            var nodes = [from, outside]
            for box in furniture {
                let lo = box.lower - SIMD2<Float>(repeating: pad)
                let hi = box.upper + SIMD2<Float>(repeating: pad)
                for p: SIMD2<Float> in [[lo.x,lo.y], [lo.x,hi.y], [hi.x,lo.y], [hi.x,hi.y]]
                    where room.bounds.contains(p, margin: -roomMargin) {
                    nodes.append(p)
                }
            }
            var distance = [Float](repeating: .infinity, count: nodes.count)
            var previous = [Int](repeating: -1, count: nodes.count)
            var visited = [Bool](repeating: false, count: nodes.count)
            distance[0] = 0
            for _ in nodes.indices {
                guard let current = nodes.indices.filter({ !visited[$0] && distance[$0].isFinite })
                    .min(by: { distance[$0] < distance[$1] }) else { break }
                if current == 1 { break }
                visited[current] = true
                for next in nodes.indices where !visited[next] && next != current {
                    guard Self.segmentClear(nodes[current], nodes[next], blockers, margin: roomMargin) else { continue }
                    let cost = distance[current] + simd_distance(nodes[current], nodes[next])
                    if cost < distance[next] { distance[next] = cost; previous[next] = current }
                }
            }
            guard previous[1] >= 0, !interiors.contains(where: { $0.bounds.contains(outside) }),
                  let exterior = route(from: outside, to: to) else { return nil }
            var prefix = [nodes[1]], cursor = 1
            while cursor != 0 { cursor = previous[cursor]; prefix.append(nodes[cursor]) }
            return Array(prefix.reversed()) + Array(exterior.dropFirst())
        }
        guard let a = Self.nearest(from, blocked: blocked, obstacles: obstacles),
              let b = Self.nearest(to, blocked: blocked, obstacles: obstacles), parent[a] >= 0, parent[b] >= 0 else { return nil }
        if simd_distance_squared(from, to) < 0.000001 { return [from] }
        func attach(_ start: Int) -> [Int]? {
            var prior = [Int32](repeating: -1, count: Self.count)
            var q = [start]; prior[start] = Int32(start); var i = 0
            while i < q.count {
                let id = q[i]; i += 1
                if network[id] {
                    var path = [id], cursor = id
                    while cursor != start { cursor = Int(prior[cursor]); path.append(cursor) }
                    return path.reversed()
                }
                for n in Self.neighbors(id) where !blocked[n] && prior[n] < 0 {
                    prior[n] = Int32(id); q.append(n)
                }
            }
            return nil
        }
        guard let left = attach(a), let right = attach(b), let first = left.last, let last = right.last else { return nil }
        var prior = [Int32](repeating: -1, count: Self.count)
        var cost = [Int](repeating: .max, count: Self.count)
        func estimate(_ id: Int) -> Int {
            abs(id % Self.side - last % Self.side) + abs(id / Self.side - last / Self.side)
        }
        var heap = Heap(); heap.push(first, estimate(first)); cost[first] = 0; prior[first] = Int32(first)
        while let (id, priority) = heap.pop() {
            if cost[id] == .max || priority != cost[id] + estimate(id) { continue }
            if id == last { break }
            for n in Self.neighbors(id) where network[n] {
                let next = cost[id] + Int(weights[n])
                if next < cost[n] { cost[n] = next; prior[n] = Int32(id); heap.push(n, next + estimate(n)) }
            }
        }
        guard prior[last] >= 0 else { return nil }
        var middle = [last], cursor = last
        while cursor != first { cursor = Int(prior[cursor]); middle.append(cursor) }
        let ids = left + middle.reversed().dropFirst() + right.reversed().dropFirst()
        var result = [SIMD2<Float>]()
        for point in [from] + ids.map(Self.point) + [to] {
            if let last = result.last, simd_distance_squared(last, point) < 0.000001 { continue }
            while result.count >= 2 {
                let a = result[result.count - 2], b = result[result.count - 1]
                let u = b - a, v = point - b
                if abs(u.x * v.y - u.y * v.x) > 0.0001 || simd_dot(u, v) < 0 { break }
                result.removeLast()
            }
            result.append(point)
        }
        return result
    }
}
