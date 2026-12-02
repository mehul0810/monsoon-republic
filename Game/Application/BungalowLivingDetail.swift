import Foundation
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Furniture is confined to the existing sofa and coffee-table footprints.
  /// The rug is a shallow surface and does not add a walking obstacle.
  mutating func bungalowLivingFurniture() {
    var s = QuarterStreetscape()
    let fabric: V3 = [0.58, 0.55, 0.49]
    let seam: V3 = [0.37, 0.35, 0.31]
    let walnut: V3 = [0.32, 0.19, 0.105]
    let darkMetal: V3 = [0.11, 0.12, 0.115]

    // Low plinth and softly upholstered shell, sized to the original collider.
    s.bungalowRoundedBox([42.08,0.20,-5.10], [1.10,0.24,3.25],
                         radius:0.07, finish:.wood, color:walnut * 0.65)
    s.bungalowRoundedBox([42.08,0.38,-5.10], [1.10,0.23,3.28],
                         radius:0.10, finish:.bungalowFabric, color:fabric * 0.88)
    s.bungalowRoundedBox([41.66,0.73,-5.10], [0.29,0.83,3.18],
                         radius:0.13, finish:.bungalowFabric, color:fabric * 0.90)
    for z: Float in [-6.68,-3.52] {
      s.bungalowRoundedBox([42.09,0.64,z], [1.04,0.60,0.22],
                           radius:0.105, finish:.bungalowFabric, color:fabric * 0.95)
    }
    for z: Float in [-6.17,-5.10,-4.03] {
      s.bungalowRoundedBox([42.14,0.53,z], [0.91,0.19,1.01],
                           radius:0.085, finish:.bungalowFabric, color:fabric)
      s.bungalowRoundedBox([41.87,0.79,z], [0.26,0.46,1.01],
                           radius:0.115, finish:.bungalowFabric, color:fabric * 1.04)
      // Piping follows the front and upper seams of the padded modules.
      s.bungalowRoundedBox([42.593,0.53,z], [0.012,0.018,0.87],
                           radius:0.006, finish:.bungalowFabric, color:seam)
    }
    for (z, tint): (Float,V3) in [(-6.21,[0.43,0.30,0.20]),(-4.05,[0.30,0.39,0.37])] {
      s.bungalowRoundedBox([42.04,0.79,z], [0.18,0.34,0.36],
                           radius:0.075, finish:.bungalowFabric, color:tint)
    }
    for x: Float in [41.72,42.45] {
      for z: Float in [-6.55,-3.65] {
        s.bungalowRoundedBox([x,0.08,z], [0.065,0.12,0.065],
                             radius:0.015, finish:.metal, color:darkMetal)
      }
    }

    // Woven rug and its inset border are separate low-profile surfaces.
    s.bungalowRoundedBox([46.4,0.071,-4.9], [3.8,0.016,4.2],
                         radius:0.007, finish:.bungalowFabric, color:[0.50,0.47,0.41])
    s.bungalowRoundedBox([46.4,0.081,-4.9], [3.56,0.006,3.96],
                         radius:0.002, finish:.bungalowFabric, color:[0.62,0.59,0.51])

    // Oval solid-wood tabletop with individually shaded vertical edge facets.
    let center = V3(44.70,0.48,-4.90)
    let radius = SIMD2<Float>(0.68,0.46)
    let count = 32
    for index in 0..<count {
      let a = Float(index) * 2 * .pi / Float(count)
      let b = Float(index + 1) * 2 * .pi / Float(count)
      let aTop = center + V3(cos(a)*radius.x,0,sin(a)*radius.y)
      let bTop = center + V3(cos(b)*radius.x,0,sin(b)*radius.y)
      let n = V3(0,1,0)
      let uv = SIMD2<Float>(center.x,center.z) * 0.5
      s.batches[.wood, default: []] += [
        QuarterVertex(center,n,uv,walnut),
        QuarterVertex(bTop,n,[bTop.x*0.5,bTop.z*0.5],walnut),
        QuarterVertex(aTop,n,[aTop.x*0.5,aTop.z*0.5],walnut)
      ]
      s.quad(aTop, bTop, bTop - [0,0.065,0], aTop - [0,0.065,0], .wood, walnut * 0.82)
    }
    // Three slender supports remain inside the table footprint.
    for (x,z): (Float,Float) in [(44.25,-4.90),(45.03,-5.16),(45.03,-4.64)] {
      s.bungalowRoundedBox([x,0.245,z], [0.065,0.40,0.065],
                           radius:0.020, finish:.metal, color:darkMetal)
    }
    // A book and a small handmade ceramic vessel supply human scale.
    s.bungalowRoundedBox([44.56,0.500,-4.93], [0.32,0.025,0.22],
                         radius:0.008, finish:.painted, color:[0.20,0.26,0.25])
    s.box([44.56,0.516,-4.93], [0.29,0.006,0.19], .painted, [0.84,0.81,0.72])
    s.bungalowRoundedBox([45.02,0.555,-4.83], [0.13,0.15,0.13],
                         radius:0.045, finish:.bungalowCeramic, color:[0.75,0.70,0.61])
    s.bungalowRoundedBox([45.02,0.637,-4.83], [0.085,0.025,0.085],
                         radius:0.009, finish:.bungalowCeramic, color:[0.69,0.64,0.56])

    for (finish, vertices) in s.batches {
      batches[finish, default: []].append(contentsOf: vertices)
    }
  }
}
