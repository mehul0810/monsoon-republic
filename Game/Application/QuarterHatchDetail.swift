import AegisCore
import simd

/// Rigid fittings for the existing quarter hatch. Units are metres, rear is +Z.
enum QuarterHatchDetail {
  /// Retain the simulation's filtered load angles. Rotate around the axle
  /// height instead of the road and keep the compression within the arch.
  static func loadTransform(roll: Float, pitch: Float, enabled: Bool) -> simd_float4x4 {
    guard roll.isFinite, pitch.isFinite else { return matrix_identity_float4x4 }
    let lateral = enabled ? min(0.022, max(-0.022, roll)) : roll
    let longitudinal = enabled ? min(0.018, max(-0.018, pitch)) : pitch
    var result = simd_float4x4(simd_quatf(angle: lateral, axis: [0,0,1]))
      * simd_float4x4(simd_quatf(angle: longitudinal, axis: [1,0,0]))
    if enabled {
      let pivot = V4(0, QuarterSession.tire, 0, 1)
      let correction = pivot - result * pivot
      result.columns.3 += correction
    }
    return result
  }

  static func mesh() throws -> SceneMesh {
    // Match the hatch material IDs so the high stop strip follows the brake pedal.
    var vertices: [SceneMesh.Vertex] = []
    var groups = [UInt16: [UInt16]]()
    func quad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ slot: UInt16) {
      let start = UInt16(vertices.count)
      let n = simd_normalize(simd_cross(b-a, c-a))
      for p in [a,b,c,d] { vertices.append(.init(position: p, normal: n)) }
      groups[slot, default: []] += [start,start+1,start+2,start,start+2,start+3]
    }
    // A six-sided section gives each fitting a pair of bevels facing the chase camera.
    func strip(_ a: V3, _ b: V3, height: Float, depth: Float, slot: UInt16) {
      let h = height/2, bevel = min(height*0.25, depth*0.5)
      let ring = [V3(0,-h,-depth), V3(0,h,-depth), V3(0,h,-bevel),
                  V3(0,h-bevel,0), V3(0,-h+bevel,0), V3(0,-h,-bevel)]
      for i in ring.indices {
        let p = ring[i], q = ring[(i+1)%ring.count]
        quad(a+p, a+q, b+q, b+p, slot)
      }
      // Omit coincident end caps where mirrored or adjoining sections meet.
      func cap(_ p: V3) -> Bool { p.x != 0 && (slot != 0 || abs(p.x) > 0.60) }
      for i in [1,3] {
        if cap(a) { quad(a+ring[0], a+ring[i+2], a+ring[i+1], a+ring[i], slot) }
        if cap(b) { quad(b+ring[0], b+ring[i], b+ring[i+1], b+ring[i+2], slot) }
      }
    }

    // Tuck the high brake housing beneath the curved spoiler. Separate
    // emitters leave the dark dividers visible even with the brakes applied.
    strip([-0.236,1.509,1.287], [0.236,1.509,1.287], height:0.039, depth:0.073, slot:1)
    for lamp in -6...6 {
      let x = Float(lamp)*0.033
      strip([x-0.014,1.509,1.293], [x+0.014,1.509,1.293], height:0.021, depth:0.009, slot:4)
    }
    for side: Float in [-1,1] {
      func pair(_ inner: V3, _ outer: V3, _ h: Float, _ d: Float, _ slot: UInt16) {
        let sign = V3(side,1,1)
        strip((side > 0 ? inner : outer)*sign, (side > 0 ? outer : inner)*sign,
              height:h, depth:d, slot:slot)
      }
      // Follow the stamped crown, then turn down at the end of the spoiler.
      pair([0,1.535,1.286], [0.30,1.519,1.286], 0.019,0.056,0)
      pair([0.30,1.519,1.286], [0.55,1.483,1.286], 0.019,0.056,0)
      pair([0.55,1.483,1.286], [0.648,1.461,1.286], 0.019,0.056,0)
      // Satin tailgate spear and recessed release over the registration plate.
      pair([0,0.806,2.158], [0.277,0.798,2.147], 0.022,0.030,5)
      pair([0,0.659,2.169], [0.088,0.659,2.169], 0.014,0.010,5)
      // Twin bumper inserts with a polished upper edge and dark vanes.
      pair([0.304,0.346,2.148], [0.544,0.340,2.121], 0.076,0.034,1)
      pair([0.308,0.379,2.151], [0.540,0.373,2.125], 0.010,0.017,5)
      for y: Float in [0.330,0.352] {
        pair([0.318,y,2.154], [0.530,y-0.006,2.130], 0.010,0.016,1)
      }
    }
    var indices: [UInt16] = []
    var materials: [SceneMesh.Material] = []
    var submeshes: [SceneMesh.Submesh] = []
    let palette: [(UInt16,V3,Float,Float)] = [
      (0,[0.028,0.155,0.166],0.38,0.22), (1,[0.015,0.018,0.020],0.07,0.53),
      (4,[0.44,0.022,0.014],0.16,0.19), (5,[0.40,0.43,0.42],0.82,0.29)
    ]
    for (slot,color,metal,rough) in palette {
      let handle = SceneMesh.MaterialHandle(rawValue:slot)
      let start = indices.count
      guard let faces = groups[slot],
            let finish = SceneMesh.MetallicRoughness(metallic:metal,roughness:rough),
            let material = SceneMesh.Material(handle:handle,linearColor:color,metallicRoughness:finish),
            let submesh = SceneMesh.Submesh(indexRange:start..<(start+faces.count),material:handle)
      else { throw QuarterDrawError.resource }
      indices += faces
      materials.append(material)
      submeshes.append(submesh)
    }
    guard let mesh = SceneMesh(vertices:vertices,indices:indices,materials:materials,submeshes:submeshes)
    else { throw QuarterDrawError.resource }
    return mesh
  }
}
