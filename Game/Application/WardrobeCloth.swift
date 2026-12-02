import simd

/// Bounded hanging-fabric prototype. Coordinates are local metres. This is a
/// position-based sheet, not a complete garment/body or self-collision solver.
struct WardrobeCloth {
  enum Kind: CaseIterable {
    case shirt, trousers, jacket, bra, briefs

    var size: SIMD2<Float> {
      switch self {
      case .shirt: [0.52, 0.65]
      case .trousers: [0.40, 0.88]
      case .jacket: [0.56, 0.72]
      case .bra: [0.34, 0.20]
      case .briefs: [0.32, 0.25]
      }
    }
  }

  struct Sphere {
    let center: SIMD3<Float>
    let radius: Float
    init?(center: SIMD3<Float>, radius: Float) {
      guard center.x.isFinite, center.y.isFinite, center.z.isFinite,
            radius.isFinite, radius > 0, radius <= 2 else { return nil }
      self.center = center; self.radius = radius
    }
  }

  private struct Constraint {
    let a: Int, b: Int
    let length: Float
    let stiffness: Float
  }
  static let columns = 9
  static let rows = 11
  static let fixedStep: Float = 1 / 120
  static let maxSubsteps = 4
  private static let iterations = 5
  private(set) var positions: [SIMD3<Float>]
  private var previous: [SIMD3<Float>]
  private let anchors: [SIMD3<Float>]
  private let constraints: [Constraint]
  private var accumulated: Float = 0
  let kind: Kind

  init(kind: Kind) {
    self.kind = kind
    let w = kind.size.x, h = kind.size.y
    var points: [SIMD3<Float>] = []
    for row in 0..<Self.rows {
      for col in 0..<Self.columns {
        let x = (Float(col) / Float(Self.columns - 1) - 0.5) * w
        let y = -Float(row) / Float(Self.rows - 1) * h
        points.append([x, y, 0])
      }
    }
    positions = points; previous = points; anchors = points
    var edges: [Constraint] = []
    func add(_ a: Int, _ b: Int, _ stiffness: Float) {
      edges.append(Constraint(a: a, b: b, length: simd_distance(points[a], points[b]), stiffness: stiffness))
    }
    for row in 0..<Self.rows {
      for col in 0..<Self.columns {
        let i = row * Self.columns + col
        if col + 1 < Self.columns { add(i, i + 1, 0.95) }
        if row + 1 < Self.rows { add(i, i + Self.columns, 0.95) }
        if row + 1 < Self.rows && col + 1 < Self.columns {
          add(i, i + Self.columns + 1, 0.75)
          add(i + 1, i + Self.columns, 0.75)
        }
        if col + 2 < Self.columns { add(i, i + 2, 0.25) }
        if row + 2 < Self.rows { add(i, i + 2 * Self.columns, 0.25) }
      }
    }
    constraints = edges
  }

  /// A two-sided hanging panel with a garment-specific outline. The panel is an
  /// engineering visualization, not a sewn 3D garment or a wearable asset.
  func renderVertices(origin: SIMD3<Float>, color: SIMD3<Float>) -> [QuarterVertex] {
    func inside(_ x: Float, _ y: Float) -> Bool {
      let a = abs(x)
      switch kind {
      case .shirt, .jacket:
        return y < 0.28 ? a < 0.50 - 0.22 * y : a < 0.33
      case .trousers:
        return a < 0.46 && (y < 0.30 || a > 0.06 + (y - 0.30) * 0.07)
      case .bra:
        return y < 0.75 && a < 0.48 && (y > 0.22 || a > 0.08)
      case .briefs:
        return a < 0.47 - 0.31 * y
      }
    }
    var result: [QuarterVertex] = []
    result.reserveCapacity((Self.rows - 1) * (Self.columns - 1) * 12)
    for row in 0..<(Self.rows - 1) {
      for col in 0..<(Self.columns - 1) {
        let x = (Float(col) + 0.5) / Float(Self.columns - 1) - 0.5
        let y = (Float(row) + 0.5) / Float(Self.rows - 1)
        guard inside(x, y) else { continue }
        let ids = [row * Self.columns + col, row * Self.columns + col + 1,
                   (row + 1) * Self.columns + col + 1, (row + 1) * Self.columns + col]
        let p = ids.map { positions[$0] + origin }
        let cross = simd_cross(p[1] - p[0], p[2] - p[0])
        guard simd_length_squared(cross) > 1e-12 else { continue }
        let n = simd_normalize(cross)
        let uv: [SIMD2<Float>] = [[Float(col),Float(row)], [Float(col+1),Float(row)],
                                  [Float(col+1),Float(row+1)], [Float(col),Float(row+1)]]
        for index in [0,1,2,0,2,3] { result.append(QuarterVertex(p[index], n, uv[index] / 10, color)) }
        for index in [2,1,0,3,2,0] { result.append(QuarterVertex(p[index], -n, uv[index] / 10, color)) }
      }
    }
    return result
  }

