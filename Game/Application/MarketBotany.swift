import MonsoonWorld
import simd

extension QuarterStreetscape {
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
      func sample(_ t: Float, _ side: Float) -> QuarterVertex {
        let curve = 4*t*(1-t)
        let span = width * curve
        let lift = height*t + arch*curve - abs(side)*span*0.29
        let p = root + ray*(reach*t) + up*lift + across*(side*span)
        let slope = height + 4*arch*(1-2*t)
        let face = simd_normalize(up*reach - ray*slope)
        let n = simd_normalize(face + across*(0.29*side))
        let pigment = tint * (0.71 + 0.43*t - 0.12*abs(side))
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
