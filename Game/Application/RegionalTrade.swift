import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// A rectangular section along an arbitrary axis. Only lap joints or
  /// suspended cables use these open ends.
  private mutating func tradeMember(_ a: V3, _ b: V3, _ radius: Float, _ color: V3) {
    let dir = simd_normalize(b-a)
    let ref = abs(dir.y) > 0.9 ? V3(1,0,0) : V3(0,1,0)
    let u = simd_normalize(simd_cross(dir,ref))*radius
    let v = simd_cross(dir,u)
    let rim = [u+v,v-u,-u-v,u-v]
    for j in 0..<4 {
      let p = rim[j], q = rim[(j+1)%4]
      quad(a+p,a+q,b+q,b+p,.metal,color)
    }
  }

  /// The siding sector owns both cars, independently of the station building.
  mutating func sangamLocal(at center: RegionalAtlas.Point) {
    let mid = center.x, z = center.y
    let blue = V3(0.034,0.102,0.213), saffron = V3(0.91,0.405,0.048)
    let cream = V3(0.78,0.703,0.513), iron = V3(0.041,0.053,0.062)
    // Two short linked cars occupy the space between existing access lanes.
    // Bogies bear on actual sleeper centres, with a separate grade per car.
    for unit in 0...1 {
      let x = mid + (unit == 0 ? 6 : -6)
      func rail(_ dx: Float) -> Float { RegionalAtlas.meshGround([x+dx,z])+0.335 }
      let west = rail(-4), east = rail(4)
      func point(_ u: Float, _ h: Float, _ v: Float) -> V3 {
        [x+u,west+(east-west)*((u+4)/8)+h,z+v]
      }
      let shell: [(Float,Float,V3)] = [
        (0.76,1.3,iron),(1.07,1.51,blue),(1.73,1.51,cream),(1.86,1.51,blue),
        (2.04,1.51,cream),(3.19,1.51,blue),(3.41,1.51,iron),(3.52,1.54,cream),
        (3.82,1.16,cream),(3.94,0,cream)
      ]
      for side: Float in [-1,1] {
        let dx = side*5.79
        for (a,b) in zip(shell,shell.dropFirst()) {
          let p = point(-dx,a.0,side*a.1), q = point(dx,a.0,side*a.1)
          let r = point(dx,b.0,side*b.1), s = point(-dx,b.0,side*b.1)
          quad(p,q,r,s,.painted,a.2)
        }
        // The two end bulkheads and an inset driver's visor.
        quad(point(dx,0.78,side*1.48),point(dx,0.78,-side*1.48),
             point(dx,3.53,-side*1.48),point(dx,3.53,side*1.48),.painted,blue)
        quad(point(dx,3.53,side*1.48),point(dx,3.53,-side*1.48),
             point(dx,3.94,-side*0.65),point(dx,3.94,side*0.65),.metal,cream)
        for sign: Float in [-1,1] {
          let q = point(side*5.82,2.58,sign*0.67)
          box(q,[0.09,0.94,1.15],.cabinGlass,iron)
          box(q+[0,-1.02,0],[0.12,0.27,0.34],.lampDiffuser,cream)
          // Paired wheels with recessed hubs on the existing rail gauge.
          let wheel = point(sign*4,0.43,side*0.84)
          let outward = V3(0,0,side*0.37)
          for j in 0..<12 {
            func spoke(_ k: Int) -> V3 {
              let t = Float(k%12)*Float.pi/6
              return V3(cos(t)*side,sin(t),0)
            }
            let a = spoke(j), b = spoke(j+1), hub = wheel+outward
            quad(hub+a*0.43,hub+b*0.43,hub+b*0.11,hub+a*0.11,.metal,iron)
            quad(wheel+a*0.43,wheel+b*0.43,hub+b*0.43,hub+a*0.43,.metal,iron*1.6)
          }
          box(wheel+outward,[0.36,0.32,0.19],.metal,iron*2)
        }
        for bay in -3...3 {
          let u = Float(bay)*1.47
          let door = abs(bay) == 3
          if door { box(point(u,2.15,side*1.515),[1.16,2.49,0.043],.painted,saffron) }
          let p = point(u,2.63,side*1.555)
          box(p,[door ? 0.82 : 1.23,0.91,0.052],.cabinGlass,iron)
          box(p,[0.049,0.94,0.078],.metal,cream)
        }
      }
      box(point(0,4.005,0),[3.74,0.32,1.4],.metal,iron)
      for j in -4...4 {
        box(point(Float(j)*0.38,4.18,0),[0.11,0.075,1.36],.metal,cream)
      }
    }
    let coupling = RegionalAtlas.meshGround([mid,z])
    box([mid,coupling+2.43,z],[0.62,2.48,2.04],.metal,iron)
  }

  private mutating func platformTrim(_ site: RegionalAtlas.Site) {
    let blue = V3(0.034,0.102,0.213), saffron = V3(0.91,0.405,0.048)
    let cream = V3(0.78,0.703,0.513), iron = V3(0.041,0.053,0.062)
    // Platform fascia and cantilevered wayfinding flags. Keep the entire
    // crossing open and the longitudinal pedestrian strip at z=-1275 free.
    let y = RegionalAtlas.ground(site.center)
    for j in -5...5 {
      let x = site.center.x+Float(j)*5.6
      let face = V3(x,y+3.14,site.bounds.upper.y+4.51)
      box(face,[5.59,0.065,0.13],.metal,cream)
      if j.isMultiple(of:2) { continue }
      for side: Float in [-1,1] {
        box(face+[side*0.76,-0.135,0],[0.043,0.33,0.055],.metal,iron)
      }
      let flag = face+[0,-0.411,0]
      box(flag,[2.19,0.48,0.097],.painted,blue)
      box(flag+[0,-0.195,0.051],[2.14,0.055,0.024],.painted,saffron)
      let dir: Float = j < 0 ? 1 : -1
      let tip = flag+[dir*0.83,0.036,0.072]
      box(tip-[dir*0.27,0,0],[0.54,0.044,0.04],.painted,cream)
      for s: Float in [-1,1] {
        tradeMember(tip,tip+[-dir*0.16,s*0.11,0],0.022,cream)
      }
      for k in 0..<5 {
        box(flag+[dir*(Float(k)*0.169-0.84),0.026,0.064],
            [0.096,k.isMultiple(of:2) ? 0.21 : 0.14,0.038],.painted,cream)
      }
    }
    for dx: Float in [-23,19] {
      let mast = V3(site.center.x+dx,y,site.bounds.lower.y-0.06)
      box(mast+[0,4,0],[0.19,10.4,0.19],.metal,iron)
      box(mast+[0,8,0],[0.86,2.55,0.59],.metal,iron)
      for i in 0...2 {
        let lens = mast+[0,7.29+Float(i)*0.71,0.3]
        box(lens,[0.43,0.43,0.086],i == 2 ? .lampDiffuser : .metal,
            i == 2 ? V3(0.92,0.044,0.009) : iron*0.35)
        box(lens+[0,0.27,0.2],[0.55,0.057,0.5],.metal,iron)
      }
    }
    for j in 0..<11 {
      let x = site.bounds.lower.x+Float(j)*6
      let top = V3(x+3,y+4.3,site.bounds.lower.y-1.49)
      box(top,[5.99,0.19,3.29],.metal,blue)
      box(top+[0,-0.14,-1.59],[6,0.18,0.17],.painted,cream)
      tradeMember(top+[0,-0.1,-1.41],top+[0,-1.4,1.6],0.079,iron)
    }
  }

  /// The covered market follows the southeast return of the fort. Floors
  /// step up with each wall section. All arcade supports land on the wall,
  /// leaving the existing footpath beneath the overhang unobstructed.
  mutating func fortGallery() {
    let ring = RegionalLandmarkPlan.descent
    let summit = RegionalLandmarkPlan.summit
    let dyes: [V3] = [[0.66,0.171,0.044],[0.05,0.21,0.23],[0.81,0.51,0.18],
                      [0.51,0.091,0.06],[0.72,0.62,0.42],[0.081,0.13,0.26]]
    let timber = V3(0.128,0.056,0.024), stone = V3(0.65,0.394,0.196)
    let up = V3(0,1,0)
    for i in 3...6 {
      let first = ring[i]+summit, last = ring[i+1]+summit
      let size = simd_distance(first,last)
      let steps = Int(ceil(size/15))
      let pitch = size/Float(steps)
      let along = (last-first)/size, out = SIMD2(-along.y,along.x)
      let axis = V3(along.x,0,along.y), face = V3(out.x,0,out.y)
      for j in 1..<(steps-1) {
        let center = first+along*((Float(j)+0.5)*pitch)
        var height = -Float.infinity
        for d: Float in [-0.5,0,0.5] {
          for offset: Float in [2.45,5.7] {
            let p = center+along*(pitch*d)+out*offset
            height = max(height,RegionalAtlas.meshGround(p))
          }
        }
        let deck = V3(center.x,height+4.25,center.y)
        let run = axis*(pitch*0.5)
        let lip = deck+face*5.15
        let back = deck+face*1.89
        quad(back-run,lip-run,lip+run,back+run,.castConcrete,stone)
        tradeMember(lip-run,lip+run,0.24,stone)
        for k in -1...1 {
          let bay = deck+axis*(Float(k)*pitch/3)
          let width = axis*(pitch/6-0.085)
          let front = bay+face*4.99
          let rear = bay+face*2.91
          let cloth = dyes[(i+2*j+k)%dyes.count]
          let lintel = rear+up*3.38, eave = front+up*(2.63+0.15*Float(k))
          // Sag the canvas under the valley between two projecting rafters.
          let trough = eave-up*0.29+face*0.53
          for sign: Float in [-1,1] {
            let side = width*sign
            let corner = eave+side+face*0.53
            tradeMember(front+side,eave+side,0.067,timber)
            tradeMember(rear+side,front+side-up*0.15,0.102,timber)
            tradeMember(rear+side-up*1.5,front+side,0.122,timber)
            if sign < 0 { quad(lintel+side,corner,trough,lintel,.painted,cloth) }
            else { quad(lintel,trough,corner,lintel+side,.painted,cloth*0.84) }
            tradeMember(corner,trough,0.082,cloth*0.72)
          }
          quad(rear-width,rear+width,lintel+width,lintel-width,.wood,timber)
          // Slatted produce counter and warm fruit trays.
          for row in 0...2 {
            let rail = front+up*(0.23+Float(row)*0.25)
            tradeMember(rail-width,rail+width,0.105,timber*1.6)
          }
          for tray in -1...1 {
            let center = front+width*(Float(tray)*0.63)+up*0.93
            let color = tray == 0 ? V3(0.27,0.36,0.047) : dyes[(j+tray+2)%3]
            tradeMember(center-width*0.27,center+width*0.27,0.166,color)
          }
        }
      }
    }
  }

  /// Attach to the same resident site as the shell, even when a projecting
  /// hoist crosses into the next sector. The berth crane has its own rig.
  mutating func tradeAttachments(_ site: RegionalAtlas.Site) {
    if site.kind == .station { platformTrim(site); return }
    let steel = V3(0.078,0.153,0.207), zinc = V3(0.441,0.456,0.41)
    let red = V3(0.575,0.094,0.032), yellow = V3(0.841,0.383,0.032)
    let dark = V3(0.035,0.047,0.05)
    // Complete the existing pedestal cranes. Spreader locks and cables
    // hang from the same trolley positions as the existing hoist lines.
    if site.kind == .crane && site.center.x <= 2150 {
      let p = site.center
      let mast = V3(p.x,RegionalAtlas.ground(p)+site.height,p.y)
      box(mast+[0,3.8,0],[0.86,7.6,0.89],.painted,yellow)
      box(mast+[-3.3,-1.63,0],[2.48,2.1,3.63],.castConcrete,zinc)
      box(mast+[2.21,-1.77,0],[2.56,2.39,2.58],.painted,steel)
      box(mast+[2.21,-1.46,0],[2.61,1.29,2.66],.cabinGlass,dark)
      for side: Float in [-1,1] {
        let head = mast+[0,7.5,side*0.41]
        for dx: Float in [-4.39,9.74,17.06] {
          tradeMember(head,mast+[dx,0.56,side*1.15],0.083,dark)
        }
        let root = mast+[0,-17,side*1.02]
        tradeMember(root,mast+[0,-2,side*0.84],0.18,steel)
        for j in 0..<12 {
          let corner = mast+[Float(j)*1.8-4.4,0.62,side*1.16]
          tradeMember(corner,corner+[0.9,1.1,0],0.093,yellow)
          tradeMember(corner+[0.9,1.1,0],corner+[1.8,0,0],0.093,yellow)
        }
        tradeMember(mast+[-4.4,1.72,side*1.16],mast+[17.2,1.72,side*1.16],0.126,steel)
        tradeMember(mast+[14,-0.55,side],mast+[14,-7.51,side],0.06,dark)
      }
      let hook = mast+[14,-7.58,0]
      box(hook,[2.73,0.32,6.26],.painted,yellow)
      if p.x < 2000 {
        box(hook-[0,1.46,0],[2.44,2.59,6.06],.painted,red)
        for j in -6...6 {
          box(hook+[Float(j)*0.17,-1.46,-3.04],[0.053,2.4,0.082],.metal,red*0.78)
        }
      }
    }
    // Crane rails project from the two outer loading doors. Keep the
    // centre bay clear and the unloaded hooks above the apron.
    if site.kind == .warehouse && abs(site.center.x-1881)<49 {
      let p = site.center
      let base = V3(p.x,RegionalAtlas.ground(p),site.bounds.lower.y)
      for side: Float in [-1,1] {
        let beam = base+[side*10,5.48,0]
        box(beam+[0,0,-2.43],[0.36,0.35,5.09],.painted,yellow)
        for s: Float in [-1,1] {
          tradeMember(beam+[s*2.16,2.07,0],beam+[0,0,-4.64],0.06,dark)
        }
        let trolley = beam+[0,-0.27,side < 0 ? -4.3 : -2.14]
        box(trolley,[0.84,0.38,0.93],.metal,steel)
        for s: Float in [-1,1] {
          tradeMember(trolley+[s*0.31,0,0],trolley+[s*0.11,-0.79,0],0.035,dark)
          let edge = base+[side*10+s*3.24,0,-0.34]
          for k in 0..<7 {
            box(edge+[0,0.16+Float(k)*0.32,0],[0.22,0.32,0.31],.painted,
                k.isMultiple(of:2) ? yellow : dark)
          }
        }
        box(trolley-[0,0.8,0],[0.32,0.31,0.22],.painted,red)
      }
    }
  }
}
