import simd

/// Small immutable meshes for interactive objects. Held props and the
/// sliding wardrobe panel use local coordinates.
enum BungalowFitting: CaseIterable {
  case book
  case screen, pan, heat, rawEgg, cookedEgg, runner, foldedRunner, wardrobePanel
  case kitchenWater, basinWater, showerWater, toiletWater, reliefWater, garmentPile, restingShoes
  case dishPlate, dishUtensil, heldPlate, sponge, mealPlate, mealSpoon, handSpoon, spatula, handSpatula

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
    case .book:
      kit.bungalowRoundedBox([0,0,0], [0.21,0.025,0.14], radius:0.008,
                             finish:.painted, color:[0.20,0.26,0.25])
      kit.box([0,0.016,0], [0.19,0.006,0.122], .painted, [0.84,0.81,0.72])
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
    case .dishPlate:
      disk([53.46,0.906,-7.18],[0.22,0.17],.bungalowCeramic,[0.88,0.86,0.81])
      disk([53.46,0.911,-7.18],[0.17,0.12],.bungalowCeramic,[0.77,0.77,0.73])
    case .heldPlate:
      disk([0.075,0,0],[0.113,0.100],.bungalowCeramic,[0.87,0.87,0.83])
      disk([0.075,0.003,0],[0.092,0.080],.bungalowCeramic,[0.74,0.76,0.75])
    case .sponge:
      kit.bungalowRoundedBox([0,-0.018,0.018],[0.075,0.032,0.052],radius:0.010,
                             finish:.painted,color:[0.70,0.51,0.17])
      kit.bungalowRoundedBox([0,-0.033,0.018],[0.073,0.008,0.050],radius:0.004,
                             finish:.painted,color:[0.21,0.35,0.18])
    case .dishUtensil:
      kit.bungalowRoundedBox([53.60,0.943,-7.08],[0.030,0.012,0.24],radius:0.005,
                             finish:.metal,color:[0.58,0.59,0.56])
      kit.bungalowRoundedBox([53.60,0.946,-7.21],[0.069,0.014,0.075],radius:0.006,
                             finish:.metal,color:[0.65,0.65,0.61])
    case .mealPlate:
      disk([54.22,0.960,-4.06],[0.23,0.19],.bungalowCeramic,[0.89,0.88,0.84])
      disk([54.22,0.965,-4.06],[0.16,0.12],.bungalowCeramic,[0.78,0.79,0.76])
      disk([54.22,0.973,-4.06],[0.11,0.09],.painted,[0.94,0.90,0.75])
      disk([54.22,0.979,-4.06],[0.045,0.04],.painted,[0.95,0.54,0.12])
    case .mealSpoon:
      kit.bungalowRoundedBox([54.40,0.979,-3.99],[0.035,0.012,0.23],radius:0.005,
                             finish:.metal,color:[0.58,0.59,0.56])
      kit.bungalowRoundedBox([54.40,0.983,-4.11],[0.073,0.015,0.079],radius:0.006,
                             finish:.metal,color:[0.65,0.65,0.62])
    case .handSpoon:
      // The centroid track has no wrist orientation. This fixed local angle
      // places the bowl near the mouth at the authored bite's midpoint.
      let tail: V3 = [-0.037,-0.070,0.044], tip: V3 = [0.029,0.054,-0.034]
      let side: V3 = [0.010,0,0.008]
      kit.quad(tail-side,tip-side,tip+side,tail+side,.metal,[0.58,0.59,0.56])
      kit.bungalowRoundedBox(tip,[0.044,0.015,0.052],radius:0.006,
                             finish:.metal,color:[0.65,0.65,0.62])
    case .spatula:
      kit.bungalowRoundedBox([54.70,1.06,-3.94],[0.035,0.030,0.34],radius:0.012,
                             finish:.wood,color:[0.42,0.29,0.17])
      kit.bungalowRoundedBox([54.70,1.055,-4.15],[0.13,0.020,0.12],radius:0.008,
                             finish:.metal,color:[0.27,0.29,0.28])
    case .handSpatula:
      // Local angle is estimated from the standing palm and pan positions.
      let tail: V3 = [0,0,-0.05], tip: V3 = [0,-0.06,0.34]
      let side: V3 = [0.014,0,0]
      kit.quad(tail-side,tip-side,tip+side,tail+side,.wood,[0.42,0.29,0.17])
      kit.bungalowRoundedBox([0,-0.06,0.36],[0.10,0.015,0.09],radius:0.006,
                             finish:.metal,color:[0.27,0.29,0.28])
    case .kitchenWater:
      jet(from:[53.70,1.31,-7.26],to:[53.70,0.898,-7.26],radius:0.012)
    case .basinWater:
      jet(from:[53.65,1.19,7.04],to:[53.65,0.83,7.04],radius:0.011)
    case .showerWater:
      for column in 0..<5 { for row in 0..<4 {
        let offset = V3(Float(column - 2) * 0.028, 0, (Float(row) - 1.5) * 0.043)
        jet(from:[58.45,2.318,4.45]+offset,to:[58.41,0.075,4.45]+offset*2.45,radius:0.0024)
      }}
    case .garmentPile:
      // Compact folded fabric, shaded with the selected layer's actual color.
      kit.bungalowRoundedBox([0,0.027,0],[0.30,0.050,0.22],radius:0.025,
                             finish:.bungalowFabric,color:[0.9,0.9,0.9])
      kit.bungalowRoundedBox([0.025,0.055,0.012],[0.22,0.020,0.16],radius:0.012,
                             finish:.bungalowFabric,color:[0.78,0.78,0.78])
    case .restingShoes:
      for x: Float in [-0.058,0.058] {
        kit.bungalowRoundedBox([x,0.016,0],[0.094,0.032,0.24],radius:0.013,
                               finish:.bungalowFabric,color:[0.61,0.60,0.54])
        kit.bungalowRoundedBox([x,0.047,-0.006],[0.088,0.046,0.213],radius:0.021,
                               finish:.bungalowFabric,color:[0.84,0.83,0.77])
        kit.bungalowRoundedBox([x,0.076,-0.054],[0.083,0.057,0.103],radius:0.023,
                               finish:.bungalowFabric,color:[0.79,0.80,0.75])
        kit.bungalowRoundedBox([x,0.103,-0.061],[0.056,0.008,0.058],radius:0.003,
                               finish:.bungalowFabric,color:[0.16,0.17,0.16])
        for z: Float in [-0.008,0.007,0.022] {
          kit.box([x,0.074,z],[0.051,0.005,0.004],.bungalowFabric,[0.85,0.85,0.81])
        }
      }
    case .reliefWater:
      // Unit-height ribbon pair. The renderer fits its endpoints to the
      // current pose and receiving surface. Horizontal travel slows under gravity.
      for segment in 0..<8 {
        func center(_ step: Int) -> V3 {
          let t = Float(step) / 8
          return [0,1-t*t,0.080*t*(1-t)]
        }
        let a = center(segment), b = center(segment+1)
        let radius = 0.008 - 0.0003*Float(segment)
        let tint = V3(0.82,0.79,0.55)
        for edge in [V3(radius,0,0),V3(0,0,radius)] {
          kit.quad(a-edge,b-edge*0.96,b+edge*0.96,a+edge,.bungalowWater,tint)
        }
      }
    case .toiletWater:
      disk([57.18,0.480,6.30],[0.191,0.253],.bungalowWater,[0.54,0.72,0.77])
    }
    if self == .runner || self == .foldedRunner {
      kit.placeBedroomBed()
    }
    return kit
  }
}

/// Small fixture-anchored movements; these props do not follow a hand socket.
enum BungalowProps {
  static func offset(_ piece: BungalowFitting, time: Float) -> SIMD3<Float> {
    guard time.isFinite else { return .zero }
    switch piece {
    case .dishUtensil: return [0.025 * sin(time * 3), 0, 0.018 * cos(time * 3)]
    case .mealSpoon: return [0.018 * sin(time * 2.5), 0, 0]
    case .spatula: return [0.035 * sin(time * 3), 0, 0.018 * cos(time * 3)]
    default: return .zero
    }
  }
}
