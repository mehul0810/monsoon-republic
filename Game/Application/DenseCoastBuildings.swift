import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Street coordinates run left to right as seen from the pavement. Negative
  /// depth is inside the lot. Keep the shopfront and both reveals behind zero.
  mutating func denseBuilding(_ building: DenseCoast.Building) {
    let lot = building.lot, size = lot.bounds.upper - lot.bounds.lower
    let origin = V3(lot.frontage.x, building.high, lot.frontage.y)
    let normal = V3(0, 0, lot.front.outward.y), across = V3(normal.z, 0, 0)
    let up = V3(0, 1, 0), half = size.x / 2
    let foot = building.low - building.high - 1, top = building.roof - building.high
    let count = size.x < 13 ? 3 : 4, pitch = size.x / Float(count)
    // Preserve individual paint and tenancy choices when neighbouring lots change.
    let key = UInt32(truncatingIfNeeded: lot.id) ^ UInt32(lot.id >> 32) &* 0x85ebca6b
    let seed = Int((key ^ (key >> 16)) &* 0x9e3779b9)
    let render: [V3] = [[0.66,0.59,0.45], [0.42,0.55,0.52], [0.61,0.42,0.33],
                        [0.54,0.58,0.61], [0.77,0.69,0.57], [0.68,0.55,0.36]]
    let enamel: [V3] = [[0.064,0.21,0.28], [0.42,0.112,0.055], [0.077,0.25,0.194],
                        [0.137,0.29,0.414], [0.63,0.32,0.076]]
    let wash = render[(seed >> 9) % render.count], paint = enamel[(seed >> 14) % enamel.count]
    let chalk = V3(0.74,0.68,0.54), iron = V3(0.069,0.078,0.073)
    func p(_ x: Float, _ y: Float, _ z: Float) -> V3 {
      origin + across * x + up * y + normal * z
    }
    func panel(_ l: Float, _ r: Float, _ b: Float, _ t: Float, _ z: Float, _ f: Finish, _ c: V3) {
      quad(p(l,b,z), p(r,b,z), p(r,t,z), p(l,t,z), f, c)
    }
    func reveal(_ x: Float, _ y: Float, _ h: Float, _ z: Float, _ end: Float) {
      quad(p(x,y,z), p(x,y,end), p(x,h,end), p(x,h,z), .limeRender, wash * 0.64)
    }

    // The three secondary elevations use the same integer bay coordinates
    // as settlementShells so distant sills keep the same storey heights.
    let plan = [p(half,foot,0), p(half,foot,-size.y), p(-half,foot,-size.y), p(-half,foot,0)]
    for (a,b) in zip(plan, plan.dropFirst()) {
      let n = simd_normalize(simd_cross(b-a, up))
      let l: Float = -4096, r = l + round(simd_length(b-a) / 3.2)
      let y0 = foot / 3.1, y1 = Float(building.floors), rise = up * (top-foot)
      let bl = QuarterVertex(a,n,[l,y0],wash), br = QuarterVertex(b,n,[r,y0],wash)
      let tr = QuarterVertex(b+rise,n,[r,y1],wash), tl = QuarterVertex(a+rise,n,[l,y1],wash)
      batches[.limeRender, default: []] += [bl,br,tr,bl,tr,tl]
    }

    // A continuous raised plinth closes the gap to sloping ground. Shutters
    // share the recess depth of the neighbouring glazed shop, including jambs.
    panel(-half,half,foot,0.15,0,.castConcrete,wash * 0.56)
    panel(-half,half,2.63,3.1,0,.limeRender,wash)
    for j in 0..<count {
      let x = -half + (Float(j)+0.5)*pitch
      let l = x-pitch/2+0.16, r = x+pitch/2-0.16
      let coat = enamel[((seed >> 7) + j*3) % enamel.count]
      panel(l-0.16,l,0.15,2.63,0,.limeRender,wash)
      panel(r,r+0.16,0.15,2.63,0,.limeRender,wash)
      reveal(l,0.15,2.63,0,-0.24)
      reveal(r,0.15,2.63,-0.24,0)
      quad(p(l,0.15,0),p(r,0.15,0),p(r,0.15,-0.24),p(l,0.15,-0.24),.castConcrete,chalk)
      quad(p(l,2.63,0),p(l,2.63,-0.24),p(r,2.63,-0.24),p(r,2.63,0),.castConcrete,wash*0.52)
      if (seed + j) % 3 == 0 {
        panel(l,r,0.15,2.63,-0.24,.painted,coat*0.77)
        for row in 1...9 {
          let y = 0.15 + Float(row)*0.247
          panel(l,r,y,y+0.032,-0.218,.metal,coat*0.41)
        }
        panel(l,r,0.15,0.23,-0.206,.metal,iron)
      } else {
        apartmentPane(center:p(x,1.39,-0.24),outward:normal,width:r-l,height:2.48,
                      sill:0.15,bay:pitch,storey:3.1,building:seed,floor:0,column:j)
        panel(l,r,0.15,0.62,-0.219,.wood,coat*0.58)
        for offset: Float in [-0.5,0.5] {
          panel(x+offset-0.037,x+offset+0.037,0.15,2.63,-0.186,.metal,iron)
        }
        panel(l,r,2.18,2.26,-0.20,.wood,iron)
        panel(x-0.59,x+0.59,2.45,2.5,-0.165,.lampDiffuser,[0.9,0.73,0.48])
      }
      // Each trader fixes a separate sloped fabric shade below the first slab.
      let lip: Float = 0.83 + Float(((seed >> 13) + j*3) % 5)*0.11
      let stripes = (seed+j).isMultiple(of: 2) ? 5 : 1
      let strip = (pitch-0.12)/Float(stripes)
      for k in 0..<stripes {
        let u = l-0.1+Float(k)*strip, v = u+strip
        let fabric = k.isMultiple(of: 2) ? coat : chalk
        quad(p(u,2.97,0),p(u,2.67,lip),p(v,2.67,lip),p(v,2.97,0),.painted,fabric)
        panel(u,v,2.53,2.67,lip,.painted,fabric*0.78)
      }
    }

    // Recess the full balcony stack rather than painting a dark bay on a
    // solid wall. The slab, side walls and ceiling stay visible at oblique angles.
    let span = 1 + ((seed >> 7) & 1), first = (seed >> 18) % (count-span+1)
    let left = -half + Float(first)*pitch + 0.16
    let right = left + Float(span)*pitch - 0.32
    panel(-half,left,3.1,top,0,.limeRender,wash)
    panel(right,half,3.1,top,0,.limeRender,wash)
    panel(left,right,3.1,top,-1.03,.limeRender,wash*0.69)
    reveal(left,3.1,top,0,-1.03)
    reveal(right,3.1,top,-1.03,0)
    for floor in 1..<building.floors {
      let base = Float(floor)*3.1
      // Only the projecting nose needs end caps. Inside the recess the
      // side walls would coincide with the two ends of a complete box.
      let lo = base-0.085, hi = base+0.085
      let a = p(left,lo,-1.03), b = p(left,lo,0.27)
      let w = across * (right-left), t = up * 0.17
      quad(a,a+w,b+w,b,.castConcrete,wash*0.58)
      quad(a+t,b+t,b+w+t,a+w+t,.castConcrete,wash*0.61)
      panel(left,right,lo,hi,0.27,.castConcrete,chalk*0.78)
      reveal(left,lo,hi,0,0.27)
      reveal(right,lo,hi,0.27,0)
      let bars = span*3+1
      for k in 0...bars {
        let x = left+0.035+(right-left-0.07)*Float(k)/Float(bars)
        panel(x-0.024,x+0.024,base+0.08,base+1.105,0.192,.metal,iron)
      }
      for h: Float in [0.31,0.66,1.05] {
        panel(left,right,base+h,base+h+0.055,0.211,.painted,paint*0.66)
      }
      if (floor+seed).isMultiple(of: 2) {
        // Two folded panels drape over the top rail, with a separate dyed selvedge.
        let x = left + (right-left-1.08) * (floor == 2 ? 0.64 : 0.28)
        let fabric = enamel[((seed >> 4)+floor) % enamel.count]
        let a = p(x,base+1.117,0.239), b = p(x,base+0.43,0.285)
        let fold = a-normal*0.081
        let w = across * 0.94
        quad(b,b+w-up*0.05,a+w,a,.painted,fabric)
        quad(a,a+w,fold+w,fold,.painted,fabric)
        quad(fold,fold+w,fold+w-up*0.46,fold-up*0.46,.painted,fabric*0.72)
        quad(b-up*0.055,b+w-up*0.105,b+w-up*0.05,b,.painted,chalk)
      }
      for j in 0..<count {
        let x = -half + (Float(j)+0.5)*pitch
        let door = j >= first && j < first+span
        let z: Float = door ? -1.03 : 0
        let sill: Float = door ? 0.13 : 0.87
        let width = pitch * (door ? 0.71 : 0.55), height = 2.53-sill
        let l = x-width/2, r = x+width/2
        panel(l-0.087,r+0.087,base+sill-0.076,base+2.61,z+0.026,.wood,iron)
        apartmentPane(center:p(x,base+sill+height/2,z+0.047),outward:normal,width:width,
                      height:height,sill:sill,bay:pitch,storey:3.1,building:seed,floor:floor,column:j)
        panel(x-0.04,x+0.04,base+sill,base+2.53,z+0.075,.metal,chalk*0.73)
        if !door {
          let y = base+2.67
          quad(p(l-0.2,y,0),p(l-0.2,y-0.09,0.47),p(r+0.2,y-0.09,0.47),p(r+0.2,y,0),.castConcrete,wash)
          panel(l-0.2,r+0.2,y-0.17,y-0.09,0.47,.castConcrete,wash*0.69)
          panel(l-0.09,r+0.09,base+0.75,base+0.87,0.085,.castConcrete,chalk)
        }
      }
    }

    // A short service stair and a ribbed blue-black storage tank break the
    // roofline. Place the stack and the tank on opposite sides of the slab.
    let side: Float = seed & 4 == 0 ? -1 : 1
    box(p(0,top,0.16-size.y*0.5),[size.x,0.23,size.y+0.32],.castConcrete,wash*0.73)
    let stair = p(side*size.x*0.23,top+1.19,-size.y*0.57)
    box(stair,[3.18,2.19,3.74],.limeRender,wash*0.86)
    box(stair+up*1.16,[3.53,0.15,4.12],.castConcrete,chalk)
    let tank = p(-side*size.x*0.28,top+0.115,-size.y*0.23)
    let dark = V3(0.047,0.068,0.085), crown = up * (1.46+Float(seed%4)*0.13)
    func rim(_ i: Int) -> V3 {
      let angle = Float(i%8) * (.pi/4)
      return tank + V3(cos(angle),0,sin(angle))*0.87
    }
    for i in 0..<8 {
      let a = rim(i), b = rim(i+1)
      if seed % 3 == 0 {
        let rib = crown * 0.71, lip = up * 0.086
        let a1 = a+(a-tank)*0.03+rib, b1 = b+(b-tank)*0.03+rib
        quad(a,a1,b1,b,.painted,dark)
        quad(a1,a1+lip,b1+lip,b1,.metal,dark*1.58)
        quad(a1+lip,a+crown,b+crown,b1+lip,.painted,dark)
      } else {
        quad(a,a+crown,b+crown,b,.painted,dark * 1.28)
      }
      for q in [tank+crown,b+crown,a+crown] {
        batches[.metal,default:[]].append(QuarterVertex(q,[0,1,0],[q.x,q.z],dark*0.78))
      }
    }
  }
}
