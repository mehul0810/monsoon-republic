import AegisCore
import MonsoonWorld
import simd

/// A one-time 601 x 401 visibility field on the existing ten-metre lattice.
/// A streamed vertex and its distant counterpart always sample the same cell.
enum RegionalGroundCover {
  private static let columns = 601
  private static let rows = 401
  private static let spacing: Float = 10

  private static let field: [Float] = {
    var result = [Float](repeating: 1, count: columns*rows)
    func shelter(_ center: SIMD2<Float>, half: SIMD2<Float>, radius: Float, loss: Float) {
      let relative = center-RegionalAtlas.bounds.lower
      let reach = half+radius
      let lo = simd_max(.zero, ((relative-reach)/spacing).rounded(.down))
      let hi = simd_min(SIMD2<Float>(Float(columns-1),Float(rows-1)),
                        ((relative+reach)/spacing).rounded(.up))
      guard lo.x<=hi.x && lo.y<=hi.y else { return }
      for z in Int(lo.y)...Int(hi.y) {
        for x in Int(lo.x)...Int(hi.x) {
          let d = abs(SIMD2(Float(x),Float(z))*spacing-relative)
          let t = simd_length(simd_max(.zero,d-half))/radius
          let weight = 1-simd_smoothstep(0,1,t)
          let cell = z*columns+x
          result[cell] = min(result[cell],1-loss*weight)
        }
      }
    }
    for site in RegionalAtlas.sites {
      shelter(site.center,half:(site.bounds.upper-site.bounds.lower)/2,radius:11,loss:0.56)
    }
    for lot in RegionalAtlas.infillBlocks {
      shelter(lot.center,half:(lot.bounds.upper-lot.bounds.lower)/2,radius:12,loss:0.65)
    }
    for village in RegionalLandmarkPlan.hamlets {
      for home in RegionalLandmarkPlan.houses {
        shelter(village+home,half:[6,4],radius:11,loss:0.55)
      }
    }
    for z in -94...31 {
      for x in -94...93 {
        guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z) else { continue }
        let profile = RegionalCanopy(tree)
        shelter(tree.center,half:.zero,radius:profile.spread+9,loss:0.68)
      }
    }
    for group in scrub {
      for plant in group {
        shelter(plant.center,half:.zero,radius:plant.width+5,loss:0.44)
      }
    }
    return result
  }()

  static func sample(_ p: SIMD2<Float>) -> Float {
    let cell = (p-RegionalAtlas.bounds.lower)/spacing
    guard cell.x>=0, cell.y>=0, cell.x<Float(columns), cell.y<Float(rows),
          cell==cell.rounded(.toNearestOrAwayFromZero) else { return 1 }
    return field[Int(cell.y)*columns+Int(cell.x)]
  }
}


extension RegionalGroundCover {
  /// Flexible river scrub has no solid trunk. The same integer root is
  /// used for the streamed hull and the backdrop's sector discard.
  struct Scrub {
    let center: SIMD2<Float>
    let width, height, angle: Float
    let tint: V3

