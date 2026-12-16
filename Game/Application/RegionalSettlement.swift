import MonsoonWorld
import simd

extension QuarterStreetscape {
  static func renderTint(_ lot: RegionalAtlas.Infill) -> V3 {
    let render: [V3] = [[0.61,0.46,0.32],[0.43,0.51,0.49],[0.72,0.66,0.54],
                        [0.51,0.35,0.25],[0.61,0.59,0.5],[0.45,0.5,0.55]]
    let color = render[Int(lot.seed >> 10) % render.count]
    let bleach = 0.85 + Float(lot.seed >> 24) / 980
    return color * (lot.district == .fort ? V3(1,0.81,0.68) : V3(repeating:1)) * bleach
  }

  // Keep both gable and hip variants within the original six roof triangles.
  // Extend the sloped faces through the top of the shell to a lower eave.
  private mutating func villageRoof(_ lot: RegionalAtlas.Infill, tint: V3) {
    let size = lot.bounds.upper - lot.bounds.lower
    let along = size.x >= size.y ? V3(1,0,0) : V3(0,0,1)
    let across = V3(-along.z,0,along.x)
    let origin = V3(lot.center.x,lot.roof,lot.center.y)
    let half = max(size.x,size.y) * 0.5
    let run = min(size.x,size.y) * 0.5
    let slope: Float = 0.31 + Float((lot.seed >> 12) % 6) * 0.042
    let hip = lot.seed & 1 != 0
    let inset: Float = hip ? run * 0.69 : 0
    let ridge = origin + V3(0,run*slope,0)
    let left = ridge - along*(half-inset), right = ridge + along*(half-inset)
    let eave: Float = 0.44
    let edge = origin - V3(0,eave*slope,0)
    let dx = along * (half+eave*inset/run), dz = across * (run+eave)
    let a = edge-dx-dz, b = edge-dx+dz, c = edge+dx+dz, d = edge+dx-dz
    let tile = V3(0.43,0.142,0.073) * (0.60+Float(lot.seed%9)*0.094)
    quad(b,c,right,left,.firedBrick,tile)
    quad(d,a,left,right,.firedBrick,tile*0.88)
    let end = origin - along*half, other = origin + along*half
    let width = across*run
    let ends = hip ? [(a,b,left),(c,d,right)]
                   : [(end-width,end+width,left),(other+width,other-width,right)]
    for (u,v,peak) in ends {
      let n = simd_normalize(simd_cross(v-u,peak-u))
      let material: Finish = hip ? .firedBrick : .limeRender
      batches[material,default:[]] += [u,v,peak].map {
        QuarterVertex($0,n,[simd_dot($0,across),$0.y],hip ? tile*0.78 : tint)
      }
    }
  }

  // The slab hides the underside. Eight sides and a cap replace the two
  // box meshes without increasing the streamed tank's 72 vertices.
  private mutating func roofCistern(_ lot: RegionalAtlas.Infill, size: SIMD2<Float>) {
    let origin = V3(lot.center.x+size.x*0.24,lot.roof+0.15,lot.center.y-size.y*0.16)
    let radius: Float = 0.82 + Float((lot.seed >> 7) % 5)*0.081
    let top = V3(0,1.27+Float((lot.seed >> 3) % 6)*0.135,0)
    let paint: V3 = lot.seed & 128 == 0 ? [0.046,0.064,0.087] : [0.142,0.226,0.245]
    func rim(_ i: Int) -> V3 {
      let a = Float(i%8)*(.pi/4)
      return origin+V3(cos(a),0,sin(a))*radius
    }
    for i in 0..<8 {
      let a = rim(i), b = rim(i+1)
      quad(a,a+top,b+top,b,.painted,paint)
      for p in [origin+top,b+top,a+top] {
        batches[.metal,default:[]].append(QuarterVertex(p,[0,1,0],[p.x,p.z],paint*0.69))
      }
    }
  }

