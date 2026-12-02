import simd

/// One local test object. Its transform is the same value used for rendering
/// and physics, and is copied with the owning game session.
struct QuarterPhysicsCrate {
  static let halfExtent = SIMD3<Float>(repeating: 0.3)
  static let startingPoint = SIMD2<Float>(4, 10)

  var position: SIMD3<Float>
  var orientation = simd_quatf(angle: 0, axis: [0, 1, 0])
  var linearVelocity = SIMD3<Float>.zero
  var angularVelocity = SIMD3<Float>.zero

  init() {
    position = [Self.startingPoint.x,
                QuarterSession.floor(at: Self.startingPoint) + Self.halfExtent.y,
                Self.startingPoint.y]
  }

  static func mesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    kit.box(.zero, halfExtent * 2, .wood, [0.32, 0.19, 0.085])
    // The vertex alpha marks the crate's wooden boards for its local finish.
    // It does not control opacity, which comes from the material uniform.
    if var vertices = kit.batches[.wood] {
      for index in vertices.indices {
        vertices[index].tint.w = 0
      }
      kit.batches[.wood] = vertices
    }
    return kit
  }
}
