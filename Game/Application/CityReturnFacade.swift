import AegisCore
import MonsoonWorld
import simd

/// Upper-storey return elevations face narrow lanes, rather than the formal
/// street elevation. Keep all extra detail above pedestrian height and close
/// to the existing wall so the original collision and entrances stay valid.
enum CityReturnFacade {
  struct Detail: Equatable {
    let hoodDepth: Float
    let sillDepth: Float
    let shadeDrop: Float
    let tint: V3
  }

  static func detail(building: Int, floor: Int, bay: Int, sign: Float) -> Detail {
    // Stable address-based choices, independent from streaming order or time.
    var seed = UInt32(truncatingIfNeeded: building) &* 0x9e3779b9
    seed ^= UInt32(truncatingIfNeeded: floor) &* 0x85ebca6b
    seed ^= UInt32(truncatingIfNeeded: bay) &* 0xc2b2ae35
    seed ^= sign < 0 ? 0x5f356495 : 0x3c6ef372
    seed = (seed ^ (seed >> 16)) &* 0x7feb352d
    seed = (seed ^ (seed >> 15)) &* 0x846ca68b
    let drop: Float = (seed & 3) == 0 ? 0.28 + 0.10*Float((seed >> 4) & 3) : 0
    let palette: [V3] = [[0.46,0.38,0.28], [0.42,0.44,0.38], [0.57,0.44,0.31]]
    return Detail(hoodDepth: 0.25 + 0.045*Float((seed >> 7) & 3),
                  sillDepth: 0.12 + 0.025*Float((seed >> 12) & 3),
                  shadeDrop: drop, tint: palette[Int((seed >> 16) % 3)])
  }
}

extension QuarterStreetscape {
  /// Four small solid pieces, sharing the existing concrete, iron and wood
  /// batches. The narrow sloped drip edge and sill create real silhouettes;
  /// none protrudes past forty-five centimetres from the return wall.
  mutating func residentialReturnBay(wallX: Float, centerY: Float, centerZ: Float,
                                     sign: Float, building: Int, floor: Int, bay: Int) {
    guard floor > 0, sign == -1 || sign == 1 else { return }
    let d = CityReturnFacade.detail(building: building, floor: floor, bay: bay, sign: sign)
    let width: Float = 2.1, height: Float = 1.35, lower = centerY-height/2, upper = centerY+height/2
    let shade = V3(0.12,0.15,0.14)
    // Integral support and drip cap. The old pane remains an unmodified part
    // of the wall, while the projection casts actual light-dependent shade.
    box([wallX+sign*d.hoodDepth/2,upper+0.11,centerZ],
        [d.hoodDepth,0.11,width+0.30],.castConcrete,d.tint*0.93)
    box([wallX+sign*d.sillDepth/2,lower-0.04,centerZ],
        [d.sillDepth,0.075,width+0.16],.castConcrete,d.tint*1.03)
    box([wallX+sign*0.050,centerY,centerZ],
        [0.040,height,0.039],.metal,shade)
    if d.shadeDrop > 0 {
      box([wallX+sign*0.067,upper-d.shadeDrop/2,centerZ],
          [0.027,d.shadeDrop,width-0.10],.wood,d.tint*0.78)
    }
  }
}
