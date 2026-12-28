import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func cityFootwayScenery() {
    guard let plan = CityFootways.shared else { return }
    // One tile per grid cell avoids coplanar overlaps at junctions. Heights
    // follow the actual kerb and crossing ramps, including the central avenue.
    var tiles = Set<SIMD2<Int>>()
    for segment in plan.walkways {
      let a = SIMD2(Int(segment.start.x), Int(segment.start.y))
      let b = SIMD2(Int(segment.end.x), Int(segment.end.y))
      let dx = (b.x - a.x).signum(), dz = (b.y - a.y).signum()
      var p = a
      while true {
        tiles.insert(p)
        if p == b { break }
        p &+= SIMD2(dx, dz)
      }
    }
    let sorted = tiles.filter { tile in
      // A planned footpath across the dropped kerb is walkable asphalt.
      // Never draw metre-wide pavement slabs across a drivable side road.
      if abs(tile.x) <= 10 && CityPlan.avenueCrossings.contains(where: { abs(Float(tile.y)-$0) <= 3.5 }) {
        return false
      }
      return !CityFootways.isCrossing(at: [Float(tile.x), Float(tile.y)]) || abs(tile.x + tile.y) % 2 == 0
    }.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
    var i = 0
    while i < sorted.count {
      let start = sorted[i]
      let crossing = CityFootways.isCrossing(at: [Float(start.x), Float(start.y)])
      var end = start.x
      i += 1
      // Merge adjacent tiles into non-overlapping strips. Keep the raised
      // central kerb in one-metre pieces to preserve its changing height.
      while i < sorted.count {
        let next = sorted[i]
        if next.y != start.y || next.x != end + 1 || abs(next.x) <= 11 || abs(end) <= 11
            || CityFootways.isCrossing(at: [Float(next.x), Float(next.y)]) != crossing { break }
        end = next.x
        i += 1
      }
      let z = Float(start.y)
      func corner(_ x: Float, _ dz: Float) -> V3 {
        let p = SIMD2(x, z + dz)
        return [p.x, QuarterSession.floor(at: p) + 0.004, p.y]
      }
      let left = Float(start.x) - 0.5, right = Float(end) + 0.5
      quad(corner(left, -0.5), corner(left, 0.5), corner(right, 0.5), corner(right, -0.5),
           crossing ? .marking : .cement, crossing ? [0.64, 0.60, 0.49] : [0.43, 0.40, 0.35],
           paving: !crossing)
    }
  }
}
