import MonsoonWorld
import MonsoonMissions
import simd

extension QuarterStreetscape {
  /// Closed steel members, oriented along their two attachment points.
  private mutating func spar(_ a: V3, _ b: V3, radius: Float, sides: Int = 6,
                             finish: Finish = .metal, tint: V3) {
    let axis = simd_normalize(b-a)
    let right = simd_normalize(simd_cross(axis, abs(axis.y) < 0.9 ? [0,1,0] : [0,0,1])) * radius
    let up = simd_cross(axis,right)
    for j in 0..<sides {
      func offset(_ i: Int) -> V3 {
        let angle = 2*Float.pi*Float(i)/Float(sides)
        return right*cos(angle) + up*sin(angle)
      }
      let u=offset(j), v=offset(j+1)
      quad(a+v,b+v,b+u,a+u,finish,tint)
      for end in [a,b] {
        let normal = end == a ? -axis : axis
        for point in [end,end+u,end+v] {
          batches[finish,default:[]].append(QuarterVertex(point,normal,.zero,tint))
        }
      }
    }
  }

  mutating func sagarCrane(at origin: V3) {
    let ochre = V3(0.51,0.275,0.088), faded = V3(0.59,0.37,0.16)
    let steel = V3(0.135,0.16,0.16), rope = V3(0.16,0.145,0.115)
    func p(_ x: Float,_ y: Float,_ z: Float) -> V3 { origin+[x,y,z] }
    for side: Float in [-1,1] {
      for end: Float in [-1,1] {
        box(p(side*2.6,0.23,end*3.5),[1.2,0.46,1.7],.castConcrete,[0.34,0.34,0.32])
        spar(p(side*2.6,0.46,end*3.5),p(side*1.58,6.8,end*2.1),radius:0.27,tint:ochre)
      }
      spar(p(side*2.38,1.8,-3),p(side*1.68,5.9,2.3),radius:0.10,tint:faded)
      spar(p(side*2.38,1.8,3),p(side*1.68,5.9,-2.3),radius:0.10,tint:faded)
      spar(p(side*1.2,7.3,-1.2),p(side*0.65,17,-1),radius:0.18,tint:ochre)
      spar(p(side*1.2,7.3,2),p(side*0.65,17,-1),radius:0.18,tint:ochre)
      spar(p(side*0.65,17,-1),p(side*0.43,15.5,13.5),radius:0.055,tint:rope)
      for j in 0..<7 {
        let z=Float(j)*2.3, y=8.6+z*0.4
        let a=p(side*0.68,y,z), b=p(side*0.68,y+0.92, z+2.3)
        let c=a+[0,1.25,0], d=b+[0,1.25,0]
        spar(a,b,radius:0.085,tint:ochre)
        spar(c,d,radius:0.085,tint:ochre)
        spar(a,d,radius:0.055,tint:faded)
        spar(c,b,radius:0.05,tint:faded)
        if side > 0 { spar(c,p(-side*0.68,y+1.25,z),radius:0.045,tint:ochre) }
      }
    }
    box(p(0,6.95,0),[4.1,0.56,5.3],.metal,steel)
    box(p(0,8.08,-1.6),[3.25,1.85,3.45],.painted,ochre)
    box(p(1.65,8.34,1),[1.45,2.2,2.35],.painted,faded)
    box(p(1.65,8.65,2.19),[1.2,0.95,0.06],.window,[0.065,0.115,0.12])
    for dx: Float in [-0.22,0.22] {
      spar(p(dx,15,15.65),p(dx,8.7,15.65),radius:0.035,tint:rope)
    }
    box(p(0,8.5,15.65),[0.72,0.58,0.34],.metal,steel)
  }

