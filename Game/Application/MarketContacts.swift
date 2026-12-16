import AegisAssets
import simd

/// Modelled receiver points in metres. W marks a live point, including at Y=0.
struct MarketContacts {
  var shoes = simd_float4x4(columns: (.zero, .zero, .zero, .zero))
  var walkers = simd_float4x4(columns: (.zero, .zero, .zero, .zero))
  var car = SIMD4<Float>.zero
  var axle = SIMD4<Float>.zero

  init(_ s: QuarterSession, pack: VertexAnimationPack?) {
    if let model = s.regionalLife.market.car?.transform {
      car = model * SIMD4<Float>(0, 0, -1.26, 1)
      axle = model * SIMD4<Float>(0, 0, 1.26, 1)
    }
    for (index, actor) in s.regionalLife.market.walkers.prefix(4).enumerated() {
      let p = actor.pose.position
      let center = SIMD4<Float>(p.x, QuarterSession.floor(at: p), p.y, 1)
      walkers[index] = center
      // Only the local two-clip bake ends in two seven-ring shoes.
      guard actor.index == 1, let pack, pack.clips == 2, pack.framesPerClip == 12,
            pack.parts.count == 13, pack.parts.suffix(2).allSatisfy({
              $0.vertexCount == 7 * 24 && $0.indices.count == (6 * 24 * 2 + 22) * 6
            }) else { continue }

      var model = simd_float4x4(simd_quatf(angle: .pi - actor.pose.heading, axis: [0,1,0]))
      model.columns.3 = center
      for side in 0..<2 {
        let part = pack.parts.count - 2 + side
        // The bottom ring sweeps along sin(k * pi / 12). Sample heel, then toe.
        for (end, vertex) in [18, 6].enumerated() {
          guard let idle = pack.samplePosition(part: part, vertex: vertex, clip: 0, cycle: s.time / 3.4),
                let step = pack.samplePosition(part: part, vertex: vertex, clip: 1, cycle: actor.pose.cycle)
          else { continue }
          let local = idle + (step - idle) * actor.pose.pace
          shoes[2 * side + end] = model * SIMD4<Float>(local, 1)
        }
      }
    }
  }
}
