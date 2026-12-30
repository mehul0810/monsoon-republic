import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Narrow, terrain-following pedestrian paving; the existing collision surface
  /// remains authoritative. Midpoint ownership emits each small strip once.
  mutating func appendFootways(_ sector: RegionalAtlas.Sector) {
    let origin = sector.lower, size = RegionalAtlas.sectorSize
    let zebra = Self.stationZebra.map { (lower: $0.lower, upper: $0.upper) }
    let cement = V3(0.38,0.35,0.29)
    for route in RegionalFootways.routes {
      let points = route.points
      func normal(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
        let d = simd_normalize(b - a)
        return [-d.y, d.x]
      }
      func join(_ index: Int) -> SIMD2<Float> {
        if index == 0 { return normal(points[0], points[1]) * 0.80 }
        if index == points.count - 1 { return normal(points[index - 1], points[index]) * 0.80 }
        let before = normal(points[index - 1], points[index])
        let after = normal(points[index], points[index + 1])
        let sum = before + after
        guard simd_length_squared(sum) > 0.001 else { return after * 0.80 }
        let miter = simd_normalize(sum)
        return miter * (0.80 / max(0.4, simd_dot(miter, after)))
      }
      for i in 0..<(points.count - 1) {
        let a = points[i], b = points[i + 1], delta = b - a
        // Midpoints outside this sector cannot own a strip.
        guard max(a.x, b.x) >= origin.x, min(a.x, b.x) < origin.x + size,
          max(a.y, b.y) >= origin.y, min(a.y, b.y) < origin.y + size else { continue }
        let length = simd_length(delta)
        guard length > 0.001 else { continue }
        let firstSide = join(i), lastSide = join(i + 1)
        let pieces = Int(ceil(length / 1.0))
        for j in 0..<pieces {
          let lo = Float(j) / Float(pieces), hi = Float(j + 1) / Float(pieces)
          let mid = a + delta * ((lo + hi) * 0.5)
          guard mid.x >= origin.x, mid.x < origin.x + size,
            mid.y >= origin.y, mid.y < origin.y + size else { continue }
          if RegionalAtlas.sangamCrossing.contains(mid) { continue }
          func vertex(_ p: SIMD2<Float>) -> V3 {
            [p.x, QuarterSession.floor(at: p) + 0.028, p.y]
          }
          let start = a + delta * lo, end = a + delta * hi
          let startSide = simd_mix(firstSide, lastSide, SIMD2<Float>(repeating: lo))
          let endSide = simd_mix(firstSide, lastSide, SIMD2<Float>(repeating: hi))
          var a = vertex(start + startSide), b = vertex(end + endSide)
          var c = vertex(end - endSide), d = vertex(start - startSide)
          // Terrain/road blending can curve across even a one-metre quad.
          // Lift the quad only enough to keep both triangle centres above the
          // physical walking surface, instead of burying the paving.
          func deficit(_ p: V3, _ q: V3, _ r: V3) -> Float {
            let center = (p + q + r) / 3
            return QuarterSession.floor(at: [center.x, center.z]) + 0.004 - center.y
          }
          let lift = max(0, deficit(a,b,c), deficit(a,c,d))
          a.y += lift; b.y += lift; c.y += lift; d.y += lift
          if let zebra, min(a.x,b.x,c.x,d.x) >= zebra.lower.x, max(a.x,b.x,c.x,d.x) <= zebra.upper.x,
             min(a.z,b.z,c.z,d.z) < zebra.upper.y, max(a.z,b.z,c.z,d.z) > zebra.lower.y {
            // A bevelled strip can straddle either end. Clipping its actual
            // edges avoids both a diagonal through the paint and a missing step.
            let points = [a,b,c,d]
            if max(a.z,b.z,c.z,d.z) > zebra.upper.y {
              stationApproach(points, edge:zebra.upper.y, sign:1, color:cement)
            }
            if min(a.z,b.z,c.z,d.z) < zebra.lower.y {
              stationApproach(points, edge:zebra.lower.y, sign:-1, color:cement)
            }
          } else {
            quad(a,b,c,d,.cement,cement)
          }
        }
      }
    }
  }

  private mutating func stationApproach(_ points: [V3], edge: Float, sign: Float, color: V3) {
    var polygon = [V3]()
    var a = points[3]
    for b in points {
      let from = sign*(a.z-edge), to = sign*(b.z-edge)
      if from*to < 0 {
        var p = a+(b-a)*(from/(from-to))
        p.z = edge
        polygon.append(p)
      }
      if to >= 0 { polygon.append(b) }
      a = b
    }
    guard polygon.count >= 3 else { return }
    for i in 2..<polygon.count {
      let p = polygon[0], q = polygon[i-1], r = polygon[i]
      let cross = simd_cross(q-p,r-p)
      guard cross.y > 0 else { continue }
      let normal = simd_normalize(cross)
      for v in [p,q,r] {
        batches[.cement,default:[]].append(QuarterVertex(v,normal,SIMD2(v.x,v.z)*0.5,color))
      }
    }
  }
}
