import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  init(region sector: RegionalAtlas.Sector) {
    self.init()
    let origin=sector.lower, size=RegionalAtlas.sectorSize
    func owns(_ p: SIMD2<Float>) -> Bool {
      p.x>=origin.x && p.x<origin.x+size && p.y>=origin.y && p.y<origin.y+size
    }
    appendTerrain(sector)
    if RegionalAtlas.CoastMarket.showcase { marketVerge(sector) }
    if RegionalAtlas.landscape { regionalPromenade(sector) }
    if RegionalAtlas.CoastMarket.enabled { coastMarket(sector) }
    if RegionalAtlas.enhanced { regionalRoadDetail(sector) }
    appendFootways(sector)
    if owns([767,RegionalAtlas.sangamRailZ]) { appendSangamCrossing() }
    let road=RegionalAtlas.road
    var terminalVertices: [V3:QuarterVertex] = [:]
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
      let segmentLength=simd_distance(av,bv)
      let n=Int(ceil(segmentLength/6)), sa=shoulder(i-1), sb=shoulder(i)
      func point(_ t:Float,_ offset:Float,_ lift:Float) -> V3 {
        let p=av+(bv-av)*t+(sa+(sb-sa)*t)*offset
        let original=a.y+(b.y-a.y)*t
        // The old mitered ribbon interpolates height along its centreline. Near
        // the terminal, ease its slight skew onto the collision surface so the
        // player, gravel and asphalt meet at the same height across the width.
        let remaining=(1-t)*segmentLength
        let blend=i == road.count-1 ? 1-simd_smoothstep(18,30,remaining) : 0
        let height=blend > 0 ? original+(RegionalAtlas.carriageway(p).height-original)*blend : original
        return [p.x,height+lift,p.y]
      }
      for j in 0..<n {
        let lo=Float(j)/Float(n), hi=Float(j+1)/Float(n), mid=(lo+hi)/2
        let center=av+(bv-av)*mid
        if !owns(center) || CityPlan.bounds.contains(center) { continue }
        let terminal = i == road.count-1 && (1-hi)*segmentLength < 15
        if terminal {
          wornTerminalRoad(lo:lo,hi:hi,segmentLength:segmentLength,point:point,cache:&terminalVertices)
        } else {
          quad(point(lo,-5.5,0.061), point(lo,5.5,0.061),point(hi,5.5,0.061),point(hi,-5.5,0.061),.asphalt,[0.105,0.104,0.094])
          quad(point(lo,-0.065,0.069),point(lo,0.065,0.069),point(mid,0.065,0.069),point(mid,-0.065,0.069),.marking,[0.72,0.64,0.46])
          if RegionalAtlas.enhanced { laneEdgeDetail(lo:lo,hi:hi,bridge:RegionalAtlas.bank(center)<44,point:point) }
        }
        if RegionalAtlas.bank(center)>=44 {
          for sign:Float in [-1,1] {
            let a=point(lo,sign*7.4,0), b=point(hi,sign*7.4,0)
            let outerA=V3(a.x,RegionalAtlas.meshGround([a.x,a.z])+(terminal ? 0 : 0.018),a.z)
            let outerB=V3(b.x,RegionalAtlas.meshGround([b.x,b.z])+(terminal ? 0 : 0.018),b.z)
            let innerA=point(lo,sign*5.5,terminal ? 0.061 : 0.06)
            let innerB=point(hi,sign*5.5,terminal ? 0.061 : 0.06)
            if terminal {
              if sign < 0 {
                terrainRoadTriangle(innerA,innerB,outerB,cache:&terminalVertices)
                terrainRoadTriangle(innerA,outerB,outerA,cache:&terminalVertices)
              } else {
                terrainRoadTriangle(innerA,outerB,innerB,cache:&terminalVertices)
                terrainRoadTriangle(innerA,outerA,outerB,cache:&terminalVertices)
              }
            } else {
              quad(innerA,innerB,outerB,outerA,.cement,[0.38,0.35,0.28])
            }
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
      if i == road.count-1 && owns(bv) {
        terminalCap(center:bv,altitude:b.y,axis:direction(i-1),cache:&terminalVertices)
      }
    }
    for site in RegionalAtlas.sites where owns(site.center) { regionalSite(site) }
    if RegionalAtlas.landscape { for block in RegionalAtlas.infill(in: sector) { regionalInfill(block) } }
    for building in DenseCoast.buildings where owns(building.lot.center) {
      denseBuilding(building)
    }
    if owns(RegionalAtlas.berthLip.lower) { sagarBerth() }
    if owns(SagarWorkShelter.center) { sagarWorkShelter() }
    let cellsX=Int(floor(origin.x/32))...Int(floor((origin.x+size)/32))
    let cellsZ=Int(floor(origin.y/32))...Int(floor((origin.y+size)/32))
    for z in cellsZ { for x in cellsX {
      if let g=RegionalAtlas.tree(cellX:x,cellZ:z), owns(g.center) { nativeTree(g) }
    }}
    if RegionalAtlas.landscape { RegionalGroundCover.nearScrub(in:sector,to:&self) }
    // The freight siding follows the river terrace behind Sangam's station.
    let railZ = RegionalAtlas.sangamRailZ
    if origin.x < 1190 && origin.x+size > 280 && origin.y <= railZ && origin.y+size > railZ {
      let start=max(280,Int(origin.x)), end=min(1190,Int(origin.x+size))
      for x in stride(from:start,to:end,by:2) {
        let cx=Float(x)+1, z = RegionalAtlas.sangamRailZ, y=RegionalAtlas.meshGround([cx,z])
        if (762..<772).contains(cx) { continue }
        box([cx,y+0.035,z],[2,0.14,3.1],.cement,[0.30,0.28,0.24])
        box([cx,y+0.12,z],[0.24,0.16,2.55],.wood,[0.23,0.18,0.13])
        for rail in RegionalAtlas.sangamRailOffsets { box([cx,y+0.25,z+rail],[2,0.17,0.085],.metal,[0.34,0.31,0.27]) }
      }
      if let train = RegionalAtlas.sangamTrain {
        let center = (train.lower+train.upper)*0.5
        if owns(center) { sangamLocal(at:center) }
      }
    }
    if RegionalAtlas.landscape { marketStreetDetails(sector) }
  }
  /// The pavement and gravel meet at a shared edge on the existing road plane.
  private mutating func wornTerminalRoad(lo:Float, hi:Float, segmentLength:Float,
                                         point:(Float,Float,Float)->V3,cache:inout [V3:QuarterVertex]) {
    let a = point(lo,-5.5,0.061), b = point(lo,5.5,0.061), c = point(hi,5.5,0.061)
    let normal = simd_normalize(simd_cross(b-a,c-a))
    func asphaltEnd(_ offset:Float) -> Float {
      let remaining = 7.5 + 2.4*sin(offset*1.7) + 1.1*sin(offset*4.1)
      return min(hi,max(lo,1-remaining/segmentLength))
    }
    for strip in 0..<11 {
      let left = -5.5 + Float(strip), right = left + 1
      let endLeft = asphaltEnd(left), endRight = asphaltEnd(right)
      let startLeft = point(lo,left,0.061), startRight = point(lo,right,0.061)
      let tipLeft = point(endLeft,left,0.061), tipRight = point(endRight,right,0.061)
      let finalLeft = point(hi,left,0.061), finalRight = point(hi,right,0.061)
      var pavement: [V3] = [], gravel: [V3] = []
      if endRight > lo { pavement += [startLeft,startRight,tipRight] }
      if endLeft > lo { pavement += [startLeft,tipRight,tipLeft] }
      if endRight < hi { gravel += [tipLeft,tipRight,finalRight] }
      if endLeft < hi { gravel += [tipLeft,finalRight,finalLeft] }
      for p in pavement {
        batches[.asphalt,default:[]].append(
          QuarterVertex(p,normal,[p.x*0.5,p.z*0.5],[0.105,0.104,0.094]))
      }
      for p in gravel {
        let vertex=terrainRoadVertex(p,cache:&cache)
        batches[.regionalGround,default:[]].append(vertex)
      }
    }
  }
  private func terrainRoadVertex(_ p:V3,cache:inout [V3:QuarterVertex]) -> QuarterVertex {
    if let vertex=cache[p] { return vertex }
    let xz=SIMD2(p.x,p.z), step:Float=10
    let normal=HeightfieldNormal.sample(west:RegionalAtlas.ground(xz-[step,0]),
      east:RegionalAtlas.ground(xz+[step,0]), north:RegionalAtlas.ground(xz-[0,step]),
      south:RegionalAtlas.ground(xz+[0,step]), spacing:[step,step]) ?? V3(0,1,0)
    let material=RegionalTerrainGrid.material(at:xz,height:RegionalAtlas.ground(xz),normal:normal)
    let vertex=QuarterVertex(p,normal,material.coverage,material.color)
    cache[p]=vertex
    return vertex
  }
  private mutating func terrainRoadTriangle(_ a:V3,_ b:V3,_ c:V3,cache:inout [V3:QuarterVertex]) {
    let vertices=[terrainRoadVertex(a,cache:&cache),terrainRoadVertex(b,cache:&cache),
                  terrainRoadVertex(c,cache:&cache)]
    batches[.regionalGround,default:[]] += vertices
  }
  private mutating func terminalCap(center:SIMD2<Float>,altitude:Float,axis:SIMD2<Float>,
                                    cache:inout [V3:QuarterVertex]) {
    let side=SIMD2(-axis.y,axis.x), count=32
    func p(_ radius:Float,_ angle:Float,_ y:Float) -> V3 {
      let q=center+(axis*cos(angle)+side*sin(angle))*radius
      return [q.x,y,q.y]
    }
    let middle=V3(center.x,altitude+0.061,center.y)
    for i in 0..<count {
      let a = -Float.pi/2+Float.pi*Float(i)/Float(count)
      let b = -Float.pi/2+Float.pi*Float(i+1)/Float(count)
      let innerA=p(5.5,a,altitude+0.061), innerB=p(5.5,b,altitude+0.061)
      func outer(_ angle:Float) -> V3 {
        let q=center+(axis*cos(angle)+side*sin(angle))*7.4
        return [q.x,RegionalAtlas.surface(q),q.y]
      }
      let outerA=outer(a), outerB=outer(b)
      terrainRoadTriangle(middle,innerB,innerA,cache:&cache)
      terrainRoadTriangle(innerA,innerB,outerB,cache:&cache)
      terrainRoadTriangle(innerA,outerB,outerA,cache:&cache)
    }
  }
  private mutating func nativeTree(_ g:RegionalAtlas.Grove) {
    if RegionalAtlas.landscape {
      RegionalCanopy(g).appendNear(to: &self)
      return
    }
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
    if RegionalAtlas.enhanced && (g.center.y > 260 || g.center.x < 0) {
      let up = V3(0,1,0)
      let spin = Float(g.seed%523)*0.012
      func radial(_ a: Float) -> V3 { [cos(a),0,sin(a)] }
      if g.mangrove {
        for j in 0..<4 {
          let r = radial(spin+Float(j)*1.57)
          let p = g.center + SIMD2(r.x,r.z)*1.39
          taper([p.x,RegionalAtlas.meshGround(p)-0.22,p.y],fork,0.094,0.15,.wood,bark)
        }
      }
      // Six staggered, overlapping crowns. The outer rim breaks up the
      // silhouette with drooping sprays, while the inner canopy stays anchored.
      let pigment = V3(0.043,0.124,0.028) + V3(0.007,0.014,0.002)*Float(g.seed%6)
      for j in 0..<6 {
        let azimuth = spin + Float(j)*2.39996
        let span: Float = j == 5 ? 0.04 : 0.36 + 0.068*cos(azimuth*3)
        let tip = fork + height*(radial(azimuth)*span + up*(0.34+0.055*Float(j)))
        taper(fork,tip,0.14,0.055,.wood,bark)
        let radius = height * (0.254+0.034*sin(azimuth))
        let crown = tip + up*(radius*0.43)
        let hue = pigment * (0.82+0.075*Float(j))
        func point(_ dir: V3, _ lift: Float, _ scale: Float, _ mobility: Float) -> QuarterVertex {
          let p = crown + radius*(dir*scale + up*lift)
          let n = simd_normalize(dir*scale + up*(lift+0.21))
          return QuarterVertex(p,n,[0.5,mobility],hue*(0.82+0.46*lift))
        }
        let peak = point(.zero,0.88,0,0)
        let low = point(.zero,-0.69,0,0)
        for k in 0..<8 {
          func sector(_ i: Int) -> (top:QuarterVertex,edge:QuarterVertex) {
            let a = azimuth+Float(i%8)*(.pi/4)
            let r = radial(a)
            return (point(r,0.54+0.1*sin(a*3),0.76,0.25),
                    point(r,-0.09+0.16*cos(a*5),1+0.13*sin(a*3),0.53))
          }
          let a = sector(k), b = sector(k+1)
          let spray = point(radial(azimuth+(Float(k)+0.5)*(.pi/4)),-0.39,1.22,1)
          batches[.districtLeaf,default:[]] += [
            peak,b.top,a.top, a.top,b.top,b.edge, a.top,b.edge,a.edge,
            low,a.edge,b.edge, a.edge,b.edge,spray
          ]
        }
      }
    } else if g.mangrove {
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
  private mutating func regionalSite(_ site: RegionalAtlas.Site) {
    let p=site.center, size=site.bounds.upper-site.bounds.lower, h=site.height
    let y=RegionalAtlas.ground(p), stone=V3(0.54,0.396,0.28), teal=V3(0.13,0.255,0.225)
    if RegionalAtlas.enhanced { regionalArchitecture(site) }
    if RegionalAtlas.landscape {
      tradeAttachments(site)
      districtApron(site)
    }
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
    case .courtyard, .hut:
      if let index = RegionalAtlas.sites.firstIndex(where: { $0.bounds == site.bounds }),
         let home = RegionalHomes.home(forSite: index) {
        regionalHome(home, site: site)
        if RegionalAtlas.landscape { regionalRoofscape(site, home: home) }
      }
    case .transitShed:
      sagarShed(site)
    case .shop:
      if let index = RegionalAtlas.sites.firstIndex(where: { $0.bounds == site.bounds }),
         let shop = RegionalShops.shop(forSite: index) {
        regionalShop(shop, site: site)
      }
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
