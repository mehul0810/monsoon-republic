import simd

enum RegionalMetalLOD {
  /// Move complete thin metal fittings behind the structural prefix at sector
  /// upload. Keep all non-box geometry and avoid additional GPU storage.
  static func partition(_ vertices: inout [QuarterVertex]) -> Int? {
    guard vertices.count > 36 else { return nil }
    var body = [QuarterVertex](), detail = [QuarterVertex]()
    body.reserveCapacity(vertices.count)
    var start = 0
    while start + 36 <= vertices.count {
      let a = vertices[start+7].p
      let b = vertices[start+2].p
      let size = b-a
      // Only narrow bars or slats up to three metres long. Recognize
      // QuarterStreetscape.box by all six faces, even after unrelated quads.
      if size.x > 0, size.y > 0, size.z > 0, size.max() <= 3.001,
         (size.x <= 0.12 && size.y <= 0.12 || size.y <= 0.12 && size.z <= 0.12
          || size.x <= 0.12 && size.z <= 0.12),
         matches(vertices, start, a, b) {
        detail.append(contentsOf:vertices[start..<(start+36)])
        start += 36
      } else {
        body.append(contentsOf:vertices[start..<(start+3)])
        start += 3
      }
    }
    guard !detail.isEmpty else { return nil }
    body.append(contentsOf:vertices[start...])
    guard !body.isEmpty else { return nil }
    let count = body.count
    body.append(contentsOf:detail)
    vertices = body
    return count
  }

  private static let corners = [4,5,7,4,7,6, 1,0,2,1,2,3, 0,4,6,0,6,2,
                                5,1,3,5,3,7, 2,6,7,2,7,3, 0,1,5,0,5,4]
  private static func matches(_ vertices: [QuarterVertex], _ start: Int, _ a: V4, _ b: V4) -> Bool {
    for (offset, mask) in corners.enumerated() {
      let p = V4(mask & 1 == 0 ? a.x : b.x, mask & 2 == 0 ? a.y : b.y,
                 mask & 4 == 0 ? a.z : b.z, 1)
      if vertices[start+offset].p != p { return false }
    }
    return true
  }
}

extension QuarterStreetscape {
  func coarseVertexCount(for finish: Finish, vertices: inout [QuarterVertex]) -> Int? {
    if finish == .metal { return RegionalMetalLOD.partition(&vertices) }
    guard finish == .painted, let count = regionalPaintedPrefix,
          count > 0, count < vertices.count, count.isMultiple(of: 3) else { return nil }
    return count
  }
}
