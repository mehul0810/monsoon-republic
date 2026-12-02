import Foundation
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

    func widthFactor(_ t: Float) -> Float {
      switch self {
      case .shirt, .jacket:
        if t < 0.20 { return 0.60 + t * 2.0 }
        if t < 0.30 { return 1.0 }
        if t < 0.40 { return 1.0 - (t - 0.30) * 3.0 }
        return self == .jacket ? 0.70 + max(0, t - 0.65) * 0.12 : 0.70
      case .trousers: return 0.94 - min(t, 0.5) * 0.12
      case .bra: return 0.96 - t * 0.10
      case .briefs: return max(0.34, 0.96 - t * 0.62)
      }
    }

    var maximumHalfDepth: Float {
      switch self {
      case .shirt: 0.050
      case .jacket: 0.065
      case .trousers: 0.045
      case .bra: 0.035
      case .briefs: 0.025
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
        let t = Float(row) / Float(Self.rows - 1)
        let x = (Float(col) / Float(Self.columns - 1) - 0.5) * w * kind.widthFactor(t)
        let y = -t * h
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

  /// Smoothed front/back wardrobe studies driven by the same bounded
  /// sheet simulation. Fullness is a static shape offset, not sewn cloth or
  /// independent front/back physics; these cannot be fitted to an avatar.
  func renderVertices(origin: SIMD3<Float>, color: SIMD3<Float>) -> [QuarterVertex] {
    func cellIsPresent(_ col: Int, _ row: Int) -> Bool {
      switch kind {
      case .shirt, .jacket: return !(row == 0 && (col == 3 || col == 4))
      case .trousers: return !(row >= 4 && (col == 3 || col == 4))
      case .bra:
        if row < 2 { return col == 1 || col == 6 }
        if row >= 8 { return false }
        return !(row < 5 && (col == 3 || col == 4))
      case .briefs: return true
      }
    }
    func thickness(_ u: Float, _ t: Float) -> Float {
      let depth = kind.maximumHalfDepth
      let transverse = max(0, 1 - abs(2 * u - 1))
      return depth * sqrt(transverse) * sin(.pi * min(1, max(0, t)))
    }
    func point(_ col: Int, _ row: Int, side: Float) -> SIMD3<Float> {
      let u = Float(col) / Float(Self.columns - 1)
      let t = Float(row) / Float(Self.rows - 1)
      let index = row * Self.columns + col
      let p = positions[index]
      // The simulated control grid already carries the garment outline.
      // Both render faces share its deformation and add bounded visual depth.
      return origin + SIMD3(p.x, p.y, p.z + side * thickness(u, t))
    }
    func tint(_ col: Int, _ row: Int) -> SIMD3<Float> {
      let hem = row >= Self.rows - 2 ? Float(0.88) : 1
      let seam: Float = kind == .jacket && (col == 3 || col == 5) ? 0.80 : 1
      return color * (hem * seam)
    }
    var result: [QuarterVertex] = []
    result.reserveCapacity((Self.rows - 1) * (Self.columns - 1) * 12)
    for row in 0..<(Self.rows - 1) {
      for col in 0..<(Self.columns - 1) {
        guard cellIsPresent(col, row) else { continue }
        let grid = [(col,row),(col+1,row),(col+1,row+1),(col,row+1)]
        let uv: [SIMD2<Float>] = [[Float(col),Float(row)], [Float(col+1),Float(row)],
                                  [Float(col+1),Float(row+1)], [Float(col),Float(row+1)]]
        for side: Float in [-1, 1] {
          let p = grid.map { point($0.0, $0.1, side: side) }
          let cross = simd_cross(p[1] - p[0], p[2] - p[0])
          guard simd_length_squared(cross) > 1e-12 else { continue }
          let n = simd_normalize(cross) * -side
          let winding = side < 0 ? [0,1,2,0,2,3] : [2,1,0,3,2,0]
          for i in winding {
            result.append(QuarterVertex(p[i], n, uv[i] / 10,
                                        tint(grid[i].0, grid[i].1)))
          }
        }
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
          let conservativeRadius = sphere.radius + kind.maximumHalfDepth
          if distance < conservativeRadius {
            let direction: SIMD3<Float> = distance > 1e-7 ? delta / distance : [0, 0, 1]
            positions[i] = sphere.center + direction * conservativeRadius
          }
        }
      }
      for i in 0..<Self.columns { positions[i] = anchors[i] }
    }
  }
}

/// Hanging garment studies. Work and render data are bounded and
/// active only around the wardrobe; this does not provide wearable garments.
struct WardrobeDisplay {
  private struct Item {
    let origin: SIMD3<Float>
    let color: SIMD3<Float>
    var cloth: WardrobeCloth
  }
  // Copies may fork into different simulations. A fresh token on each active
  // update keeps the renderer cache correct across resets and copied sessions.
  private(set) var renderKey = UUID()
  private static let center = SIMD2<Float>(44.5, 3.65)
  static let activeRadius: Float = 8
  private var items: [Item] = [
    Item(origin: [43.36, 1.91, 3.66], color: [0.56, 0.58, 0.46], cloth: WardrobeCloth(kind: .shirt)),
    Item(origin: [43.63, 1.91, 3.52], color: [0.78, 0.75, 0.68], cloth: WardrobeCloth(kind: .shirt)),
    Item(origin: [43.93, 1.91, 3.66], color: [0.31, 0.32, 0.29], cloth: WardrobeCloth(kind: .trousers)),
    Item(origin: [44.50, 1.91, 3.66], color: [0.58, 0.56, 0.48], cloth: WardrobeCloth(kind: .jacket)),
    Item(origin: [45.06, 1.91, 3.66], color: [0.76, 0.65, 0.59], cloth: WardrobeCloth(kind: .bra)),
    Item(origin: [45.58, 1.91, 3.66], color: [0.60, 0.62, 0.57], cloth: WardrobeCloth(kind: .briefs)),
  ]

  static func isActive(at player: SIMD2<Float>) -> Bool {
    simd_distance_squared(player, center) < activeRadius * activeRadius
  }

  mutating func advance(_ dt: Float, player: SIMD2<Float>, velocity: SIMD2<Float>,
                        facing: Float = .pi, chestHeight: Float = 1.38) {
    guard Self.isActive(at: player), velocity.x.isFinite, velocity.y.isFinite,
          facing.isFinite, chestHeight.isFinite, (0...4).contains(chestHeight) else { return }
    // A bounded chest proxy follows heading and approximate posture. It is not
    // derived from the animated body mesh or an accurate body collider.
    let forward = SIMD2<Float>(sin(facing), -cos(facing))
    let proxy = player + forward * 0.14
    let speed = simd_length(velocity)
    let airflow = speed > 1e-5 ? -velocity * min(0.5, 2 / speed) : .zero
    for i in items.indices {
      let o = items[i].origin
      let local = SIMD3(proxy.x - o.x, chestHeight - o.y, proxy.y - o.z)
      let body = WardrobeCloth.Sphere(center: local, radius: 0.36)
      items[i].cloth.advance(dt, wind: [airflow.x, 0, airflow.y], collider: body)
    }
    renderKey = UUID()
  }

  var maximumVertexCount: Int {
    // Two triangles on both faces of every cloth cell.
    items.count * (WardrobeCloth.columns - 1) * (WardrobeCloth.rows - 1) * 12
  }

  func vertices() -> [QuarterVertex] {
    items.flatMap { $0.cloth.renderVertices(origin: $0.origin, color: $0.color) }
  }
}
