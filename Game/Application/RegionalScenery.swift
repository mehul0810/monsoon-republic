import MonsoonWorld
import simd

extension QuarterStreetscape {
  init(region sector: RegionalAtlas.Sector) {
    self.init()
    let origin=sector.lower, size=RegionalAtlas.sectorSize
    func owns(_ p: SIMD2<Float>) -> Bool {
      p.x>=origin.x && p.x<origin.x+size && p.y>=origin.y && p.y<origin.y+size
    }
    let step: Float=10, count=Int(size/step)
    func vertex(_ p: SIMD2<Float>) -> V3 { [p.x,RegionalAtlas.ground(p),p.y] }
    let grid=(0...count).map { z in (0...count).map { x in vertex(origin+[Float(x)*step,Float(z)*step]) } }
    for z in 0..<count { for x in 0..<count {
      let a=grid[z][x], b=grid[z+1][x], c=grid[z+1][x+1], d=grid[z][x+1]
      let center=SIMD2(a.x+step/2,a.z+step/2)
      if CityPlan.bounds.contains(center) { continue }
      let bank=RegionalAtlas.bank(center)
      let green: V3
      if a.y>530 { green = a.y>690+40*sin(a.x/66) ? [0.86,0.89,0.88] : [0.35,0.38,0.36] }
      else if bank<22 { green = [0.41,0.37,0.26] }
      else if center.y < -700 && center.x < 1300 {
        let band=Int(floor((a.y+2*sin(center.x/79))/3.6)) & 3
        green = [V3(0.30,0.38,0.17),V3(0.37,0.40,0.21),V3(0.25,0.32,0.14),V3(0.40,0.37,0.20)][band]
      } else { green = center.x < -1350 ? [0.21,0.31,0.16] : [0.35,0.36,0.24] }
      let onApron = (2110..<2230).contains(center.x) && (370..<440).contains(center.y)
      let finish: Finish = onApron ? .quaySlab : .cement
      let tint: V3 = onApron ? [0.33,0.315,0.28] : green
      if center.y == RegionalAtlas.berthLip.upper.y+step/2 &&
          center.x > RegionalAtlas.berthLip.lower.x && center.x < RegionalAtlas.berthLip.upper.x {
        let bed = RegionalAtlas.waterLevel(center)-0.65
        let lowA=V3(a.x,bed,a.z), lowD=V3(d.x,bed,d.z)
        terrainTriangle(lowA,b,c,tint,finish)
        terrainTriangle(lowA,c,lowD,tint,finish)
      } else {
        terrainTriangle(a,b,c,tint,finish)
        terrainTriangle(a,c,d,tint,finish)
      }
      // Only emit water where a local bank touches this cell. The underlying bank
      // intersects the water surface, trimming it to the shoreline in the depth pass.
      if bank<8 {
        func water(_ p: V3) -> V3 { [p.x,RegionalAtlas.waterLevel([p.x,p.z]),p.z] }
        let port = (1660...2450).contains(center.x) && center.y > 400
        quad(water(a),water(b),water(c),water(d),port ? .harbourWater : .window,
             port ? [0.044,0.129,0.122] : [0.075,0.29,0.29])
      }
    }}
    let road=RegionalAtlas.road
    func direction(_ i: Int) -> SIMD2<Float> {
      simd_normalize([road[i+1].x-road[i].x,road[i+1].z-road[i].z])
    }
    func shoulder(_ i:Int) -> SIMD2<Float> {
      let a=direction(max(0,i-1)), b=direction(min(road.count-2,i)), tangent=simd_normalize(a+b)
      return SIMD2(-tangent.y,tangent.x)/max(0.4,simd_dot(tangent,b))
    }
    for i in 1..<road.count {
      let a=road[i-1], b=road[i], av=SIMD2(a.x,a.z), bv=SIMD2(b.x,b.z)
      if min(av.x,bv.x)>origin.x+size+8 || max(av.x,bv.x)<origin.x-8 ||
          min(av.y,bv.y)>origin.y+size+8 || max(av.y,bv.y)<origin.y-8 { continue }
      let n=Int(ceil(simd_distance(av,bv)/6)), sa=shoulder(i-1), sb=shoulder(i)
      func point(_ t:Float,_ offset:Float,_ lift:Float) -> V3 {
        let p=av+(bv-av)*t+(sa+(sb-sa)*t)*offset
        return [p.x,a.y+(b.y-a.y)*t+lift,p.y]
      }
      for j in 0..<n {
        let lo=Float(j)/Float(n), hi=Float(j+1)/Float(n), mid=(lo+hi)/2
        let center=av+(bv-av)*mid
        if !owns(center) || CityPlan.bounds.contains(center) { continue }
        quad(point(lo,-5.5,0.061), point(lo,5.5,0.061),point(hi,5.5,0.061),point(hi,-5.5,0.061),.asphalt,[0.105,0.104,0.094])
        quad(point(lo,-0.065,0.069),point(lo,0.065,0.069),point(mid,0.065,0.069),point(mid,-0.065,0.069),.marking,[0.72,0.64,0.46])
        if RegionalAtlas.bank(center)>=44 {
          for sign:Float in [-1,1] {
            let a=point(lo,sign*7.4,0), b=point(hi,sign*7.4,0)
            let outerA=V3(a.x,RegionalAtlas.meshGround([a.x,a.z])+0.018,a.z)
            let outerB=V3(b.x,RegionalAtlas.meshGround([b.x,b.z])+0.018,b.z)
            quad(point(lo,sign*5.5,0.06),point(hi,sign*5.5,0.06),outerB,outerA,.cement,[0.38,0.35,0.28])
          }
        }
        if RegionalAtlas.bank(center)<44 {
          for sign: Float in [-1,1] {
            let edge=sign*5.5
            quad(point(lo,edge,0.06),point(hi,edge,0.06),point(hi,edge,-0.85),point(lo,edge,-0.85),.castConcrete,[0.39,0.38,0.31])
            quad(point(lo,edge,0.66),point(hi,edge,0.66),point(hi,edge,0.81),point(lo,edge,0.81),.metal,[0.32,0.34,0.29])
            box(point(lo,edge,0.44),[0.22,0.79,0.22],.castConcrete,[0.55,0.51,0.42])
          }
          if j.isMultiple(of:4) {
            let y=RegionalAtlas.ground(center)-1, top=point(mid,0,-0.2).y
            if top>y { box([center.x,(y+top)/2,center.y],[3.2,top-y,3.8],.castConcrete,[0.38,0.37,0.29]) }
          }
        }
      }
    }
    for site in RegionalAtlas.sites where owns(site.center) { regionalSite(site) }
    if owns(RegionalAtlas.berthLip.lower) { sagarBerth() }
    let cellsX=Int(floor(origin.x/32))...Int(floor((origin.x+size)/32))
    let cellsZ=Int(floor(origin.y/32))...Int(floor((origin.y+size)/32))
    for z in cellsZ { for x in cellsX {
      if let g=RegionalAtlas.tree(cellX:x,cellZ:z), owns(g.center) { nativeTree(g) }
    }}
    // The freight siding follows the river terrace behind Sangam's station.
    if origin.x < 1190 && origin.x+size > 280 && origin.y <= -1278 && origin.y+size > -1278 {
      let start=max(280,Int(origin.x)), end=min(1190,Int(origin.x+size))
      for x in stride(from:start,to:end,by:2) {
        let cx=Float(x)+1, z:Float = -1278, y=RegionalAtlas.meshGround([cx,z])
        box([cx,y+0.035,z],[2,0.14,3.1],.cement,[0.30,0.28,0.24])
        box([cx,y+0.12,z],[0.24,0.16,2.55],.wood,[0.23,0.18,0.13])
        for rail:Float in [-0.8375,0.8375] { box([cx,y+0.25,z+rail],[2,0.17,0.085],.metal,[0.34,0.31,0.27]) }
      }
    }
  }
  private mutating func nativeTree(_ g:RegionalAtlas.Grove) {
    let root=V3(g.center.x,RegionalAtlas.meshGround(g.center),g.center.y)
    let height:Float=(g.mangrove ? 4.0 : 9.0)+Float(g.seed%5)*0.38
    let fork=root+V3(0.2,height*0.36,-0.08)
    func taper(_ a:V3,_ b:V3,_ r:Float,_ top:Float,_ finish:Finish,_ tint:V3) {
      for i in 0..<8 {
        let t=Float(i)*Float.pi/4,u=Float(i+1)*Float.pi/4
        let f=V3(cos(t),0,sin(t)),n=V3(cos(u),0,sin(u))
        quad(a+f*r,b+f*top,b+n*top,a+n*r,finish,tint)
      }
    }
    let bark=V3(0.25,0.21,0.16)
    taper(root,fork,0.28,0.20,.wood,bark)
    if g.mangrove {
      for i in 0..<7 {
        let t=Float(i)*2*Float.pi/7+Float(g.seed%7)
        let radial=V3(cos(t),0,sin(t))
        taper(root+radial*1.43,fork,0.08,0.15,.wood,bark)
        let tip=fork+radial*1.37+V3(0,height*0.42,0)
        taper(fork,tip,0.16,0.09,.wood,bark)
        taper(tip-[0,0.42,0],tip+[0,0.69,0],1.67,0.68,.painted,[0.16,0.28,0.14])
      }
    } else {
      for tier in 0..<4 {
        let h=height*(0.20+Float(tier)*0.15)
        taper(root+[0,h,0],root+[0,h+height*0.37,0],height*(0.24-Float(tier)*0.039),0.09,.painted,
              [0.13+Float(tier)*0.008,0.23+Float(tier)*0.01,0.15])
      }
    }
  }
  private mutating func terrainTriangle(_ a: V3,_ b: V3,_ c: V3,_ color: V3, _ finish: Finish) {
    let normal=simd_normalize(simd_cross(b-a,c-a))
    for p in [a,b,c] {
      let lamp = RegionalAtlas.transitShedCenter + SIMD2(Self.shedLampOffset.x,Self.shedLampOffset.z)
      let uv = finish == .quaySlab
        ? SIMD2(p.x-lamp.x,(p.z-lamp.y)/Self.shedBaySpacing)
        : SIMD2(p.x/3,p.z/3)
      batches[finish,default:[]].append(QuarterVertex(p,normal,uv,color))
    }
  }
  private mutating func regionalSite(_ site: RegionalAtlas.Site) {
    let p=site.center, size=site.bounds.upper-site.bounds.lower, h=site.height
    let y=RegionalAtlas.ground(p), stone=V3(0.54,0.396,0.28), teal=V3(0.13,0.255,0.225)
    let bottom=min(y-1,RegionalAtlas.ground(site.bounds.lower)-1,RegionalAtlas.ground(site.bounds.upper)-1)
    func block(_ dx:Float,_ level:Float,_ dz:Float,_ w:Float,_ height:Float,_ d:Float,_ f:Finish,_ rgb:V3) {
      box([p.x+dx,y+level,p.y+dz],[w,height,d],f,rgb)
    }
    switch site.kind {
    case .gate:
      // A sandstone river toll chhatri, with a deep columned verandah, bracketed
      // eaves, cut-stone steps, and a shallow eight-sided copper dome.
      let face: Float = p.y < -1370 ? 1 : -1
      wall(site.bounds,bottom,y+0.7,.castConcrete,stone)
      for i in 0..<3 {
        let dz=face*(size.y/2+0.5-Float(i)*0.25)
        block(0,0.10+Float(i)*0.09,dz,2.65,0.20+Float(i)*0.18,0.40,.castConcrete,stone)
      }
      block(0,2.20,-face*1.13,size.x-0.65,3.1,size.y-2.8,.limeRender,[0.64,0.48,0.33])
      for x: Float in [-3.8,-1.32,1.32,3.8] {
        let z=face*(size.y/2-0.43)
        block(x,0.93,z,0.59,0.46,0.59,.castConcrete,stone)
        block(x,2.33,z,0.36,2.42,0.36,.firedBrick,stone)
        block(x,3.56,z,0.67,0.29,0.67,.castConcrete,stone)
        block(x,3.77,z,0.89,0.19,0.89,.castConcrete,stone)
      }
      block(0,3.96,0,size.x+0.5,0.32,size.y+0.5,.castConcrete,stone)
      block(0,4.21,0,size.x+0.9,0.16,size.y+0.9,.castConcrete,stone*0.78)
      for i in 0..<12 {
        func dome(_ j:Int,_ level:Int)->V3 {
          let angle=Float(j)*Float.pi/6, radii:[Float]=[2.14,2.0,1.54,0.75,0.14]
          let heights:[Float]=[4.26,4.78,5.40,5.93,6.15]
          return [p.x+radii[level]*cos(angle),y+heights[level],p.y+radii[level]*sin(angle)]
        }
        for ring in 0..<4 { quad(dome(i,ring),dome(i,ring+1),dome(i+1,ring+1),dome(i+1,ring),.metal,teal) }
      }
      block(0,6.42,0,0.14,0.59,0.14,.metal,[0.52,0.39,0.19])
      let westEdge=p.x-size.x/2
      block(-size.x/2-0.05,3.82,0,0.12,0.53,3.86,.painted,[0.13,0.22,0.20])
      letters("SANGAM GHAT",x:westEdge-0.12,y:y+3.82,z:p.y,side:-1,pitch:0.055)
      for i in -1...1 {
        block(Float(i)*2.18,2.0,face*0.99,1.10,1.88,0.09,.wood,[0.23,0.14,0.085])
      }
    case .rampart:
      wall(site.bounds,bottom,y+h,.castConcrete,stone)
      let alongX=size.x>size.y
      for i in 0..<Int(max(size.x,size.y)/2.2) {
        let d=Float(i)*2.2-max(size.x,size.y)/2+1.1
        block(alongX ? d : 0,h+0.36,alongX ? 0 : d,1.20,0.72,1.20,.castConcrete,stone)
      }
    case .transitShed:
      sagarShed(site)
    case .freightStack:
      sagarFreight(site)
    case .crane:
      if p.x > 2150 { sagarCrane(at: [p.x,RegionalAtlas.meshGround(p),p.y]); return }
      block(0,h/2,0,1.6,h,2.3,.metal,[0.48,0.26,0.12])
      block(6.4,h,0,22,1.24,2.6,.metal,[0.55,0.34,0.15])
      block(14,h-4,0,0.15,7,0.15,.metal,teal)
    default:
      let residential=site.kind == .courtyard || site.kind == .hut
      wall(site.bounds,bottom,y+h,residential ? .firedBrick : .castConcrete,residential ? stone : [0.50,0.52,0.49])
      let levels=max(1,Int(h/3.3))
      for j in 0..<levels {
        block(0,Float(j)*3.2+1.84,size.y/2+0.02,size.x*0.80,1.24,0.08,.window,teal)
      }
      block(0,h+0.12,0,size.x+0.6,0.24,size.y+0.7,.metal,[0.36,0.36,0.31])
      if site.kind == .station { block(0,3.07,size.y/2+1.8,size.x,0.21,5.2,.metal,teal) }
    }
  }
}

extension QuarterStreetscape {
  /// A coarse underlay establishes the mountain horizon beyond the active sector ring.
  /// The near mesh sits above the underlay throughout the playable part of the valley.
  static func regionalHorizon() -> Self {
    var kit=Self()
    for z in stride(from:-3000,to:-900,by:100) {
      for x in stride(from:-3000,to:3000,by:100) {
        func p(_ dx:Int,_ dz:Int)->V3 {
          let q=SIMD2(Float(x+dx),Float(z+dz))
          return [q.x,RegionalAtlas.ground(q)-135,q.y]
        }
        let a=p(0,0),b=p(0,100),c=p(100,100),d=p(100,0)
        let altitude=(a.y+b.y+c.y+d.y)/4
        if altitude>0 {
          kit.quad(a,b,c,d,.distantLand,altitude>455 ? [0.81,0.85,0.86] : [0.28,0.36,0.31])
        }
      }
    }
    return kit
  }
}
