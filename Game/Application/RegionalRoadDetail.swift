import AegisCore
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

  /// Low flexible verge growth. Sample from the engine's deterministic scatter
  /// sequence, beyond the existing walking/vehicle shoulder. The test
  /// renderer never needs extra collision objects for grass blades.
  struct RoadVergeSample: Equatable {
    let progress, offset, width, height, angle: Float
    let tint: V3
  }

  static func roadVergeSamples(segment:Int,strip:Int) -> [RoadVergeSample] {
    let seed=UInt64(truncatingIfNeeded:segment) &* 0x9e3779b9 ^ UInt64(truncatingIfNeeded:strip) &* 0x85ebca77
    let scatter=ProgressiveScatter2D(seed:seed)
    let sides: [Float] = [-1,1]
    return sides.enumerated().flatMap { sideIndex,side in
      (0..<2).map { clump in
        let p=scatter.point(at:UInt32(sideIndex*8+clump*2))
        let q=scatter.point(at:UInt32(sideIndex*8+clump*2+1))
        return RoadVergeSample(progress:0.13+0.74*p.x,offset:side*(8.3+2.2*p.y),
          width:0.30+0.36*q.x,height:0.20+0.32*q.y,angle:p.y*2*Float.pi,
          tint:V3(0.055,0.107,0.032)+V3(0.055,0.055,0.008)*q.x)
      }
    }
  }

  /// A second, deeper band grows in irregular stands. Reuse the same
  /// flexible blades, terrain fit, site clearance and 6 m strip ownership.
  static func coastalScrub(segment:Int,strip:Int) -> [RoadVergeSample] {
    guard (1...5).contains(segment),strip>=0 else { return [] }
    let seed=UInt64(segment) &* 0x9239f8b9 ^ UInt64(strip) &* 0x73acd723
    let scatter=ProgressiveScatter2D(seed:seed)
    var result = [RoadVergeSample]()
    for (i,sign) in [Float(-1),1].enumerated() {
      let stand=scatter.point(at:UInt32(i))
      if stand.y < 0.32 { continue }
      let offset=11.5+4.6*stand.x
      for j in 0..<(stand.y>0.82 ? 4 : 2) {
        let a=scatter.point(at:UInt32(2+i*8+2*j))
        let b=scatter.point(at:UInt32(3+i*8+2*j))
        let height=0.38+1.12*b.x*stand.y
        let tint=V3(0.027,0.077,0.018)+V3(0.134,0.098,0.008)*b.y
        result.append(.init(progress:0.02+0.96*a.x,offset:sign*(offset+2.4*a.y),
                            width:0.65+1.31*stand.y,height:height,angle:b.y*2*Float.pi,tint:tint))
      }
    }
    return result
  }

  mutating func roadVergeScrub(segment:Int,strip:Int,lo:Float,hi:Float,
                              point:(Float,Float,Float)->V3) {
    var samples = Self.roadVergeSamples(segment:segment,strip:strip)
    let center = point((lo+hi)/2,0,0)
    if (320...2010).contains(center.x) && !RegionalAtlas.rebuilt {
      samples += Self.coastalScrub(segment:segment,strip:strip)
    }
    for sample in samples {
      let world=point(lo+(hi-lo)*sample.progress,sample.offset,0)
      let p=SIMD2<Float>(world.x,world.z)
      guard !CityPlan.bounds.contains(p),RegionalAtlas.bounds.contains(p),
            RegionalAtlas.carriageway(p).distance>7.7,RegionalAtlas.bank(p)>18,
            !RegionalAtlas.sites.contains(where:{ $0.bounds.contains(p,margin:sample.width+0.25) }),
            RegionalFootways.clear(p,radius:sample.width+0.95),
            RegionalAtlas.passable(p,radius:sample.width*0.5) else { continue }
      vergeReeds(sample, at:p)
    }
  }

  /// The eastern grove already reserves 7 m clear of walks and 14.5 m
  /// from the road. Keep the entire understory within 6 m of its host tree.
  /// The trunk owns the clumps even when they extend across a cell edge.
  mutating func groveUnderstory(_ tree: RegionalAtlas.Grove) {
    let scatter = ProgressiveScatter2D(seed:UInt64(tree.seed) ^ 0x9b76104e)
    let stand = scatter.point(at:0)
    for j in 0..<(3 + Int(stand.x*3)) {
      let a = scatter.point(at:UInt32(j*2+1))
      let b = scatter.point(at:UInt32(j*2+2))
      let angle = (stand.y+a.x*0.81)*2*Float.pi
      let offset = 1.1+2.9*a.y
      let p = tree.center + SIMD2(cos(angle),sin(angle))*offset
      let tint = V3(0.027,0.075,0.013)+V3(0.054,0.069,0.015)*b.x
      let patch = RoadVergeSample(progress:0,offset:offset,width:0.72+0.94*b.y,
        height:(tree.palm ? 0.51 : 0.30)+0.72*b.x,angle:angle,tint:tint)
      vergeReeds(patch,at:p)
    }
  }

  /// Keep each patch within the existing 32-triangle scrub budget. Bases
  /// are buried on the ground mesh and fixed against the wind. Each fan
  /// leans out from a separate crown and has a sun-bleached upper surface.
  mutating func vergeReeds(_ sample: RoadVergeSample, at p: SIMD2<Float>) {
    let origin = V3(p.x,0,p.y)
    var lattice = [SIMD2<Float>:Float]()
    func seated(_ v:V3) -> V3 {
      let ground = RegionalAtlas.meshGround([v.x,v.z]) { q in
        if let h = lattice[q] { return h }
        let h = RegionalAtlas.ground(q)
        lattice[q] = h
        return h
      }
      return V3(v.x,v.y+ground,v.z)
    }
    let w = sample.width
    let straw = V3(0.32,0.235,0.095)
    var leaves = [QuarterVertex]()
    leaves.reserveCapacity(96)
    for group in 0..<8 {
      let heading = sample.angle + Float(group)*2.39996
      let outward = V3(cos(heading),0,sin(heading))
      let radial = 0.08 + 0.48 * Float(group) / 7
      let root = origin + outward * (radial*w) - V3(0,0.095,0)
      let dry = 0.5 + 0.5 * sin(heading*3.1 + p.x*0.09)
      let tone = sample.tint*(1-0.52*dry) + straw*(0.35*dry)
      for j in 0..<4 {
        let angle = heading + Float(j)*0.83 - 1.22
        let dir = V3(cos(angle),0,sin(angle))
        let tangent = V3(-dir.z,0,dir.x)
        let reach = 0.5+0.5*cos(3.73*angle+heading)
        let base = root + tangent*((Float(j)-1.5)*0.043*w)
        let tip = base + dir*((0.16+0.19*reach)*w)
          + V3(0,0.095+sample.height*(0.43+0.57*reach)*(1.04-0.45*radial),0)
        let half = tangent*(w*(0.049+0.048*dry))
        let a = seated(base-half), b = seated(base+half), c = seated(tip)
        let normal = simd_normalize(simd_cross(b-a,c-a))
        leaves.append(QuarterVertex(a,normal,[0,0],tone*0.38))
        leaves.append(QuarterVertex(b,normal,[1,0],tone*0.61))
        leaves.append(QuarterVertex(c,normal,[0.5,1],tone*(1.29+0.35*reach)))
      }
    }
    batches[.districtLeaf,default:[]] += leaves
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