  mutating func sagarBerth() {
    let lip = RegionalAtlas.berthLip
    let deck = RegionalAtlas.berthDeck, sea = RegionalAtlas.waterLevel(lip.lower)
    let z=lip.upper.y, stone=V3(0.39,0.365,0.31), rubber=V3(0.055,0.062,0.06)
    let orange=V3(0.58,0.32,0.085), iron=V3(0.15,0.18,0.175)
    let n=Int((lip.upper.x-lip.lower.x)/4)
    for j in 0..<n {
      let x=lip.lower.x+Float(j)*4+2
      let shade: Float = 0.90+Float((j*7)%5)*0.024
      box([x,(deck+sea)/2-0.8,z],[3.99,deck-sea+1.6,0.8],.castConcrete,stone*shade)
      box([x,sea+0.16,z+0.42],[3.99,0.57,0.08],.cement,[0.12,0.175,0.134])
      box([x,deck+0.13,z-0.19],[3.99,0.26,0.85],.castConcrete,stone*1.16)
      // The wheel stop occupies exactly the collision line. Keep fittings on the cap.
      if j%2 == 0 {
        box([x,deck+0.27,z-0.18],[2.2,0.025,0.46],.marking,orange)
        box([x,deck-0.88,z+0.55],[0.68,1.45,0.37],.painted,rubber)
        spar([x,deck+0.27,z-0.18],[x,deck+0.71,z-0.18],radius:0.18,sides:10,tint:iron)
        spar([x-0.31,deck+0.65,z-0.18],[x+0.31,deck+0.67,z-0.18],radius:0.145,sides:8,tint:iron)
      }
      if j%3 == 0 {
        box([x,deck+0.014,z-2.7],[1.18,0.026,0.42],.metal,iron)
        for k in 0..<8 {
          box([x-0.48+Float(k)*0.13,deck+0.032,z-2.7],[0.054,0.017,0.35],.painted,rubber)
        }
      }
    }
    // Flush broken markings and inset drains guide vehicles to the brow of the quay.
    for j in 0..<8 {
      let zz=Float(385+j*7)
      for xx: Float in [2170,2180] {
        let a=RegionalAtlas.meshGround([xx,zz]), b=RegionalAtlas.meshGround([xx,zz+3])
        quad([xx,a+0.025,zz],[xx,b+0.025,zz+3],[xx+0.11,b+0.025,zz+3],
             [xx+0.11,a+0.025,zz],.marking,[0.54,0.48,0.31])
      }
    }
  }

