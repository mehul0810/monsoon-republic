import simd

/// Small immutable meshes for the objects that visibly respond to E. All
/// positions are in world metres, except the wardrobe's sliding panel.
enum BungalowFitting: CaseIterable {
  case screen, pan, heat, rawEgg, cookedEgg, runner, foldedRunner, wardrobePanel
  case kitchenWater, basinWater, showerWater, toiletWater

  func mesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    typealias Finish = QuarterStreetscape.Finish

    func disk(_ center: V3, _ radius: SIMD2<Float>, _ finish: Finish, _ tint: V3) {
      let segments = 24
      let middle = center + V3(0, -0.001, 0)
      for i in 0..<segments {
        let a = Float(i) * 2 * .pi / Float(segments)
        let b = Float(i + 1) * 2 * .pi / Float(segments)
        let p = V3(cos(a) * radius.x, 0, sin(a) * radius.y)
        let q = V3(cos(b) * radius.x, 0, sin(b) * radius.y)
        kit.quad(center + p, middle + p * 0.10, middle + q * 0.10, center + q, finish, tint)
      }
      // The central cap overlaps the inner ring and covers its small opening.
      kit.box(middle + V3(0, 0.0005, 0), [radius.x * 0.25, 0.002, radius.y * 0.25], finish, tint)
    }

    func jet(from a: V3, to b: V3, radius: Float) {
      let tint: V3 = [0.70, 0.84, 0.90]
      let x = V3(radius, 0, 0), z = V3(0, 0, radius)
      kit.quad(a - x, b - x, b + x, a + x, .bungalowWater, tint)
      kit.quad(a - z, b - z, b + z, a + z, .bungalowWater, tint)
    }

    switch self {
    case .screen:
      kit.quad([48.82,0.83,-0.803],[46.98,0.83,-0.803],
               [46.98,1.83,-0.803],[48.82,1.83,-0.803],.bungalowScreen,[1,1,1])
    case .pan:
      let center: V3 = [54.70, 1.014, -4.25]
      disk(center, [0.149,0.149], .painted, [0.038,0.043,0.048])
      for i in 0..<24 {
        let a = Float(i) * 2 * .pi / 24, b = Float(i + 1) * 2 * .pi / 24
        let u = V3(cos(a),0,sin(a)), v = V3(cos(b),0,sin(b)), rim = V3(0,0.046,0)
        let foot: V3 = [0,-0.047,0]
        kit.quad(center+v*0.142+foot,center+u*0.142+foot,center+u*0.16+rim,center+v*0.16+rim,
                 .metal,[0.094,0.106,0.12])
      }
      kit.box([54.70,1.037,-4.02],[0.047,0.038,0.176],.painted,[0.047,0.053,0.057])
    case .heat:
      kit.box([55.66,0.968,-3.99],[0.064,0.006,0.032],.lampDiffuser,[0.69,0.055,0.018])
    case .rawEgg, .cookedEgg:
      let white: V3 = self == .rawEgg ? [0.64,0.59,0.43] : [0.95,0.91,0.76]
      disk([54.70,1.020,-4.25],[0.105,0.085],.painted,white)
      disk([54.69,1.029,-4.25],[0.043,0.041],.painted,[0.95,0.51,0.10])
    case .runner:
      BungalowBedding.cloth(into:&kit,x:41.98...44.07,z:4.62...5.12,lift:0.011,runner:true)
    case .foldedRunner:
      kit.bungalowRoundedBox([43.55,0.677,4.82],[0.59,0.072,0.35],radius:0.026,
                            finish:.bedroomThrow,color:[0.28,0.30,0.20])
      kit.bungalowRoundedBox([43.55,0.658,4.998],[0.54,0.012,0.016],radius:0.005,
                            finish:.bedroomThrow,color:[0.23,0.25,0.16])
    case .wardrobePanel:
      kit.box([0,1.49,3.772],[1.36,2.64,0.043],.wood,[0.37,0.22,0.11])
      kit.box([0,2.79,3.794],[1.36,0.027,0.018],.metal,[0.19,0.19,0.17])
      kit.box([0,0.19,3.794],[1.36,0.027,0.018],.metal,[0.19,0.19,0.17])
      kit.box([-0.52,1.17,3.795],[0.025,0.34,0.012],.metal,[0.18,0.19,0.18])
    case .kitchenWater:
      jet(from:[53.70,1.31,-7.26],to:[53.70,0.898,-7.26],radius:0.012)
    case .basinWater:
      jet(from:[53.65,1.19,7.04],to:[53.65,0.83,7.04],radius:0.011)
    case .showerWater:
      for column in 0..<5 { for row in 0..<4 {
        let offset = V3(Float(column - 2) * 0.028, 0, (Float(row) - 1.5) * 0.043)
        jet(from:[58.45,2.318,4.45]+offset,to:[58.41,0.075,4.45]+offset*2.45,radius:0.0024)
      }}
    case .toiletWater:
      disk([57.18,0.480,6.30],[0.191,0.253],.bungalowWater,[0.54,0.72,0.77])
    }
    if self == .runner || self == .foldedRunner {
      kit.placeBedroomBed()
    }
    return kit
  }
}
