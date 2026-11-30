import AegisCore
import simd

typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

struct QuarterVertex {
  var p: V4
  var n: V4
  var uv: SIMD4<Float>
  var tint: V4
  init(_ p: V3, _ n: V3, _ uv: SIMD2<Float>, _ tint: V3) {
    self.p = V4(p, 1)
    self.n = V4(n, 0)
    self.uv = [uv.x, uv.y, 0, 0]
    self.tint = V4(tint, 1)
  }
}

// Game-owned kit for the existing 43 surveyed lots. Sizes and recesses are metres.
struct QuarterStreetscape {
  enum Finish: Int, CaseIterable {
    case plaster = 1
    case asphalt, cement, window, painted, metal, wood, marking
  }
  var batches: [Finish: [QuarterVertex]] = [:]
  mutating func quad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ finish: Finish, _ color: V3) {
    let n = simd_normalize(simd_cross(b - a, c - a))
    let points = [a, b, c, a, c, d]
    batches[finish, default: []] += points.map { p in
      let u: SIMD2<Float> =
        abs(n.y) > 0.7 ? [p.x, p.z] : abs(n.x) > 0.7 ? [p.z, p.y] : [p.x, p.y]
      return QuarterVertex(p, n, u * 0.5, color)
    }
  }
  mutating func box(_ center: V3, _ size: V3, _ f: Finish, _ rgb: V3) {
    let a = center - size * 0.5
    let b = center + size * 0.5
    let p = V3(a.x, a.y, b.z)
    let q = V3(b.x, a.y, b.z)
    let r = V3(a.x, b.y, b.z)
    let s = V3(b.x, a.y, a.z)
    let u = V3(a.x, b.y, a.z)
    let v = V3(b.x, b.y, a.z)
    quad(p, q, b, r, f, rgb)
    quad(s, a, u, v, f, rgb)
    quad(a, p, r, u, f, rgb)
    quad(q, s, v, b, f, rgb)
    quad(u, r, b, v, f, rgb)
    quad(a, s, q, p, f, rgb)
  }
  mutating func wall(_ b: Bounds, _ lo: Float, _ hi: Float, _ f: Finish, _ color: V3) {
    let c = (b.lower + b.upper) * 0.5
    let d = b.upper - b.lower
    box([c.x, (lo + hi) / 2, c.y], [d.x, hi - lo, d.y], f, color)
  }
  init(_ layout: StreetLayout) {
    let curb: V3 = [0.39, 0.365, 0.31]
    let iron: V3 = [0.072, 0.084, 0.085]
    wall(layout.footprint, -0.21, 0, .cement, [0.31, 0.269, 0.201])
    box([0, 0.018, 0], [15.8, 0.036, 250], .asphalt, [0.082, 0.089, 0.089])
    for side: Float in [-1, 1] {
      // Lower the pavement at side streets. Sample the same bevel and curb cuts as the wheels and feet.
      let knots = Set(
        stride(from: -125, through: 125, by: 2).map(Float.init)
          + [-95, -63, 26, 80].flatMap { z in [-4, -3.2, 3.2, 4].map { Float(z) + $0 } }
      ).sorted()
      for (lo, hi) in zip(knots, knots.dropFirst()) {
        func corner(_ x: Float, _ z: Float) -> V3 {
          [side * x, QuarterSession.floor(at: [side * x, z]), z]
        }
        let edges: [Float] = [7.54, 7.76, 9.24, 9.46]
        for (x1, x2) in zip(edges, edges.dropFirst()) {
          quad(
            corner(x1, lo), corner(x1, hi), corner(x2, hi), corner(x2, lo),
            .cement, x1 == 7.54 ? curb * 1.09 : curb)
        }
      }
    }
    for z in stride(from: -122, through: 122, by: 5) {
      box([0, 0.039, Float(z)], [0.088, 0.006, 2.2], .marking, [0.61, 0.49, 0.21])
    }
    for x in stride(from: -6, through: 6, by: 2) {
      box(
        [layout.goal.x + Float(x), 0.045, layout.goal.y], [0.65, 0.008, 1.8], .marking,
        [0.21, 0.56, 0.46])
    }
    let colors: [V3] = [
      [0.58, 0.476, 0.35], [0.43, 0.49, 0.47], [0.58, 0.37, 0.281], [0.49, 0.481, 0.408],
      [0.54, 0.53, 0.45],
    ]
    for (i, b) in layout.buildings.enumerated() {
      if let room = layout.interiors[i] {
        for panel in room.walls { wall(panel, 0, 3.4, .plaster, [0.60, 0.52, 0.39]) }
        wall(room.doorway, 2.85, 3.4, .plaster, [0.60, 0.52, 0.39])
        wall(b, 3.4, 3.56, .cement, [0.38, 0.363, 0.317])
        wall(b, 0, 0.037, .cement, [0.38, 0.32, 0.232])
        // The same low work surface supplies the crouch clearance in QuarterSession.
        wall(
          QuarterSession.shelf, QuarterSession.shelfHeight + 0.038,
          QuarterSession.shelfHeight + 0.114, .wood, [0.31, 0.175, 0.075])
        for leg in QuarterSession.benchLegs {
          wall(leg, 0.038, QuarterSession.shelfHeight + 0.04, .metal, iron)
        }
        let counter = QuarterSession.serviceCounter
        wall(counter, 0.038, 0.94, .wood, [0.23, 0.135, 0.074])
        let counterTop = Bounds(counter.lower - 0.035, counter.upper + 0.035)
        wall(counterTop, 0.94, 1.005, .cement, [0.28, 0.274, 0.237])
        for z: Float in [3.0, 4.0, 5.0, 6.0, 7.0, 8.0] {
          box([counter.lower.x - 0.01, 0.5, z], [0.032, 0.78, 0.038], .wood, [0.15, 0.085, 0.04])
        }
        // Enamel service urn, lid, tap and stacked saucers on the counter.
        func cylinder(_ center: V3, _ radius: Float, _ height: Float, _ finish: Finish, _ color: V3)
        {
          let top = center + V3(0, height, 0)
          for side in 0..<20 {
            let a = Float(side) * (.pi / 10)
            let b = Float(side + 1) * (.pi / 10)
            let r1 = radius * V3(cos(a), 0, sin(a))
            let r2 = radius * V3(cos(b), 0, sin(b))
            quad(center + r1, top + r1, top + r2, center + r2, finish, color)
            let normal = V3(0, 1, 0)
            batches[finish, default: []] += [top, top + r2, top + r1].map {
              QuarterVertex($0, normal, [$0.x, $0.z], color)
            }
          }
        }
        cylinder([20, 1.005, 4.25], 0.228, 0.49, .metal, [0.47, 0.39, 0.23])
        cylinder([20, 1.495, 4.25], 0.239, 0.039, .metal, [0.33, 0.28, 0.17])
        cylinder([20, 1.534, 4.25], 0.047, 0.057, .wood, [0.14, 0.08, 0.048])
        box([19.72, 1.12, 4.25], [0.16, 0.04, 0.043], .metal, iron)
        for i in 0..<4 {
          cylinder(
            [20, 1.005 + 0.022 * Float(i), 5.0], 0.142, 0.017, .painted, [0.72, 0.68, 0.56])
        }
        continue
      }
      let c = (b.lower + b.upper) * 0.5
      let d = b.upper - b.lower
      let levels = 2 + (i * 7 % 4)
      let h = Float(levels) * 2.96 + 0.48
      let side: Float = c.x > 0 ? -1 : 1
      let edge = c.x + side * d.x * 0.5
      let tint = colors[i % colors.count]
      // Core sits behind a pierced street facade. Glass, sill, frames and
      // the back of the reveal occupy distinct depths.
      box([c.x - side * 0.17, h / 2, c.y], [d.x - 0.34, h, d.y], .plaster, tint)
      let bays = max(2, min(8, Int(d.y / 2.75)))
      let bay = d.y / Float(bays)
      let face = edge - side * 0.12
      for level in 0..<levels {
        let base = Float(level) * 2.96
        box([face, base + 0.46, c.y], [0.24, 0.92, d.y], .plaster, tint)
        box([face, base + 2.64, c.y], [0.24, 0.68, d.y], .plaster, tint)
        for j in 0..<bays {
          let z = b.lower.y + (Float(j) + 0.5) * bay
          let opening = min(1.68, bay - 0.32)
          let pier = (bay - opening) / 2
          for sign: Float in [-1, 1] {
            box(
              [face, base + 1.61, z + sign * (bay - pier) * 0.5], [0.24, 1.40, pier], .plaster, tint
            )
          }
          let glassX = edge - side * 0.31
          box([glassX, base + 1.61, z], [0.035, 1.40, opening], .window, [0.16, 0.23, 0.24])
          box([glassX + side * 0.033, base + 1.61, z], [0.045, 1.40, 0.041], .metal, iron)
          box([glassX + side * 0.03, base + 1.96, z], [0.045, 0.035, opening], .metal, iron)
          box([edge + side * 0.055, base + 0.91, z], [0.34, 0.09, opening + 0.16], .cement, curb)
          if (i + j) % 3 == 0 {
            box([edge + side * 0.20, base + 2.36, z], [0.60, 0.12, opening + 0.25], .cement, curb)
          }
        }
      }
      // Stairwell openings and slim rain hoods break up the blank end elevations at lane mouths.
      for end: Float in [-1, 1] {
        let z = c.y + end * d.y / 2
        let x = c.x + side * d.x * 0.22
        for floor in 0..<levels {
          let y = Float(floor) * 2.96 + 2.06
          box([x, y, z + end * 0.017], [1.65, 0.86, 0.05], .metal, iron)
          box([x, y, z + end * 0.054], [1.49, 0.72, 0.044], .window, [0.11, 0.167, 0.177])
          for offset: Float in [-0.48, 0, 0.48] {
            box([x + offset, y, z + end * 0.083], [0.045, 0.72, 0.04], .metal, iron)
          }
          box([x, y + 0.50, z + end * 0.17], [1.91, 0.105, 0.40], .cement, curb)
        }
      }
      // Raised parapet, weather cap, drain downpipe, roof tank and shop shutter.
      box([c.x, h + 0.12, c.y], [d.x + 0.16, 0.24, d.y + 0.16], .cement, curb)
      box([face, h + 0.32, c.y], [0.25, 0.45, d.y + 0.08], .plaster, tint)
      box([edge + side * 0.086, h * 0.5, b.lower.y + 0.23], [0.095, h, 0.095], .metal, iron)
      let shopZ = c.y - bay * 0.42
      box([edge + side * 0.055, 1.10, shopZ], [0.14, 2.20, 1.49], .metal, [0.164, 0.205, 0.192])
      for slat in 0..<16 {
        box(
          [edge + side * 0.14, 0.11 + Float(slat) * 0.134, shopZ], [0.04, 0.024, 1.45], .painted,
          [0.23, 0.259, 0.236])
      }
      if i % 2 == 0 {
        box([c.x, h + 0.80, c.y - 1.5], [2.1, 1.36, 1.74], .painted, [0.135, 0.168, 0.152])
        box([c.x, h + 1.51, c.y - 1.5], [2.2, 0.095, 1.84], .metal, iron)
      }
    }
    for z in [-94, -63, -35, -19, -3, 12, 33, 79, 111] {
      for side: Float in [-1, 1] {
        box([side * 8.92, 2.45, Float(z)], [0.105, 4.54, 0.105], .metal, iron)
        box([side * 8.54, 4.68, Float(z)], [0.84, 0.105, 0.09], .metal, iron)
        box([side * 8.11, 4.62, Float(z)], [0.45, 0.105, 0.235], .painted, [0.63, 0.61, 0.49])
      }
    }
  }
}
