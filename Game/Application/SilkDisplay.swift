import simd

extension QuarterStreetscape {
  // Vertical pleats with a softer, slightly scalloped hem. Shared normals
  // across the pleats keep the narrow fiber highlight continuous.
  mutating func brocade(_ base: V3, facing: V3, width: Float, height: Float,
                        amplitude: Float, phase: Float, pigment: V3) {
    let right = V3(facing.z,0,-facing.x)
    func vertex(_ j: Int, top: Bool) -> QuarterVertex {
      let u = Float(j)/12
      let angle = u*4*Float.pi + phase
      let depth = amplitude*sin(angle)
      let slope = amplitude*4*Float.pi*cos(angle)/width
      let normal = simd_normalize(facing-right*slope)
      let hem = amplitude*0.36*(1+cos(angle))
      let p = base + right*((u-0.5)*width) + facing*depth + V3(0,top ? height : hem,0)
      return QuarterVertex(p,normal,[u,top ? 1 : 0],pigment*(0.86+0.14*sin(angle)))
    }
    for j in 0..<12 {
      let a = vertex(j,top:false), b = vertex(j+1,top:false)
      let c = vertex(j+1,top:true), d = vertex(j,top:true)
      batches[.brocade,default:[]] += [a,b,c,a,c,d]
    }
  }

  mutating func silkSign(_ origin: V3) {
    let center = origin + V3(0,3.64,0.168)
    let brass = V3(0.71,0.46,0.17)
    // A bevel joins the panel to the fascia. No hidden front face can
    // compete with the lettering in the depth buffer.
    let rim = [V3(-1.29,-0.44,0),V3(1.29,-0.44,0),V3(1.29,0.44,0),V3(-1.29,0.44,0)]
    for i in 0..<4 {
      let a = rim[i], b = rim[(i+1)%4]
      let scale = V3(1.035,1.082,1), back = center-[0,0,0.14]
      quad(back+a*scale,back+b*scale,center+b,center+a,.wood,[0.19,0.085,0.026])
    }
    func corner(_ u: Float, _ v: Float) -> QuarterVertex {
      QuarterVertex(center+V3((u-0.5)*2.58,(v-0.5)*0.88,0),[0,0,1],[u,v],V3(repeating:1))
    }
    let a = corner(0,0), b = corner(1,0), c = corner(1,1), d = corner(0,1)
    batches[.silkFascia,default:[]] += [a,b,c,a,c,d]
    for sign: Float in [-1,1] {
      box(center+[sign*2.85,0,-0.126],[2.82,0.025,0.016],.metal,brass)
      for row in 0..<3 {
        let h = Float(row)*0.165
        box(origin+[sign*3.16,0.135+h,0.021],[3.02,0.024,0.033],.wood,[0.19,0.062,0.026])
      }
    }
  }

  mutating func silkWindow(_ origin: V3, center: Float, index: Int, side: Float) {
    let pigments: [V3] = [[0.43,0.018,0.054],[0.027,0.19,0.15],[0.76,0.28,0.035],
                          [0.12,0.054,0.26],[0.65,0.36,0.18],[0.07,0.13,0.21]]
    let seed = index + (side > 0 ? 2 : 0)
    let height = 1.01 + Float((seed*3)%5)*0.116
    brocade(origin+[center,2.51-height,-0.15],facing:[0,0,1],width:0.585,
             height:height,amplitude:0.044,phase:Float(seed),pigment:pigments[seed])
    // Only visible faces of stacked cloth bolts behind the sill.
    for j in 0..<(2 + seed%3) {
      let p = origin + V3(center-0.283+0.031*sin(Float(seed+j)),0.68+Float(j)*0.077,-0.125)
      let end = p+V3(0.56,0,0), rise = V3(0,0.073,0), back = V3(0,0,-0.07)
      let tint = pigments[(seed+j+1)%6]
      quad(p,end,end+rise,p+rise,.painted,tint)
      quad(p+rise,end+rise,end+rise+back,p+rise+back,.painted,tint*1.14)
      let band = p+[0.46,0,0.002], w = V3(0.03,0,0)
      quad(band,band+w,band+w+rise,band+rise,.metal,[0.81,0.58,0.21])
    }
  }
}