  mutating func passengerLaunch() {
    let o = V3.zero
    let hull=V3(0.055,0.175,0.175), cream=V3(0.76,0.72,0.60)
    let teal=V3(0.085,0.235,0.225), rust=V3(0.30,0.16,0.106)
    let dark=V3(0.08,0.10,0.10), glass=V3(0.045,0.10,0.115)
    func p(_ x: Float,_ y: Float,_ z: Float)->V3 { o+[x,y,z] }
    // Hull stations: length, half beam and sheer above the waterline.
    let stations: [(Float,Float,Float)] = [(-11.5,2,1.66),(-10,2.68,1.54),(-6,2.94,1.48),
      (2.6,2.94,1.49),(6.3,2.66,1.65),(9,1.86,1.96),(11.45,0.10,2.44)]
    for j in 1..<stations.count {
      let (x,w,h)=stations[j-1],(xx,ww,hh)=stations[j]
      for s: Float in [-1,1] {
        let a=p(x,h,w*s),b=p(xx,hh,ww*s)
        quad(p(x,-1,w*0.7*s),p(xx,-1,ww*0.7*s),p(xx,0.18,ww*0.92*s),p(x,0.18,w*0.92*s),.painted,rust)
        quad(p(x,0.18,w*0.92*s),p(xx,0.18,ww*0.92*s),b,a,.painted,hull)
        quad(a,b,b-[0,0.14,0],a-[0,0.14,0],.painted,cream)
        spar(a+[0,-0.22,s*0.025],b+[0,-0.22,s*0.025],radius:0.08,tint:dark)
      }
      quad(p(x,h+0.01,-w),p(x,h+0.01,w),p(xx,hh+0.01,ww),p(xx,hh+0.01,-ww),.wood,[0.33,0.25,0.17])
    }
    let (x,w,h)=stations[0]
    quad(p(x,h,-w),p(x,h,w),p(x,-0.6,0.8*w),p(x,-0.6,-0.8*w),.painted,hull)
    box(p(-0.8,2.35,0),[12.2,1.7,4.3],.painted,cream)
    box(p(-0.8,3.38,0),[12.63,0.22,4.65],.metal,teal)
    for s: Float in [-1,1] {
      for j in 0..<8 {
        let x = -5.95+Float(j)*1.43
        box(p(x,2.62,s*2.156),[1.21,0.92,0.055],.painted,dark)
        box(p(x,2.62,s*2.19),[1.12,0.82,0.045],j==1 || j==2 || j==5 ? .cabinGlass : .window,glass)
      }
      for j in 0..<8 {
        let x = -9.7+Float(j)*2.45
        let railZ: Float = j == 7 ? 2.19 : 2.6
        spar(p(x,1.47,s*railZ),p(x,2.27,s*railZ),radius:0.045,tint:cream)
      }
      spar(p(-9.7,2.27,s*2.6),p(5,2.27,s*2.6),radius:0.052,tint:cream)
      spar(p(5,2.27,s*2.6),p(7.45,2.27,s*2.19),radius:0.052,tint:cream)
    }
    // Service hardware follows the hull. Closed fenders hang against
    // the gunwale and the rails carry two white-banded life rings.
    let canvas = V3(0.79,0.68,0.44), rescue = V3(0.91,0.12,0.021)
    for sign: Float in [-1,1] {
      for j in 0..<4 {
        let x = -6.35 + Float(j)*2.77
        let center = p(x,0.89,sign*2.96)
        for k in 0..<12 {
          func rim(_ index: Int) -> V3 {
            let a = Float(index)*Float.pi/6
            return center + V3(0.33*cos(a),0.33*sin(a),0)
          }
          spar(rim(k),rim(k+1),radius:0.112,sides:6,finish:.painted,tint:dark)
        }
        for dir:Float in [-1,1] {
          spar(center+[dir*0.13,0.31,0],p(x+dir*0.22,1.47,sign*2.88),radius:0.024,tint:canvas)
        }
      }
      for x: Float in [-5.45,3.65] {
        let center = p(x,2.02,sign*2.71)
        for k in 0..<16 {
          func ring(_ index: Int) -> V3 {
            let a = Float(index)*Float.pi/8
            return center + V3(0.365*cos(a),0.365*sin(a),0)
          }
          spar(ring(k),ring(k+1),radius:0.083,sides:6,finish:.painted,
               tint:k.isMultiple(of:4) ? cream : rescue)
        }
      }
      for j in 0..<8 {
        let x = -5.95 + Float(j)*1.43
        box(p(x,2.63,sign*2.22),[0.047,0.88,0.033],.metal,teal)
        box(p(x,2.155,sign*2.21),[1.27,0.038,0.15],.metal,teal)
      }
      for x: Float in [-6.85,-3.1,0.66,4.93] {
        spar(p(x,1.48,sign*2.38),p(x,3.34,sign*2.29),radius:0.047,tint:cream)
      }
      // The bow narrows inboard of the fairlead. Tie the outer roller
      // to the topsides with a shelf and a diagonal knee.
      box(p(8,1.54,sign*2.22),[0.60,0.10,0.66],.metal,teal)
      spar(p(8,1.03,sign*1.96),p(8,1.53,sign*2.46),radius:0.066,tint:teal)
      box(p(-9,1.53,sign*2.45),[0.60,0.12,0.28],.metal,teal)
      for x: Float in [-9,8] {
        box(p(x,1.63,sign*2.45),[0.54,0.14,0.17],.metal,dark)
      }
    }
    box(p(2.65,3.98,0),[3.8,1.28,3.5],.painted,cream)
    box(p(4.57,4.13,0),[0.08,0.73,3.15],.window,glass)
    for s:Float in [-1,1] { box(p(2.7,4.12,s*1.77),[2.9,0.70,0.08],.window,glass) }
    for sign:Float in [-1,1] {
      for x: Float in [1.96,2.72,3.48] {
        box(p(x,4.12,sign*1.82),[0.065,0.76,0.048],.painted,cream)
      }
      spar(p(2.1,6.44,sign*0.71),p(4.42,4.76,sign*1.74),radius:0.021,tint:dark)
      spar(p(2.1,6.44,sign*0.71),p(-6.42,3.49,sign*2.04),radius:0.021,tint:dark)
    }
    box(p(2.65,4.68,0),[4.15,0.16,3.89],.painted,teal)
    spar(p(-3.8,3.38,0),p(-4.15,5.25,0),radius:0.47,sides:12,tint:rust)
    spar(p(-4.12,5.07,0),p(-4.2,5.50,0),radius:0.48,sides:12,tint:dark)
    spar(p(2.1,4.68,0),p(2.1,6.95,0),radius:0.055,tint:cream)
    spar(p(2.1,6.48,-0.78),p(2.1,6.48,0.78),radius:0.045,tint:cream)
  }

