import AegisCore
import MonsoonAssets
import simd

extension QuarterStreetscape {
  // Two sizes of one authored prop. Load each pack once across sector
  // rebuilds. Omit a missing or malformed decorative item without changing
  // navigation, the shop floor or any required geometry.
  private static let counterTins: [SceneMesh?] = ["near", "small"].map { tier in
    try? DistrictDecoration.authoredMesh("counter-tin-" + tier)
  }

  mutating func marketProps(_ origin: V3, silk: Bool) {
    let side: Float = silk ? 1 : -1
    for (index, item) in Self.counterTins.enumerated() {
      guard let mesh = item, mesh.indices.count == (index == 0 ? 132 : 96),
            mesh.vertices.count <= 64, mesh.materials.count == 1,
            mesh.vertices.allSatisfy({ vertex in
              let p = vertex.position
              return abs(p.x) <= 0.14 && abs(p.z) <= 0.14 && (0...0.235).contains(p.y)
            }) else { continue }
      let location = origin + V3(side * (index == 0 ? 1.22 : 0.89),0.7465,-6.36)
      let scale: Float = index == 0 ? 1 : 0.74
      let pigment = index == 0 ? V3(0.64,0.34,0.10) : V3(0.32,0.16,0.072)
      for id in mesh.indices {
        let v = mesh.vertices[Int(id)]
        let vertex = QuarterVertex(location+v.position*scale,v.normal,v.uv,pigment)
        batches[.metal,default:[]].append(vertex)
      }
    }
  }
}