  /// Advances at most four fixed steps per call; excess elapsed time is dropped.
  /// Invalid force or collider input leaves the state unchanged.
  mutating func advance(_ elapsed: Float, wind: SIMD3<Float> = .zero, collider: Sphere? = nil) {
    guard elapsed.isFinite, elapsed > 0, wind.x.isFinite, wind.y.isFinite, wind.z.isFinite,
          simd_length_squared(wind) <= 400 else { return }
    accumulated = min(accumulated + elapsed, Self.fixedStep * Float(Self.maxSubsteps))
    var steps = 0
    while accumulated >= Self.fixedStep && steps < Self.maxSubsteps {
      step(wind: wind, collider: collider)
      accumulated -= Self.fixedStep
      steps += 1
    }
  }

  private mutating func step(wind: SIMD3<Float>, collider: Sphere?) {
    let acceleration = SIMD3<Float>(0, -9.81, 0) + wind
    for i in Self.columns..<positions.count {
      let current = positions[i]
      positions[i] = current + (current - previous[i]) * 0.985 + acceleration * (Self.fixedStep * Self.fixedStep)
      previous[i] = current
    }
    for _ in 0..<Self.iterations {
      for edge in constraints {
        let delta = positions[edge.b] - positions[edge.a]
        let distance = simd_length(delta)
        guard distance > 1e-7 else { continue }
        let correction = delta * ((distance - edge.length) / distance * edge.stiffness)
        let aPinned = edge.a < Self.columns, bPinned = edge.b < Self.columns
        if !aPinned && !bPinned { positions[edge.a] += correction * 0.5; positions[edge.b] -= correction * 0.5 }
        else if !aPinned { positions[edge.a] += correction }
        else if !bPinned { positions[edge.b] -= correction }
      }
      if let sphere = collider {
        for i in Self.columns..<positions.count {
          let delta = positions[i] - sphere.center
          let distance = simd_length(delta)
          if distance < sphere.radius {
            let direction: SIMD3<Float> = distance > 1e-7 ? delta / distance : [0, 0, 1]
            positions[i] = sphere.center + direction * sphere.radius
          }
        }
      }
      for i in 0..<Self.columns { positions[i] = anchors[i] }
    }
  }
}

/// Five small hanging garment studies. Work and render data are bounded and
/// active only around the wardrobe; this does not provide wearable garments.
struct WardrobeDisplay {
  private struct Item {
    let origin: SIMD3<Float>
    let color: SIMD3<Float>
    var cloth: WardrobeCloth
  }
  private static let center = SIMD2<Float>(46.3, 7.15)
  static let activeRadius: Float = 8
  private var items: [Item] = [
    Item(origin: [45.16, 1.91, 7.14], color: [0.39, 0.54, 0.52], cloth: WardrobeCloth(kind: .shirt)),
    Item(origin: [45.73, 1.91, 7.14], color: [0.25, 0.29, 0.34], cloth: WardrobeCloth(kind: .trousers)),
    Item(origin: [46.30, 1.91, 7.14], color: [0.52, 0.35, 0.24], cloth: WardrobeCloth(kind: .jacket)),
    Item(origin: [46.86, 1.91, 7.14], color: [0.76, 0.65, 0.59], cloth: WardrobeCloth(kind: .bra)),
    Item(origin: [47.38, 1.91, 7.14], color: [0.60, 0.62, 0.67], cloth: WardrobeCloth(kind: .briefs)),
  ]

  static func isActive(at player: SIMD2<Float>) -> Bool {
    simd_distance_squared(player, center) < activeRadius * activeRadius
  }

  mutating func advance(_ dt: Float, player: SIMD2<Float>, velocity: SIMD2<Float>) {
    guard Self.isActive(at: player), velocity.x.isFinite, velocity.y.isFinite else { return }
    let airflow = min(2, simd_length(velocity) * 0.5)
    for i in items.indices {
      let o = items[i].origin
      let local = SIMD3(player.x - o.x, 1.1 - o.y, player.y - o.z)
      let body = WardrobeCloth.Sphere(center: local, radius: 0.32)
      items[i].cloth.advance(dt, wind: [0, 0, airflow], collider: body)
    }
  }

  func vertices() -> [QuarterVertex] {
    items.flatMap { $0.cloth.renderVertices(origin: $0.origin, color: $0.color) }
  }
}
