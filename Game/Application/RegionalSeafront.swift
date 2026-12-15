import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Detached outer mole, measured from the Sagar waterline. Keep the open
  /// western approach and the moored passenger launch clear.
  mutating func regionalSeafront() {
    let sea = RegionalAtlas.waterLevel([2204,546])
    let oxide = V3(0.51,0.068,0.032), chalk = V3(0.78,0.738,0.596)
    let coal = V3(0.038,0.054,0.056), stone = V3(0.39,0.353,0.297)
    let up = V3(0,1,0)
    func radial(_ angle: Float) -> V3 { [cos(angle),0,sin(angle)] }
    func rod(_ a: V3, _ b: V3, _ radius: Float, _ tint: V3) {
      let axis = simd_normalize(b-a)
      let x = simd_normalize(simd_cross(axis,abs(axis.y) < 0.9 ? up : V3(0,0,1)))*radius
      let z = simd_cross(axis,x)
      for (p,q) in [(x,z),(z,-x),(-x,-z),(-z,x)] {
        quad(a+p,a+q,b+q,b+p,.metal,tint)
      }
    }

    // Hand-laid armour stone. Two rows overlap at each side, darkened at
    // the splash line. Irregular shoulders break up the straight sea wall.
    func armour(_ center: V3, _ seed: Int, _ height: Float) {
      let shade = V3(0.235,0.226,0.201)*(0.64+Float(seed%9)*0.067)
      let angle = Float(seed)*2.399
      func edge(_ corner: Int) -> V3 {
        let j = corner%5
        let r = 1.14+Float((seed+3*j)%7)*0.091
        let rise = height*(0.66+0.33*cos(angle+Float(j)))
        return center + radial(angle+Float(j)*(2*Float.pi/5))*r + up*rise
      }
      let peak = center+up*height+radial(angle)*0.31
      for i in 0..<5 {
        let a = edge(i), b = edge(i+1)
        func foot(_ p: V3) -> V3 { center+(p-center)*V3(1.36,0,1.36)-up*1.35 }
        quad(foot(a),a,b,foot(b),.cement,shade*0.64)
        let n = simd_normalize(simd_cross(peak-a,b-a))
        for p in [a,peak,b] {
          batches[.cement,default:[]].append(QuarterVertex(p,n,[p.x,p.z],shade))
        }
      }
    }
    func reach(_ start: V3, _ step: V3, _ count: Int) {
      let outside = simd_cross(up,step)
      let along = step*step, across = outside*outside
      for j in 0..<count {
        let p = start+step*(Float(j)*4+2)
        let tint = stone*(0.92+Float(j%4)*0.045)
        box(p-up*3.23,along*4+across*6.4+up*10.54,.castConcrete,tint)
        box(p+up*2.18,along*3.98+across*6.6+up*0.34,.cement,tint*1.26)
        box(p+outside*2.83+up*2.65,along*3.97+across*0.66+up*0.63,.castConcrete,tint)
        for side: Float in [-1,1] {
          if side < 0 && j%7 == 4 {
            // Leave a gap in the boulders below each rescue ladder.
            let base = p-outside*3.52
            for end: Float in [-1,1] {
              let bar = base+step*(end*0.35)
              rod(bar-up*0.67,bar+up*3.1,0.058,oxide)
              rod(bar+up*3.1,bar+up*3.1+outside*0.55,0.058,oxide)
              rod(bar+up*3.1+outside*0.55,bar+up*2.31+outside*0.55,0.058,oxide)
            }
            for rung in 0..<10 {
              let q = base+up*(Float(rung)*0.28-0.42)
              rod(q-step*0.35,q+step*0.35,0.045,oxide)
            }
            continue
          }
          for k in 0..<2 {
            let seed = j*31+k*13+(side < 0 ? 127 : 0)
            let offset = k == 0 ? Float(-1) : 1
            let toe = p+outside*side*3.86+step*offset
            armour(toe,seed,1.58+0.56*sin(Float(seed)))
            if side > 0 {
              armour(toe+outside*1.84+step*0.62,seed+8,0.83+0.25*cos(Float(seed)))
            }
          }
        }
        if j%3 == 1 {
          let post = p-outside*2.71+up*2.35
          box(post+up*0.34,[0.32,0.68,0.32],.metal,coal)
          box(post+up*0.61,[0.42,0.12,0.42],.painted,[0.81,0.46,0.072])
        }
      }
    }
    reach([2304,sea,463],[0,0,1],20)
    reach([2307.2,sea,546],[-1,0,0],25)

    // A tapered masonry light with recessed windows, a cantilevered gallery
    // and a copper cap. The lantern is emissive, with no simulated beam.
    let center = V3(2204,sea,546)
    let verdigris = V3(0.053,0.224,0.192)
    func course(_ bottom: Float, _ top: Float, _ base: Float, _ rim: Float,
                _ finish: Finish, _ color: V3) {
      for i in 0..<24 {
        let u = radial(Float(i)*Float.pi/12), v = radial(Float((i+1)%24)*Float.pi/12)
        let lo = center+up*bottom, hi = center+up*top
        quad(lo+u*base,hi+u*rim,hi+v*rim,lo+v*base,finish,color)
      }
    }
    course(-8.5,1.85,7.6,6.22,.castConcrete,stone*0.76)
    // A low step keeps the plinth clear of the overlapping deck cap.
    course(1.85,2.43,6.45,6.45,.cement,stone)
    course(2.43,2.43,6.45,3.78,.cement,stone*1.19)
    course(2.43,3.77,3.78,3.63,.castConcrete,stone)
    course(3.77,4.03,3.82,3.25,.painted,chalk)
    box(center+[0,3.83,-3.59],[1.45,2.96,0.47],.metal,coal)
    box(center+[0,3.71,-3.84],[1.22,2.69,0.065],.painted,verdigris)
    box(center+[0,5.37,-3.55],[1.86,0.16,1.19],.cement,chalk)
    for i in 0..<5 {
      let y = 4.03+Float(i)*3.6, r = 3.25-Float(i)*0.225
      course(y,y+3.6,r,r-0.225,.painted,i%2 == 0 ? chalk : oxide)
      for side: Float in [-1,1] {
        let sill = center+V3(0,y+1.51,side*(r-0.067))
        box(sill,[0.83,1.56,0.157],.metal,coal)
        box(sill+V3(0,0,side*0.082),[0.61,1.32,0.027],.cabinGlass,[0.073,0.124,0.13])
        box(sill+V3(0,0,side*0.107),[0.065,1.42,0.052],.metal,coal)
        box(sill+V3(0,-0.83,side*0.072),[1.02,0.14,0.38],.cement,chalk)
      }
    }
    course(22.03,22.91,2.125,3.38,.painted,chalk)
    course(22.91,23.19,3.38,3.38,.metal,coal)
    course(23.19,23.19,3.38,1.72,.metal,coal)
    course(23.19,24.16,1.72,1.72,.painted,oxide)
    course(24.16,26.18,1.70,1.70,.lampDiffuser,[0.88,0.685,0.32])
    course(26.18,26.45,2.03,2.03,.metal,coal)
    course(26.45,27.91,2.03,0.20,.metal,verdigris)
    rod(center+up*27.82,center+up*29.46,0.18,coal)
    for i in 0..<16 {
      let u = radial(Float(i)*Float.pi/8), v = radial(Float((i+1)%16)*Float.pi/8)
      let post = center+u*3.23+up*23.16
      rod(post,post+up*1.16,0.061,coal)
      for y: Float in [23.67,24.29] {
        rod(center+u*3.23+up*y,center+v*3.23+up*y,0.061,coal)
      }
      rod(center+u*1.71+up*24.08,center+u*1.71+up*26.23,0.082,coal)
    }

    // Two fishing boats riding at anchor inside the mole. Opposed headings
    // keep both working decks and the splayed net booms readable from shore.
    func cutter(_ origin: V3, _ heading: Float, _ paint: V3) {
      func p(_ x: Float, _ y: Float, _ z: Float) -> V3 { origin+V3(heading*x,y,z) }
      let frames: [(Float,Float,Float)] = [
        (-8,1.61,1.53),(-6,2.12,1.42),(-2,2.30,1.32),(2,2.18,1.39),
        (5.2,1.54,1.75),(7.7,0.66,2.18),(8.35,0.06,2.46)
      ]
      for ((x,w,h),(xx,ww,hh)) in zip(frames,frames.dropFirst()) {
        for side: Float in [-1,1] {
          let a = p(x,h,w*side), b = p(xx,hh,ww*side)
          let c = p(xx,0.26,ww*side*0.86), d = p(x,0.26,w*side*0.86)
          let e = p(x,-0.91,w*side*0.66), f = p(xx,-0.91,ww*side*0.66)
          if heading*side > 0 {
            quad(a,d,c,b,.painted,paint)
            quad(d,e,f,c,.painted,oxide)
          } else {
            quad(a,b,c,d,.painted,paint)
            quad(d,c,f,e,.painted,oxide)
          }
          rod(a,b,0.094,chalk)
        }
        let z = w*heading, zz = ww*heading
        quad(p(x,h,-z),p(x,h,z),p(xx,hh,zz),p(xx,hh,-zz),.wood,stone)
      }
      let stern = heading*1.61
      quad(p(-8,-0.91,-stern*0.66),p(-8,-0.91,stern*0.66),
           p(-8,1.53,stern),p(-8,1.53,-stern),.painted,paint)
      quad(p(8.35,-0.91,heading*0.0396),p(8.35,-0.91,-heading*0.0396),
           p(8.35,2.46,-heading*0.06),p(8.35,2.46,heading*0.06),.painted,paint)
      box(p(1.42,2.37,0),[4.1,2.0,3.28],.painted,chalk)
      box(p(1.42,3.46,0),[4.72,0.21,3.65],.painted,paint)
      for i in -1...1 {
        box(p(3.49,2.67,Float(i)*0.94),[0.07,0.79,0.82],.cabinGlass,coal)
        box(p(-3.44,1.70,Float(i)*0.96),[1.6,0.72,0.85],.painted,i == 0 ? oxide : paint)
      }
      for s: Float in [-1,1] {
        for i in 0..<3 {
          box(p(0.16+Float(i)*1.23,2.69,s*1.66),[1.00,0.83,0.07],.cabinGlass,coal)
        }
        rod(p(-5.6,1.37,s*1.72),p(-4.9,5.47,s*1.36),0.097,oxide)
        rod(p(-4.9,5.47,s*1.36),p(-2.3,7.65,s*4.19),0.116,chalk)
        rod(p(-2.3,7.65,s*4.19),p(-1.08,9.8,0),0.036,coal)
        rod(p(-2.3,7.65,s*4.19),p(-2.3,3.57,s*4.19),0.034,coal)
        box(p(-2.3,3.52,s*4.19),[0.24,0.42,0.22],.painted,oxide)
      }
      rod(p(-1.08,1.32,0),p(-1.08,10.36,0),0.108,chalk)
      rod(p(-1.08,9.58,-1.23),p(-1.08,9.58,1.23),0.067,coal)
      rod(p(-4.9,5.47,-1.36),p(-4.9,5.47,1.36),0.10,oxide)
      rod(p(3.50,3.52,0),p(8.34,2.44,0),0.044,coal)
      box(p(1.42,3.78,0),[0.95,0.43,0.68],.metal,coal)
    }
    cutter([2241,sea,506],1,[0.035,0.251,0.252])
    cutter([2274,sea,522],-1,[0.63,0.226,0.043])
  }
}