  // Origin at the centre of the folding bail. The two long uprights leave
  // room for the giver and receiver to hold different ends simultaneously.
  mutating func harbourFlask() {
    let brass = V3(0.61,0.34,0.12), enamel = V3(0.51,0.068,0.03)
    let steel = V3(0.33,0.32,0.28), dark = V3(0.04,0.026,0.019)
    func neck(_ y: Float) -> V3 { [0,y,0] }
    spar(neck(-0.312),neck(-0.116),radius:0.081,sides:24,finish:.painted,tint:enamel)
    spar(neck(-0.320),neck(-0.301),radius:0.083,sides:24,tint:steel)
    spar(neck(-0.130),neck(-0.107),radius:0.084,sides:24,tint:brass)
    spar(neck(-0.108),neck(-0.091),radius:0.070,sides:24,tint:steel)
    spar(neck(-0.094),neck(-0.080),radius:0.065,sides:24,finish:.painted,tint:dark)
    for y: Float in [-0.271,-0.261,-0.152] {
      spar(neck(y),neck(y+0.004),radius:0.0825,sides:24,tint:brass)
    }
    for sign: Float in [-1,1] {
      spar([0,-0.15,sign*0.074],[0,-0.15,sign*0.099],radius:0.014,tint:steel)
      spar([0,-0.15,sign*0.092],[0,0,sign*0.092],radius:0.005,tint:brass)
    }
    spar([0,0,-0.096],[0,0,0.096],radius:0.010,sides:12,finish:.wood,tint:dark)
  }

  mutating func ropeLink() {
    spar([0,0,0],[0,1,0],radius:1,sides:8,finish:.painted,tint:[0.46,0.34,0.20])
  }

  mutating func mooring(_ line: HarbourRun.Line) {
    let a = Mooring.fairlead(line,launch:HarbourRun().launch), b = Mooring.post(line)
    let hemp = V3(0.46,0.34,0.20)
    var last = a
    for i in 1...10 {
      let p = Mooring.sag(a,b,depth:0.50,at:Float(i)/10)
      spar(last,p,radius:0.035,sides:8,finish:.painted,tint:hemp)
      last = p
    }
    // A turn around the neck is visible from the approach to either end.
    for i in 0..<16 {
      func wrap(_ step: Int) -> V3 {
        let t = Float(step)/16
        return b+[0.202*cos(2 * .pi*t),-0.135+0.052*t,0.202*sin(2 * .pi*t)]
      }
      spar(wrap(i),wrap(i+1),radius:0.029,finish:.painted,tint:hemp)
    }
  }
}

extension QuarterStreetscape {
  // Shader UVs for the apron are measured from the centre loading-bay fixture.
  static let shedLampOffset = V3(-6.28,3.48,0)
  static let shedBaySpacing: Float = 6.5

