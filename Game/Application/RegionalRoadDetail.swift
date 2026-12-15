import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Use the deck's actual mitres and grade. Nothing rises above the centre paint.
  mutating func laneEdgeDetail(lo: Float, hi: Float, bridge: Bool,
                               point: (Float,Float,Float) -> V3) {
    let white = V3(0.80,0.76,0.61)
    let ochre = V3(0.93,0.51,0.038)
    for side: Float in [-1,1] {
      let x = side * 4.79
      quad(point(lo,x-0.07,0.069),point(lo,x+0.07,0.069),
           point(hi,x+0.07,0.069),point(hi,x-0.07,0.069),.marking,white)
      // Flush edge reflectors at the deck joint rhythm, outside the tyre track.
      let m = side * 4.57
      let u = lo+(hi-lo)*0.46, v = lo+(hi-lo)*0.49
      quad(point(u,m-0.055,0.069),point(u,m+0.055,0.069),
           point(v,m+0.055,0.069),point(v,m-0.055,0.069),.marking,ochre)
      if bridge {
        // Diagonal bands stop short of the guard posts.
        for j in 0..<4 {
          let a = lo+(hi-lo)*Float(j)*0.25
          let b = a+(hi-lo)*0.055
          let slant = (hi-lo)*0.10
          let edge = side * 5.15
          quad(point(a,edge-0.22,0.069),point(a+slant,edge+0.22,0.069),
               point(b+slant,edge+0.22,0.069),point(b,edge-0.22,0.069),.marking,ochre)
        }
      }
    }
  }

  /// Site-owned trim follows the existing station canopy and warehouse roofs.
  /// The lit lenses use the existing dusk response without adding light passes.
  mutating func regionalRoadDetail(_ sector: RegionalAtlas.Sector) {
    let lower = sector.lower, upper = lower + SIMD2<Float>(repeating:RegionalAtlas.sectorSize)
    let steel = V3(0.083,0.10,0.106), enamel = V3(0.72,0.74,0.69)
    for site in RegionalAtlas.sites {
      let p = site.center
      guard p.x>=lower.x, p.x<upper.x, p.y>=lower.y, p.y<upper.y else { continue }
      switch site.kind {
      case .station:
        // Projecting amber station roundels, fixed to the outer fascia.
        let y = RegionalAtlas.ground(p)+3.65
        for i in [-2,0,2] {
          let x = p.x + 11.2*Float(i), z = site.bounds.upper.y + 4.52
          box([x,y-0.41,z],[0.16,0.67,0.17],.metal,steel)
          for j in 0..<16 {
            let a = Float(j)*Float.pi/8, b = Float(j+1)*Float.pi/8
            let v = V3(cos(a),sin(a),0), w = V3(cos(b),sin(b),0)
            let center = V3(x,y,z+0.09)
            quad(center+v*0.33,center+v*0.49,center+w*0.49,center+w*0.33,
                 .streetLamp,[0.92,0.44,0.035])
          }
          box([x,y,z+0.125],[1.43,0.33,0.062],.painted,[0.025,0.094,0.167])
          for sign: Float in [-1,1] {
            box([x+sign*0.53,y,z+0.16],[0.17,0.04,0.021],.painted,enamel)
          }
        }
      case .warehouse:
        let y = RegionalAtlas.ground(p) + site.height
        for sign: Float in [-1,1] {
          let x = p.x + sign*11.4, z = site.bounds.lower.y + 0.65
          box([x,y+1.06,z],[0.58,0.27,0.56],.metal,steel)
          box([x,y+1.74,z],[0.13,1.68,0.13],.metal,steel)
          box([x,y+2.54,z],[1.64,0.10,0.14],.metal,steel)
          for turn: Float in [-1,1] {
            let lamp = x+turn*0.47
            box([lamp,y+2.86,z],[0.72,0.58,0.24],.metal,steel)
            box([lamp,y+2.86,z-0.13],[0.61,0.47,0.036],.streetLamp,enamel)
            box([lamp,y+3.154,z-0.08],[0.79,0.043,0.45],.metal,steel)
          }
        }
      default: continue
      }
    }
  }
}
