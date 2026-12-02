import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Kitchen joinery and fixtures in metres, using the same footprints as the
  /// walking collision and the same outlet positions as the interaction meshes.
  mutating func bungalowKitchenFurniture() {
    let carcass: V3 = [0.27,0.25,0.22]
    let cabinet: V3 = [0.54,0.53,0.49]
    let edge: V3 = [0.18,0.19,0.18]
    let stone: V3 = [0.72,0.70,0.65]
    let steel: V3 = [0.47,0.49,0.49]
    let oak: V3 = [0.37,0.27,0.18]

    // Recessed toe kick and separately framed cabinet faces.
    box([55.8,0.105,-7.17],[5.42,0.13,0.77],.painted,edge)
    box([55.8,0.50,-7.17],[5.60,0.76,0.95],.painted,carcass)
    for x: Float in [53.5,54.6,55.7,56.8] {
      box([x,0.49,-6.682],[1.045,0.71,0.022],.painted,edge)
      box([x,0.49,-6.664],[1.01,0.675,0.018],.painted,cabinet)
      // A narrow shadow reveal and recessed linear pull.
      box([x,0.706,-6.651],[0.72,0.045,0.009],.painted,[0.24,0.24,0.22])
      box([x,0.719,-6.644],[0.70,0.009,0.010],.metal,steel)
      box([x,0.285,-6.652],[1.00,0.006,0.006],.painted,[0.40,0.39,0.36])
    }

    // Segmented stone slabs leave a genuine opening around the sink.
    bungalowRoundedBox([56.35,0.91,-7.15],[4.45,0.06,0.92],radius:0.009,
                       finish:.bungalowStone,color:stone)
    for z: Float in [-7.545,-6.755] {
      box([53.575,0.91,z],[1.10,0.06,0.13],.bungalowStone,stone)
    }
    box([53.575,0.886,-7.15],[1.10,0.016,0.66],.metal,[0.30,0.32,0.31])
    for z: Float in [-7.487,-6.813] {
      box([53.575,0.918,z],[1.10,0.075,0.028],.metal,steel)
    }
    for x: Float in [53.04,54.11] {
      box([x,0.918,-7.15],[0.030,0.075,0.66],.metal,steel)
    }
    box([53.7,1.15,-7.50],[0.055,0.45,0.055],.metal,steel)
    box([53.7,1.34,-7.39],[0.055,0.055,0.27],.metal,steel)
    box([53.7,1.307,-7.26],[0.064,0.015,0.064],.metal,edge)
    box([53.81,0.97,-7.50],[0.14,0.04,0.045],.metal,steel)
    box([53.575,0.898,-7.15],[0.09,0.003,0.09],.metal,edge)

    // Full-height refrigerator with inset doors and long slim handles.
    bungalowRoundedBox([58.12,1.22,-7.12],[0.91,2.36,0.94],radius:0.025,finish:.metal,color:[0.28,0.30,0.30])
    bungalowRoundedBox([58.12,1.57,-6.642],[0.86,1.56,0.025],radius:0.008,finish:.metal,color:[0.45,0.47,0.46])
    bungalowRoundedBox([58.12,0.44,-6.642],[0.86,0.66,0.025],radius:0.008,finish:.metal,color:[0.44,0.46,0.45])
    for y: Float in [0.47,1.66] {
      box([57.83,y,-6.615],[0.025,0.33,0.027],.metal,[0.16,0.17,0.17])
    }

    // Upper oak cabinetry, individual door reveals and a continuous backsplash.
    box([58.56,2.02,-4.05],[0.48,0.84,3.60],.painted,edge)
    for z: Float in [-5.2,-4.05,-2.9] {
      box([58.31,2.02,z],[0.025,0.78,1.10],.wood,oak)
      box([58.293,1.79,z+0.30],[0.009,0.25,0.025],.metal,[0.20,0.20,0.18])
    }
    box([58.785,1.18,-4.05],[0.016,0.55,3.32],.bungalowStone,[0.67,0.66,0.62])
    box([58.765,1.49,-4.05],[0.018,0.035,3.32],.lampDiffuser,[0.83,0.72,0.53])

    // Island side panels, recessed base and a thin, layered stone edge.
    box([55,0.11,-4.25],[1.86,0.14,0.76],.painted,edge)
    box([55,0.48,-4.25],[2.00,0.72,0.90],.wood,oak)
    for x: Float in [54.53,55.0,55.47] {
      box([x,0.48,-3.791],[0.44,0.66,0.012],.wood,[0.40,0.30,0.21])
      box([x,0.70,-3.782],[0.26,0.012,0.008],.metal,edge)
    }
    bungalowRoundedBox([55,0.889,-4.25],[2.00,0.090,0.91],radius:0.015,finish:.bungalowStone,color:stone)
    // The interaction pan and its red indicator sit above this glass.
    box([55,0.952,-4.25],[1.3,0.025,0.64],.window,[0.055,0.075,0.075])
    for x: Float in [54.7,55.3] {
      let origin: V3 = [x,0.966,-4.25]
      for segment in 0..<32 {
        let a = Float(segment) * .pi / 16, b = Float(segment + 1) * .pi / 16
        let u = V3(cos(a),0,sin(a)), v = V3(cos(b),0,sin(b))
        quad(origin+u*0.181,origin+u*0.176,origin+v*0.176,origin+v*0.181,.painted,[0.24,0.25,0.25])
      }
    }
    box([55,2.64,-4.25],[1.42,0.16,0.78],.metal,[0.20,0.22,0.21])
    box([55,2.83,-4.25],[0.56,0.22,0.34],.metal,[0.20,0.22,0.21])
    for x: Float in [54.52,55.48] {
      box([x,2.555,-4.25],[0.24,0.012,0.10],.lampDiffuser,[0.82,0.75,0.62])
    }
    // Preparation items remain on the fixed counter, away from the sink.
    box([55.65,0.955,-7.06],[0.45,0.025,0.31],.wood,[0.43,0.29,0.17])
    box([55.65,0.971,-7.06],[0.41,0.004,0.27],.wood,[0.49,0.34,0.20])
    box([56.30,1.02,-7.16],[0.17,0.16,0.17],.bungalowCeramic,[0.72,0.71,0.67])
    for dx: Float in [-0.04,0,0.04] {
      box([56.30+dx,1.16,-7.16],[0.014,0.25,0.014],.wood,[0.30,0.21,0.13])
    }
  }
}
