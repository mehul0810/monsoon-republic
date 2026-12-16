import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Twenty pointed leaflets per side reuse the two triangles previously
  /// occupied by each rectangular strip. Both halves share every midrib
  /// sample, including the wind weight, so the spine cannot open in a gust.
  mutating func marketPalmCrown(_ crown: V3, index: Int, scatter: ProgressiveScatter2D) {
    let up = V3(0,1,0)
    for j in 0..<18 {
      let seed = scatter.point(at: UInt32(64+j))
      let age = Float(j)/17
      let young = 1-simd_smoothstep(0,0.38,age)
      let old = simd_smoothstep(0.68,1,age)
      let bearing = Float(index)+Float(j)*2.39996+(seed.x-0.5)*0.29
      let ray = V3(cos(bearing),0,sin(bearing))
      let side = simd_cross(ray,up)
      let reach = 2.91+0.42*seed.y-1.83*young-0.51*old
      let curl = (seed.x-0.5)*0.62
      let tip = 0.28 + 1.62*young - 1.11*age - 0.77*old + 0.21*(seed.y-0.5)
      let arch = 0.72+0.29*seed.x-0.44*young
      let fresh = V3(0.069,0.184,0.039)+V3(0.066,0.064,0.004)*young
      let dry = V3(0.192,0.133,0.032)
      let bronze = old*old*(0.28+0.66*seed.y)
      let pigment = (fresh+(dry-fresh)*bronze)*(0.83+0.26*seed.x)

      func rib(_ t: Float) -> QuarterVertex {
        let lift = tip*t+4*arch*t*(1-t)
        let p = crown+ray*(reach*t)+side*(curl*t*t)+up*lift
        let normal = simd_normalize(up*reach-ray*(tip+4*arch*(1-2*t)))
        let color = pigment*(0.71+0.38*t)+V3(0.042,0.021,0.004)
        return QuarterVertex(p,normal,[0.5,t],color)
      }
      var a = rib(0)
      for k in 0..<20 {
        let b = rib(Float(k+1)/20)
        let t = (Float(k)+0.5)/20
        let fan = sin(.pi*t)
        let p = V3(a.p.x,a.p.y,a.p.z), q = V3(b.p.x,b.p.y,b.p.z)
        let along = simd_normalize(V3(q.x-p.x,0,q.z-p.z))
        let across = simd_cross(along,up)
        for sign: Float in [-1,1] {
          let key = UInt32(100+j*40+2*k+(sign > 0 ? 1 : 0))
          let sample = scatter.point(at:key)
          let span = (0.055+0.647*fan)*(0.79+0.31*sample.x)*(1-0.55*young)
          let sweep = (0.085+0.165*fan)*(0.75+0.49*sample.y)
          let sag = span*(0.21+0.49*sample.y+0.34*old)
          let edge = across*(sign*span)+along*sweep-up*sag
          let normal = simd_normalize(simd_cross(q-p,edge)) * -sign
          let worn = old*simd_smoothstep(0.41,1,t)
          let color = pigment*(0.66+0.37*sample.x)+V3(0.099,0.041,0.002)*worn
          let uv = SIMD2<Float>(sign < 0 ? 0 : 1,min(1,t+span*0.14))
          let leaf = QuarterVertex((p+q)*0.5+edge,normal,uv,color)
          batches[.districtLeaf,default:[]] += sign < 0 ? [a,b,leaf] : [b,a,leaf]
        }
        a = b
      }
    }
  }

  /// Roots sit 6 mm into the soil. The negative Z edge stays open for the seat.
  mutating func marketBotany(_ x: Float, _ index: Int) {
    let z = RegionalAtlas.CoastMarket.planter
    let bed = V3(x, RegionalAtlas.surface([x,z]) + 0.444, z)
    let up = V3(0,1,0)
    let phase = Float(index) * 2.39996

    // Fold both halves about the midrib. UV.y weights wind from root to tip.
    func blade(_ root: V3, _ angle: Float, _ reach: Float, _ height: Float,
               _ width: Float, _ arch: Float, _ tint: V3, long: Bool = false) {
      let ray = V3(cos(angle),0,sin(angle))
      let across = simd_cross(up,ray)
      // Broad, fluted waist on the ginger. Shade the older blades under
      // the flowers and keep the seat, collar and original tips clear.
      let lush = RegionalAtlas.landscape
      let bladeWidth = lush ? width*(1.27+0.11*sin(angle)) : width
      let sun = lush ? 0.87+0.14*cos(angle+phase) : 1
      func sample(_ t: Float, _ side: Float) -> QuarterVertex {
        let curve = 4*t*(1-t)
        let span = bladeWidth * curve
        let lift = height*t + arch*curve - abs(side)*span*0.29
        let p = root + ray*(reach*t) + up*lift + across*(side*span)
        let slope = height + 4*arch*(1-2*t)
        let face = simd_normalize(up*reach - ray*slope)
        let n = simd_normalize(face + across*(0.29*side))
        var pigment = tint * (0.71 + 0.43*t - 0.12*abs(side))
        if lush {
          pigment *= sun*(0.68+0.39*t)
          if long { pigment += V3(0.044,0.026,0.003)*curve*(1-abs(side)) }
        }
        return QuarterVertex(p,n,[0.5 + side*0.5,t],pigment)
      }
      let start = sample(0,0), end = sample(1,0)
      let t: Float = long ? 0.35 : 0.52
      let a = sample(t,-1), b = sample(t,0), c = sample(t,1)
      batches[.districtLeaf,default:[]] += [start,a,b, start,b,c]
      if long {
        let d = sample(0.73,-1), e = sample(0.73,0), f = sample(0.73,1)
        batches[.districtLeaf,default:[]] += [
          a,d,b, b,d,e, b,e,c, c,e,f, d,end,e, e,end,f
        ]
      } else {
        batches[.districtLeaf,default:[]] += [a,end,b, b,end,c]
      }
    }

    for side: Float in [-1,1] {
      // Arching ginger foliage with occasional copper-red new growth.
      for j in 0..<4 {
        let spin = phase + Float(j)*1.79 + side
        let root = bed + V3(side*(0.68+Float(j)*0.31),0,0.31+0.04*sin(spin))
        for k in 0..<6 {
          let t = Float(k)/5
          let height = (0.22 + t*0.41) * (1 + 0.17*sin(spin))
          let green = V3(0.037,0.171,0.046) + V3(0.086,0.105,0.009)*t
          blade(root,spin+Float(k)*2.4,0.26-0.17*t,height,0.074-0.03*t,
                0.15-0.09*t,green,long:true)
        }
        if (j+index).isMultiple(of:2) {
          for k in 0..<3 {
            blade(root,spin+Float(k)*2.094,0.067,0.67+Float(k)*0.035,
                  0.032,0.025,V3(0.57,0.084,0.025))
          }
        }
      }
      // Low spreading rosettes along the bench, leaving the palm base clear.
      for j in 0..<6 {
        let spin = phase + side*Float(j)*2.4
        let root = bed + V3(side*(0.54+Float(j)*0.23),0,0.016+0.029*cos(spin))
        for k in 0..<5 {
          let angle = spin + Float(k)*1.257
          let tint = V3(0.145,0.28,0.047)*(0.9+0.19*sin(angle))
          blade(root,angle,0.16,0.083+0.033*cos(angle),0.047,0.081,tint)
        }
      }
    }
  }
}