  // Keep the silhouettes in the static landmark draw. The streamed pass adds
  // balconies and roof fittings, so a building never vanishes at a cell edge.
  mutating func settlementShells() {
    for lot in RegionalAtlas.infillBlocks {
      let p = lot.center, d = lot.bounds.upper-lot.bounds.lower
      let width = d.x/2, depth = d.y/2, hi = lot.roof, bottom = lot.low-2
      let color = Self.renderTint(lot)
      let a = V3(p.x-width,bottom,p.y-depth), b = V3(p.x-width,bottom,p.y+depth)
      let c = V3(p.x+width,bottom,p.y+depth), e = V3(p.x+width,bottom,p.y-depth)
      let up = V3(0,hi-bottom,0)
      for (u,v) in [(a,b),(b,c),(c,e),(e,a)] {
        let n = simd_normalize(simd_cross(v-u,up))
        let bays = round(simd_length(v-u)/3)
        // Negative U tags these facades. Integer bay and floor coordinates
        // align sills and banding across each pair of triangles.
        let left: Float = -4096, right = left+bays
        let y0 = (bottom-lot.high)/3.1, y1 = Float(lot.floors)
        let l = QuarterVertex(u,n,[left,y0],color)
        let r = QuarterVertex(v,n,[right,y0],color)
        let t = QuarterVertex(v+up,n,[right,y1],color)
        let s = QuarterVertex(u+up,n,[left,y1],color)
        batches[.limeRender,default:[]] += [l,r,t,l,t,s]
      }
      if lot.district == .valley || (lot.district == .station && lot.seed%3 == 1) {
        villageRoof(lot,tint:color)
      } else {
        box([p.x,hi,p.y],[d.x+0.52,0.35,d.y+0.52],.castConcrete,color*0.67)
        let side: Float = lot.seed & 8 == 0 ? 1 : -1
        let height: Float = 2.13 + Float(lot.seed%6)*0.21
        let setback: Float = 0.29 + Float((lot.seed >> 8)%5)*0.027
        let wide = d.x*setback, deep = d.y*0.38
        let access = V3(p.x-d.x*0.236,hi+height/2,p.y+side*d.y*0.16)
        let wash: V3 = lot.seed & 4 == 0 ? color*0.76 : color*1.11
        // A shallow rain shed falls to the lip above the front wall.
        let start = access + V3(-wide/2-0.24,height/2+0.02,deep/2+0.25)
        let across = V3(wide+0.48,0,0)
        let back = V3(0,lot.seed & 16 == 0 ? 0 : 0.49,-deep-0.5)
        // Run all four walls into the underside of the inclined roof.
        let toe = access + V3(-wide/2,-height/2,deep/2)
        let span = V3(wide,0,0), run = V3(0,0,-deep)
        let plan = [toe,toe+span,toe+span+run,toe+run]
        func head(_ foot: V3) -> V3 {
          let t = (foot.z-start.z)/back.z
          return V3(foot.x,start.y+back.y*t,foot.z)
        }
        for k in 0..<4 {
          let l = plan[k], r = plan[(k+1)%4]
          quad(l,r,head(r),head(l),.limeRender,wash)
        }
        let cap: V3 = lot.seed%3 == 0 ? [0.12,0.23,0.275] : color*0.58
        quad(start,start+across,start+across+back,start+back,.castConcrete,cap)
        let lip = V3(0,0.18,0)
        quad(start-lip,start+across-lip,start+across,start,.castConcrete,cap*0.76)
        quad(start+back-lip,start-lip,start,start+back,.castConcrete,cap*0.6)
        let right = start+across
        quad(right-lip,right+back-lip,right+back,right,.castConcrete,cap*0.6)
        let rim = V3(0,0.52+Float(lot.seed%3)*0.11,0)
        let corner = V3(p.x-width,hi+0.15,p.y-depth)
        let east = V3(d.x,0,0), south = V3(0,0,d.y)
        let corners = [corner,corner+south,corner+south+east,corner+east]
        for k in 0..<4 {
          let l = corners[k], r = corners[(k+1)%4]
          quad(l,r,r+rim,l+rim,.castConcrete,color*0.82)
        }
      }
    }
  }

  mutating func regionalInfill(_ lot: RegionalAtlas.Infill) {
    let p = lot.center, d = lot.bounds.upper-lot.bounds.lower
    let z = lot.bounds.upper.y
    // Market blocks share a smaller fitting allowance with the shop kit.
    let market = p.y>=200 && (1000..<1400).contains(p.x)
    let shade = V3(0.12,0.157,0.163)
    if lot.district == .valley {
      box([p.x,lot.high+2.54,z+0.34],[d.x*0.82,0.13,0.98],.metal,shade)
      return
    }
    if lot.district != .station || lot.seed%3 != 1 {
      roofCistern(lot,size:d)
    }
    let sign: Float = lot.seed%2 == 0 ? -1 : 1
    for i in 1..<lot.floors {
      if market && i.isMultiple(of:2) { continue }
      let level = lot.high+Float(i)*3.1
      let wide = lot.seed & 32 == 0
      let bay = d.x * (wide ? 0.75 : 0.46)
      let mirror: Float = lot.seed & 64 == 0 && (i/2).isMultiple(of:2) ? -1 : 1
      let x = p.x + sign*mirror*d.x*(wide ? 0.078 : 0.21)
      box([x,level,z+0.46],[bay,0.19,1.19],.castConcrete,[0.44,0.394,0.32])
      if lot.seed & 256 == 0 {
        box([x,level+0.48,z+1.01],[bay-0.12,0.79,0.1],.painted,shade)
      } else {
        // Five open balusters and a rail use the same six faces as a solid wall.
        let base = V3(x-bay/2,level+0.09,z+1.02)
        let top = base + V3(0,0.86,0)
        let span = V3(bay,0,0), band = V3(0,0.10,0)
        quad(top-band,top+span-band,top+span,top,.painted,shade)
        for k in 0..<5 {
          let a = base + V3((bay-0.13)*Float(k)/4,0,0)
          let b = a + V3(0.13,0,0), post = V3(0,0.76,0)
          quad(a,b,b+post,a+post,.painted,shade)
        }
      }
      if (i+Int(lot.seed))%3 == 0 {
        box([x,level+2.3,z+0.49],[bay+0.25,0.13,1.39],.metal,[0.18,0.243,0.26])
        let rail: Float = lot.seed & 256 == 0 ? 0.875 : 0.95
        let depth: Float = lot.seed & 256 == 0 ? 1.08 : 1.04
        box([x,level+rail-0.36,z+depth],[1.57,0.75,0.065],.painted,[0.34,0.105,0.071])
      }
    }
  }
}
