import simd

extension QuarterStreetscape {
  /// Original counter dressing. Dimensions refer to the packed stone slab and
  /// both timber shelf tops in build-tea-counter.py, in metres.
  mutating func teaServiceProps() {
    let gold = V3(0.72,0.38,0.094)
    let patina = V3(0.29,0.129,0.03)
    let foot = V3(0.052,0.024,0.012)
    let steel = V3(0.54,0.51,0.46)
    let cream = V3(0.84,0.735,0.53)
    let ochre = V3(0.57,0.195,0.038)
    let teal = V3(0.027,0.21,0.165)

    // Rolled brass masala tray. Both bowls and the bark rest on the recessed bed.
    serviceVessel([19.892,1.005,4.713], sides:24, start:0.123, rings:[
      (0.138,0.003,.painted,foot), (0.152,0.019,.metal,patina),
      (0.154,0.022,.metal,gold), (0.153,0.025,.metal,gold),
      (0.149,0.025,.metal,gold), (0.146,0.020,.metal,patina),
      (0.136,0.010,.metal,gold), (0,0.010,.metal,[0.39,0.186,0.052])
    ])
    for (z,spice) in [(Float(4.644),V3(0.76,0.241,0.037)),(4.778,V3(0.202,0.21,0.058))] {
      serviceVessel([19.922,1.015,z], sides:20, start:0.035, rings:[
        (0.041,0.004,.painted,foot), (0.053,0.024,.metal,patina),
        (0.058,0.051,.metal,gold), (0.061,0.054,.metal,gold),
        (0.060,0.058,.metal,gold), (0.055,0.058,.metal,gold),
        (0.052,0.047,.metal,patina), (0.034,0.057,.painted,spice),
        (0.009,0.064,.painted,spice*1.2), (0,0.065,.painted,spice)
      ])
    }
    // Green cardamom pods, with alternating light and dark longitudinal facets.
    for row in -2...2 {
      for col in -2...2 {
        let d = row*row + col*col
        if d > 6 { continue }
        let center = V3(19.922 + Float(row)*0.012, 1.080-Float(d)*0.0012, 4.778+Float(col)*0.016)
        let phase = Float(row*7+col)*0.17
        let along = V3(0.007*sin(phase),0,0.007*cos(phase))
        let across = V3(0.004*cos(phase),0,-0.004*sin(phase))
        let lift = V3(0,0.004,0)
        let green = V3(0.31,0.342,0.072)*(1+0.19*sin(phase*5))
        for sign: Float in [-1,1] {
          let side = across*sign
          let ends = along*sign
          let tint = sign > 0 ? green : green*0.77
          let normal = simd_normalize(side+lift)
          for offset in [-ends,lift,side,side,lift,ends] {
            batches[.painted,default:[]].append(QuarterVertex(center+offset,normal,.zero,tint))
          }
        }
      }
    }
    for i in 0..<3 {
      let z = 4.706 + Float(i)*0.011
      let length = 0.165 - Float(i)*0.014
      let x = 19.801 + Float(i)*0.015
      box([x,1.021,z],[0.013,0.012,length],.wood,[0.34,0.085,0.024])
      box([x-0.003,1.028,z],[0.004,0.002,length],.wood,[0.51,0.179,0.055])
    }

    // Two-tone preserve jars with thrown shoulders, fitted lids and a lifting knob.
    let jars: [(V3,V3,Float)] = [
      ([20.20,1.005,4.726],teal,1.08), ([20.14,1.005,5.83],ochre,1),
      ([20.17,1.005,6.078],teal,0.83), ([21.61,2.2435,3.71],ochre,0.90),
      ([21.61,2.2435,3.965],teal,0.83), ([21.61,2.2435,6.22],ochre,1)
    ]
    for (point,glaze,scale) in jars {
      serviceVessel(point, sides:point.x < 21 ? 16 : 12, start:0.061, rings:[
        (0.065,0.007,.painted,foot), (0.079,0.020,.painted,cream),
        (0.084,0.053,.painted,cream), (0.084,0.059,.painted,glaze),
        (0.085,0.108,.painted,cream), (0.085,0.113,.painted,glaze),
        (0.084,0.121,.painted,cream), (0.080,0.142,.painted,glaze),
        (0.061,0.159,.painted,glaze), (0.061,0.166,.painted,foot),
        (0.068,0.168,.painted,glaze), (0.067,0.177,.painted,glaze),
        (0.019,0.190,.painted,glaze), (0.014,0.204,.metal,gold),
        (0,0.206,.metal,gold)
      ], scale:scale)
    }
    for z: Float in [3.89,4.02,5.097,5.228,7.22,7.36] {
      serviceVessel([21.596,1.4635,z], sides:10, start:0.031, rings:[
        (0.034,0.008,.metal,patina), (0.043,0.110,.metal,steel),
        (0.047,0.114,.metal,steel), (0.042,0.117,.metal,steel),
        (0.031,0.009,.metal,steel*0.27), (0,0.009,.metal,foot)
      ])
    }
  }

  /// Smooth around each circumference, crisp across changes of profile.
  /// A zero final radius ends in a triangle fan with no degenerate triangles.
  private mutating func serviceVessel(
    _ base: V3, sides: Int, start: Float, rings: [(Float,Float,Finish,V3)], scale: Float = 1
  ) {
    let spokes: [V3] = (0..<sides).map {
      let angle = Float($0) * 2 * .pi / Float(sides)
      return [cos(angle),0,sin(angle)]
    }
    var r = start, y: Float = 0
    for (next,height,finish,tint) in rings {
      let slope = simd_normalize(SIMD2(height-y,r-next))
      func vertex(_ index: Int, _ radius: Float, _ h: Float) -> QuarterVertex {
        let axis = spokes[index % sides]
        let point = base + scale*(axis*radius+V3(0,h,0))
        let normal = radius == 0 ? V3(0,1,0) : axis*slope.x + V3(0,slope.y,0)
        return QuarterVertex(point,normal,[Float(index)/Float(sides),h],tint)
      }
      for i in 0..<sides {
        let a = vertex(i,r,y), b = vertex(i,next,height), c = vertex(i+1,r,y)
        batches[finish,default:[]].append(contentsOf:[a,b,c])
        if next > 0 {
          batches[finish,default:[]].append(contentsOf:[b,vertex(i+1,next,height),c])
        }
      }
      r = next
      y = height
    }
  }
}
