import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Append last. The coarse draw stops before the small, self-contained groups.
  /// Keep the whole canopy, balconies, hanging cloth and lights in both tiers.
  mutating func marketStreetDetails(_ sector: RegionalAtlas.Sector) {
    typealias Market = RegionalAtlas.CoastMarket
    let lower = sector.lower
    let upper = lower + SIMD2(repeating: RegionalAtlas.sectorSize)
    guard lower.y <= Market.front, Market.front < upper.y else { return }
    var bays: [(Int,V3)] = []
    for (index,x) in Market.bays.enumerated() where lower.x <= x && x < upper.x {
      let origin = V3(x, RegionalAtlas.surface([x,Market.front]), Market.front)
      bays.append((index,origin))
      marketBalcony(origin,index)
      marketPendants(origin,index)
    }
    guard !bays.isEmpty else { return }
    let prior = batches[.painted]?.count ?? 0
    for (index,origin) in bays {
      let points = ProgressiveScatter2D(seed: UInt64(index))
      let z = Market.planter
      let soil = V3(origin.x, RegionalAtlas.surface([origin.x,z]) + 0.45, z)
      // Deliberately mixed river stone colours. Half the bed is a timber seat.
      for i in 0..<14 {
        let q = points.point(at: UInt32(i))
        let x = (q.x - 0.5) * 3.18
        let offset = x < 0 ? x - 0.26 : x + 0.26
        let center = soil + V3(offset, -0.009, q.y*0.77 - 0.21)
        let pigment = V3(0.25,0.2,0.14) + V3(0.08,0.13,0.18)*q.y
        marketCobble(center,radius:0.042 + q.y*0.053,angle:q.x*13,tint:pigment)
      }
      // Exposed fixings sit on the two existing jambs. The lowest course
      // is above the ramp and neither side enters a doorway.
      for side: Float in [-1,1] {
        let post = origin + V3(side*4.67,0,0.009)
        for k in 0..<3 {
          let p = post + V3(0,1.68+Float(k)*0.35,0)
          box(p,[0.157,0.042,0.039],.painted,[0.34,0.19,0.068])
        }
      }
    }
    if prior > 0 { regionalPaintedPrefix = prior }
  }

  private mutating func marketCobble(_ center: V3, radius: Float, angle: Float, tint: V3) {
    let crown = center + V3(radius*0.13,radius*0.81,-radius*0.11)
    func rim(_ i: Int) -> V3 {
      let theta = angle + Float(i%6) * (.pi/3)
      return center + V3(cos(theta)*radius,0,sin(theta)*radius*0.76)
    }
    for i in 0..<6 {
      let a = rim(i+1), b = rim(i)
      let normal = simd_normalize(simd_cross(a-crown,b-crown))
      for p in [crown,a,b] {
        batches[.painted,default:[]].append(QuarterVertex(p,normal,[p.x,p.z],tint))
      }
    }
  }

  private mutating func marketBalcony(_ origin: V3, _ index: Int) {
    // Handloom lengths draped over the timber rail, with varying lengths by shop.
    let rail = origin + V3(Float((index+1)%3-1)*3.05,5.12,1.11)
    let palettes: [V3] = [[0.087,0.29,0.32],[0.61,0.17,0.047],[0.52,0.025,0.11],
                          [0.19,0.13,0.31],[0.063,0.24,0.41],[0.68,0.36,0.093]]
    let pigment = palettes[index % palettes.count]
    let border = V3(0.87,0.68,0.34)
    let phase = Float(index)*1.756
    let width: Float = 0.71 + 0.18*Float(index%3)
    let length: Float = 0.72 + 0.12*cos(phase)
    let center = index.isMultiple(of:2) ? Float(-0.49) : Float(0.49)
    func at(_ k: Int, _ t: Float) -> V3 {
      let u = Float(k)/10
      let wave = sin(phase+Float(k)*2.18)
      let offset = t < 0 ? -0.08 : 0.073 + t*(0.053+0.036*wave)
      let drop = t < 0 ? 0 : t*(length+0.05*u+0.025*wave)
      return rail + V3(center+width*(u-0.5),-drop,offset)
    }
    for k in 0..<10 {
      func stripe(_ a: Float,_ b: Float,_ tint: V3) {
        quad(at(k,a),at(k,b),at(k+1,b),at(k+1,a),.painted,tint)
      }
      stripe(-1,0,pigment)
      stripe(0,0.81,pigment)
      stripe(0.81,0.89,border)
      stripe(0.89,1,pigment*0.71)
    }
    let planter = rail + V3(-center*1.46,-0.78,-0.35)
    box(planter,[0.8,0.22,0.34],.firedBrick,[0.55,0.27,0.115])
    let scatter = ProgressiveScatter2D(seed: 100+UInt64(index))
    for i in 0..<13 {
      let q = scatter.point(at: UInt32(i))
      let root = planter + V3(q.x*0.68-0.34,0.103,q.y*0.18-0.09)
      let rise = 0.21 + q.x*0.13
      let tint = V3(0.094,0.28,0.035)*(0.72+0.39*q.y)
      let arc = V3(cos(q.y*6.28),0,sin(q.y*6.28))
      let side = simd_cross(V3(0,1,0),arc)*0.084
      let shoulder = root + arc*0.14 + V3(0,rise,0)
      let tip = root + arc*0.33 + V3(0,rise*0.71,0)
      let normal = simd_normalize(V3(0,0.33,0) - arc*(rise*0.71))
      let a = QuarterVertex(root,normal,[0.5,0],tint*0.6)
      let b = QuarterVertex(shoulder-side,normal,[0,0.35],tint)
      let c = QuarterVertex(shoulder+side,normal,[1,0.35],tint)
      let d = QuarterVertex(tip,normal,[0.5,0.58],tint*1.13)
      batches[.districtLeaf,default:[]] += [a,b,c,c,b,d]
    }
  }

  private mutating func marketPendants(_ origin: V3, _ index: Int) {
    let trim = V3(0.29,0.167,0.049)
    let glass = index.isMultiple(of:2) ? V3(1,0.61,0.23) : V3(1,0.84,0.51)
    for side: Float in [-1,1] {
      let hook = origin + V3(side*3.82,2.53,0.8)
      box(hook+[0,0.372,0],[0.025,0.19,0.025],.wood,trim)
      func ring(_ i: Int, _ r: Float, _ y: Float) -> V3 {
        let a = Float(i%6)*(.pi/3)
        return hook + V3(cos(a)*r,y,sin(a)*r)
      }
      for i in 0..<6 {
        func band(_ r0: Float,_ r1: Float,_ y0: Float,_ y1: Float,_ f: Finish,_ tint: V3) {
          quad(ring(i,r0,y0),ring(i,r1,y1),ring(i+1,r1,y1),ring(i+1,r0,y0),f,tint)
        }
        band(0.08,0.127,0,0.058,.wood,trim)
        band(0.127,0.107,0.058,0.214,.lampDiffuser,glass)
        band(0.14,0.018,0.214,0.285,.wood,trim)
      }
    }
  }
}
