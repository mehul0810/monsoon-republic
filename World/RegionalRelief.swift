import AegisCore
import Foundation
import simd

extension RegionalAtlas {
  public static let landscape = DenseCoast.enabled || ProcessInfo.processInfo.environment["MR_LANDSCAPE"] == "1"
  /// Opt in at process launch so the map, collision and rendering share one surface.
  public static let enhanced = rebuilt && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_REGIONAL_DETAIL"] == "1")
  public static let rebuilt = (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_REGIONAL_RELIEF"] == "1")
}

enum RegionalRelief {
  typealias Point = SIMD2<Float>
  static let folds = TerrainRelief(seed:0x52ae,wavelength:360,octaves:5)!
  static let shore = TerrainRelief(seed:0x51ca,wavelength:210,octaves:4)!
  // Metres east and south. Keep the port and the two existing bridge decks fixed.
  static let landforms = [
    TerrainRelief.Mound(center:[-2400,-1480],radii:[450,360],height:96)!,
    TerrainRelief.Mound(center:[-2700,-1740],radii:[370,440],height:132)!,
    TerrainRelief.Mound(center:[-2330,-730],radii:[300,355],height:41)!,
    TerrainRelief.Mound(center:[-370,-1510],radii:[560,460],height:-24)!,
    TerrainRelief.Mound(center:[1160,-2690],radii:[530,430],height:322)!,
    TerrainRelief.Mound(center:[1990,-2840],radii:[440,580],height:478)!,
    TerrainRelief.Mound(center:[2640,-2570],radii:[680,585],height:360)!
  ]

  static func relief(_ p: Point, _ original: Float, bank: Float? = nil) -> Float {
    let alpine = simd_smoothstep(1950,2600,-p.y)
    let upland = simd_smoothstep(410,1100,-p.y)
    let offset = landforms.reduce(Float.zero) { $0 + ($1.offset(at:p) ?? 0) }
    let variation = folds.sample(p) ?? 0
    let rough = variation * (3+14*upland+154*alpine)
    // Preserve the surveyed grades of the occupied districts, including
    // ten-metre mesh corners outside the approach paths and foundations.
    func influence(_ center: Point, _ half: Point) -> Float {
      let edge = simd_max(abs(p-center)-half,Point.zero)
      return simd_smoothstep(0,100,simd_length(edge))
    }
    let weight = min(influence([-2180,-1180],[120,95]),
                     influence([700,-1270],[190,100]),
                     influence([1550,-1820],[85,80]))
    var cut: Float = 0
    if RegionalAtlas.enhanced && alpine > 0 {
      // A warped drainage mask, strongest below the crest. Leave the
      // settled grades and the final road shoulder blend intact.
      let warped = Point(p.x + 82*variation,p.y*0.46)
      let channel = abs(shore.sample(warped) ?? 0)
      cut = alpine*(1-simd_smoothstep(0.015,0.27,channel))*min(105,original*0.16)
    }
    let hills = original + weight*(offset+rough-cut)
    guard RegionalAtlas.landscape, p.y < -1450 else { return hills }
    // A spreading apron of alluvium and lateral spurs interrupts the old
    // uniform cliff along the headwaters. Fade the apron into the high cirque.
    // The atlas still blends down to water level and stamps the road last.
    let distance = bank ?? RegionalAtlas.bank(p)
    let valley = simd_smoothstep(1450,1840,-p.y) * (1-simd_smoothstep(2590,2820,-p.y))
    let runoff = Point(p.x*0.61+p.y*0.39,p.y*0.83-p.x*0.26+54*variation)
    let rill = shore.sample(runoff) ?? 0
    let width = (229 + alpine*235) * (1 + 0.26*variation + 0.13*rill)
    let bench = simd_smoothstep(0,width,distance)
    let bed = RegionalAtlas.waterLevel(p)
    let shelf = bed + 9 + 0.13*max(0,distance)
    let eroded = max(0,hills-shelf) * (1-bench) * valley
    // Keep branching fins of rock on the shoulder instead of a smooth ramp.
    let spur = (0.37-abs(rill)) * (13 + alpine*78) * bench
    return hills + weight * (spur*simd_smoothstep(1450,2020,-p.y) - eroded)
  }

  static func coast(_ x: Float) -> Float {
    // Two crescent beaches separated by a rocky spit. No displacement at the working quay.
    func lobe(_ center: Float,_ width: Float) -> Float {
      let t = max(0,1-abs(x-center)/width)
      return t*t*(3-2*t)
    }
    let scallop = 38 * (shore.sample([x,0]) ?? 0)
    return (1-simd_smoothstep(1480,1780,x)) *
      (scallop - 112*lobe(-505,460) + 82*lobe(130,320) - 126*lobe(836,540)
        + 93*lobe(-2710,410))
  }

  static func tidalWidth(_ p: Point) -> Float {
    let tide = simd_smoothstep(-370,430,p.y)
    return tide * (52 + 32*(shore.sample(p) ?? 0))
  }
}

/// Shared horizontal footprints for the exterior-only buildings.
public enum RegionalLandmarkPlan {
  public static let summit = RegionalAtlas.Point(-2400,-1480)
  public static let crown: [RegionalAtlas.Point] = [
      [-76,-14],[-55,-57],[31,-62],[70,-34],[73,20],[36,53],[-46,48]
    ]
  public static let descent: [RegionalAtlas.Point] = [
      [-46,48],[-87,83],[-79,142],[-38,181],[41,193],[92,167],[129,122],[109,66],[73,20]
    ]
  public static let hamlets: [RegionalAtlas.Point] = [RegionalAtlas.Point(-493,-1512),[-395,-1598],[-296,-1492]]
  public static let houses: [RegionalAtlas.Point] = [RegionalAtlas.Point(-22,-12),[-3,-17],[18,-9],[33,5],[12,15],[-12,10],[-30,20]]

  public static func blocked(_ p: RegionalAtlas.Point, radius: Float) -> Bool {
    let q = p-summit
    if abs(q.x)<150+radius && abs(q.y)<210+radius {
      if abs(q.x)<40+radius && abs(q.y)<27+radius { return true }
      for (index,ring) in [crown,descent].enumerated() {
        for i in ring.indices {
          if index == 1 && i == ring.count-1 { break }
          let a = ring[i], v = ring[(i+1)%ring.count]-a
          let t = simd_clamp(simd_dot(q-a,v)/simd_length_squared(v),0,1)
          if simd_distance(q,a+v*t)<3.0+radius { return true }
          if simd_distance(q,a)<(index == 0 ? 11.6 : 8.12)+radius { return true }
        }
      }
    }
    for center in hamlets where simd_distance(p,center)<50+radius {
      for offset in houses {
        let delta = abs(p-(center+offset))
        if delta.x<6+radius && delta.y<4.12+radius { return true }
      }
    }
    return false
  }
}