    func append(to vertices: inout [QuarterVertex], distant: Bool) {
      let y = distant ? RegionalCanopy.backdropHeight(center) : RegionalAtlas.meshGround(center)
      let base = V3(center.x,y-0.38,center.y)
      let up = V3(0,1,0)
      func point(_ p: V3, _ normal: V3, _ tone: Float) -> QuarterVertex {
        let uv = distant ? center + [4000,0] : SIMD2(0.5+0.41*simd_normalize(normal).x,tone)
        var v = QuarterVertex(base+p,simd_normalize(normal),uv,tint*(0.36+0.86*tone))
        if distant { v.tint.w = tone }
        return v
      }
      // The two main hummocks share their bearing and height across the
      // streaming edge. Two sets of narrow rushes fill the foreground.
      let reed = simd_smoothstep(0.16,0.53,height/width)
      for i in 0..<(distant ? 2 : 4) {
        let a = angle + Float(i)*2.39996
        let radial = V3(cos(a),0,sin(a))
        let side = simd_cross(radial,up)
        let scale: Float = 1 - Float(i)*(0.09+reed*0.083)
        let h = height*scale + 0.38
        let spread = width*(distant ? 0.79 : 0.51)*(1-0.28*reed)
        let root = point(.zero,up,0.08)
        let lead = radial * (width*0.47)
        let l = point(lead - side*spread + up*(h*0.52),radial-side,0.56)
        let r = point(lead + side*spread + up*(h*0.34),radial+side,0.31)
        if distant {
          // Put the crest beyond the shoulder chord. Both faces cover
          // different ground and wind upward even from a steep camera.
          let crest = point(radial*(width*(0.74-reed*0.16)) + up*h,up,1)
          vertices += [root,r,l, l,r,crest]
        } else if i >= 2 {
          // Fold a pair of triangles along each midrib. Each blade grows
          // out from the buried shared root and tapers towards a free tip.
          for k in 0..<4 {
            let swing = Float(k)*0.49-0.735
            let axis = radial*cos(swing) + side*sin(swing)
            let across = simd_cross(axis,up)
            let vigour = 0.5+0.5*cos(angle+Float(7*i+3*k))
            let reach = width*(0.69+vigour*0.3)*(1-0.35*reed)
            let blade = height*(0.52+reed*0.19+vigour*0.27)+0.38
            let knee = axis*(reach*0.46)+up*(blade*0.76)
            let vane = across*(width*(0.091+0.056*vigour))
            let normal = up*0.71-axis
            let left = point(knee-vane,normal-across,0.54)
            let right = point(knee+vane,normal+across,0.68)
            let tip = point(axis*reach+up*blade,up,0.75+0.25*vigour)
            vertices += [root,right,tip, root,tip,left]
          }
        } else {
          let crest = point(lead*0.41 + up*h,up,1)
          let tip = point(radial*width + up*(h*0.48),radial+up,0.75)
          let inner = point(up*(h*0.62)-lead*0.47,up-radial,0.67)
          vertices += [root,l,tip, root,tip,r, l,crest,tip, crest,r,tip,
                       root,inner,l, root,r,inner, inner,crest,l, inner,r,crest]
        }
      }
    }
  }

  // 112 remote sectors × 13 clumps at most. Resolve the biome once.
  // Outside this strip there is no added stream or far geometry.
  static let scrub: [[Scrub]] = {
    guard RegionalAtlas.landscape else { return [] }
    var sectors = [[Scrub]](repeating:[],count:7*16)
    let wetland = TerrainRelief(seed:0xb247,wavelength:106,octaves:3)!
    for z in 0..<7 {
      for x in 0..<16 {
        let index = z*16+x
        let sector = RegionalAtlas.Sector(x+7,z)
        let scatter = ProgressiveScatter2D(seed:UInt64(index)+0x54ae)
        for i in 0..<48 {
          if sectors[index].count == 13 { break }
          let local = (scatter.point(at:UInt32(i))*164).rounded(.down)
          let p = sector.lower + local + SIMD2<Float>(repeating:18)
          let bank = RegionalAtlas.bank(p)
          guard bank > 7, bank < 192, RegionalAtlas.carriageway(p).distance > 30,
                !RegionalLandmarkPlan.blocked(p,radius:10),
                !RegionalAtlas.sites.contains(where:{ $0.bounds.contains(p,margin:12) }),
                !RegionalAtlas.infill(in:sector).contains(where:{ $0.bounds.contains(p,margin:10) })
          else { continue }
          let water = RegionalAtlas.waterLevel(p)
          let elevation = RegionalAtlas.meshGround(p)-water
          guard elevation > 0, elevation < 260 else { continue }
          let patch = wetland.sample(p) ?? 0
          let seed = scatter.point(at: UInt32(64+i))
          guard patch > -0.39 + bank*0.0027 else { continue }
          let strength = simd_smoothstep(-0.4,0.62,patch)
          let shade = V3(0.046,0.104,0.039) + V3(0.039,0.048,-0.007)*seed.x
          sectors[index].append(Scrub(center:p,width:3.7+3.9*strength,
                                      height:1.25+1.74*strength+seed.x*0.62,
                                      angle:seed.y*(2 * .pi),tint:shade))
        }
      }
    }
    return sectors
  }()

  static func distantScrub(to vertices: inout [QuarterVertex]) {
    for group in scrub {
      for patch in group { patch.append(to:&vertices,distant:true) }
    }
  }

  static func nearScrub(in sector: RegionalAtlas.Sector, to kit: inout QuarterStreetscape) {
    guard RegionalAtlas.landscape, (7..<23).contains(sector.x), (0..<7).contains(sector.z) else { return }
    for patch in scrub[sector.z*16+sector.x-7] {
      patch.append(to:&kit.batches[.districtLeaf,default:[]],distant:false)
    }
  }
}