  mutating func sagarShed(_ site: RegionalAtlas.Site) {
    let c=site.center, w=(site.bounds.upper.x-site.bounds.lower.x)/2
    let d=(site.bounds.upper.y-site.bounds.lower.y)/2, eaves=site.height
    let y=RegionalAtlas.meshGround(c)
    func p(_ x:Float,_ h:Float,_ z:Float)->V3 { [c.x+x,y+h,c.y+z] }
    let sheet=V3(0.27,0.39,0.36), zinc=V3(0.40,0.43,0.39), dark=V3(0.10,0.14,0.14)
    wall(site.bounds,min(RegionalAtlas.meshGround(site.bounds.lower),y)-0.55,y+1.05,
         .firedBrick,[0.48,0.29,0.20])
    box(p(0,3.36,0),[2*w,4.62,2*d],.painted,sheet)
    for sign:Float in [-1,1] {
      let end=sign*(d+0.015)
      quad(p(-w,eaves,end),p(w,eaves,end),p(0,eaves+1.50,end),p(-w,eaves,end),.painted,sheet)
      for j in -10...10 {
        let x=Float(j)*0.49
        box(p(x,3.36,end+sign*0.04),[0.073,4.58,0.085],.metal,sheet*0.87)
      }
      let a=p(sign*(w+0.48),eaves,-d-0.5), b=p(0,eaves+1.60,-d-0.5)
      let length=V3(0,0,2*d+1)
      quad(a,b,b+length,a+length,.metal,zinc)
      spar(a,a+length,radius:0.085,tint:zinc)
    }
    for j in -20...20 {
      let z=Float(j)*0.51
      box(p(-w-0.035,3.36,z),[0.082,4.60,0.06],.painted,sheet*0.83)
    }
    for bay:Float in [-Self.shedBaySpacing,0,Self.shedBaySpacing] {
      box(p(-w-0.09,1.78,bay),[0.14,3.55,4.35],.metal,dark)
      box(p(-w-0.18,1.70,bay),[0.08,3.30,4.04],.painted,[0.24,0.29,0.28])
      for k in 0..<15 {
        box(p(-w-0.23,0.17+Float(k)*0.21,bay),[0.05,0.037,4],.metal,zinc)
      }
      box(p(-w-0.2,4.23,bay),[0.26,0.83,4.75],.metal,dark)
      for k in -2...2 {
        box(p(-w-0.35,4.23,bay+Float(k)*0.89),[0.05,0.64,0.82],.window,[0.08,0.17,0.18])
      }
      box(p(-w-0.7,3.60,bay),[1.8,0.13,4.95],.metal,zinc)
      box(p(0,0,bay)+Self.shedLampOffset,[0.29,0.09,1.08],.streetLamp,[0.68,0.65,0.51])
    }
    box(p(0,4.19,-d-0.13),[8.6,1.32,0.20],.painted,dark)
    // A painted cargo-handler mark faces the approach on the north gable.
    for j in 0..<3 {
      box(p(-3.48+Float(j)*0.31,4.05+Float(j)*0.13,-d-0.25),[0.25,0.39,0.032],.marking,[0.82,0.53,0.18])
    }
    box(p(-w-0.41,5.09,0),[0.17,0.77,6.94],.painted,dark)
    letters("SAGAR PORT",x:c.x-w-0.51,y:y+5.08,z:c.y,side:-1,pitch:0.075)
    spar(p(w-0.1,0.02,-d-0.19),p(w-0.1,eaves,-d-0.19),radius:0.088,tint:zinc)
  }

  mutating func sagarFreight(_ site: RegionalAtlas.Site) {
    let c=site.center, y=RegionalAtlas.meshGround(c)
    let steel=V3(0.18,0.19,0.17)
    for (dx,level,pigment):(Float,Float,V3) in
      [(-1.36,0,[0.55,0.24,0.15]),(1.36,0,[0.20,0.32,0.32]),(-1.36,2.59,[0.34,0.40,0.33])] {
      let origin=V3(c.x+dx,y+level,c.y)
      func p(_ a:Float,_ b:Float,_ d:Float)->V3 { origin+[a,b,d] }
      box(p(0,1.30,0),[2.42,2.56,12.16],.painted,pigment)
      for sign:Float in [-1,1] {
        for j in 0..<29 {
          let z=Float(j)*0.412-5.77
          box(p(sign*1.222,1.29,z),[0.075,2.37,0.085],.painted,pigment*0.84)
        }
        for h:Float in [0.09,2.50] { box(p(sign*1.22,h,0),[0.09,0.15,12.18],.metal,pigment) }
        for xx: Float in [-0.91,-0.31,0.31,0.91] {
          spar(p(xx,0.12,sign*6.10),p(xx,2.47,sign*6.10),radius:0.043,tint:steel)
          box(p(xx+0.10,0.86,sign*6.15),[0.23,0.062,0.07],.metal,steel)
        }
      }
      box(p(0.64,2.00,-6.10),[0.43,0.20,0.045],.marking,[0.72,0.57,0.31])
    }
  }
}
