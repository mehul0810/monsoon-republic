import simd

extension QuarterStreetscape {
  /// Beveled straight faces with continuous rounded edges. The resource cost
  /// is bounded at 300 triangles. Narrow bevels need fewer edge segments.
  mutating func bungalowRoundedBox(_ center: V3, _ size: V3, radius: Float,
                                   finish: Finish, color: V3) {
    let half = size * 0.5
    let bevel = min(radius, min(half.x, half.y, half.z) * 0.98)
    guard bevel > 0 else { return }
    let core = half - V3(repeating: bevel)
    func samples(_ h: Float) -> [Float] {
      if bevel < 0.035 { return [-h, -h + bevel, h - bevel, h] }
      return [-h, -h + bevel * 0.32, -h + bevel, h - bevel, h - bevel * 0.32, h]
    }
    var vertices = [QuarterVertex]()
    vertices.reserveCapacity(bevel < 0.035 ? 324 : 900)
    for axis in 0..<3 {
      let u = (axis + 1) % 3, v = (axis + 2) % 3
      let rows = samples(half[v]), columns = samples(half[u])
      for sign: Float in [-1, 1] {
        func vertex(_ i: Int, _ j: Int) -> QuarterVertex {
          var p = V3.zero
          p[axis] = sign * half[axis]
          p[u] = columns[i]
          p[v] = rows[j] * sign
          let inside = simd_clamp(p, -core, core)
          let normal = simd_normalize(p - inside)
          let world = center + inside + bevel * normal
          return QuarterVertex(world, normal, [world[u] * 0.5, world[v] * 0.5], color)
        }
        for j in 0..<(rows.count - 1) { for i in 0..<(columns.count - 1) {
          let a = vertex(i,j), b = vertex(i+1,j), c = vertex(i+1,j+1), d = vertex(i,j+1)
          vertices.append(contentsOf: [a,b,c,a,c,d])
        }}
      }
    }
    batches[finish, default: []] += vertices
  }
}
