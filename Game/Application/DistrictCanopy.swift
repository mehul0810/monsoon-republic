import simd

enum DistrictPlanting {
  static let rainTrees = [V3(-10.8,4.7,-5), V3(10.6,5.4,-7.6),
                         V3(-10.1,5.3,-40), V3(10.4,5.7,-56),
                         V3(-10.1,5.0,-103), V3(10.3,5.2,-90)]
  static let palms = [V3(-10.5,7.8,-21), V3(10.0,7.3,-24),
                    V3(10.5,7.9,-39), V3(-11.3,8.6,-53),
                    V3(10.0,7.4,-73), V3(-10.5,8.2,-89)]
  static let pots = [Float(0.65),1.30,4.12,9.44,10.23]

  static func blocked(_ center: SIMD2<Float>, half: SIMD2<Float>) -> Bool {
    func overlaps(_ x: Float, _ z: Float, _ radius: Float) -> Bool {
      let gap = simd_max(abs(center-SIMD2(x,z))-half,.zero)
      return simd_length_squared(gap) < radius*radius
    }
    return pots.contains { overlaps(9.095,$0,0.20) }
      || rainTrees.contains { overlaps($0.x,$0.z,0.48) }
      || palms.contains { overlaps($0.x,$0.z,0.46) }
  }
}

extension QuarterStreetscape {
  /// The open verges between the surveyed Varsha buildings. No random state,
  /// texture cards or second copy of the avenue layout are needed at runtime.
  mutating func districtCanopy() {
    let up = V3(0,1,0)
    let bark = V3(0.138,0.084,0.043)
    let jade = V3(0.055,0.148,0.034)
    let lime = V3(0.147,0.267,0.052)
    func radial(_ angle: Float) -> V3 { [cos(angle),0,sin(angle)] }

    // Tapered branch, stalk or pot section. Cap only the exposed soil.
    func stem(_ a: V3, _ b: V3, _ r: Float, _ s: Float, _ color: V3, sides: Int = 5,
              finish: Finish = .wood) {
      let axis = simd_normalize(b-a)
      let u = simd_normalize(simd_cross(axis, abs(axis.y) > 0.9 ? V3(1,0,0) : up))
      let v = simd_cross(axis,u)
      func offset(_ index: Int) -> V3 {
        let angle = Float(index % sides) * (2 * Float.pi / Float(sides))
        return u*cos(angle) + v*sin(angle)
      }
      let base = a.y == 0 ? V3(r,0,r) : V3(repeating:r)
      for j in 0..<sides {
        let p = offset(j), q = offset(j+1)
        quad(a+p*base,a+q*base,b+q*s,b+p*s,finish,color)
      }
    }
    // Fold a leaf down either side of the raised midrib. UV.y is also the
    // wind weight, keeping every leaf's root fixed to the branch.
    func leaf(_ root: V3, _ span: V3, _ width: Float, _ arch: Float, _ color: V3) {
      let across = simd_normalize(simd_cross(up,span)) * width
      let middle = root + span*0.47 + up*arch
      let ridge = middle + up*(width*0.28)
      let tip = root + span
      let aim = simd_normalize(simd_cross(span,across))
      let base = QuarterVertex(root,aim,[0.5,0],color*0.72)
      let vein = QuarterVertex(ridge,aim,[0.5,0.47],color)
      let end = QuarterVertex(tip,aim,[0.5,1],color*1.12)
      let tilt = across*(0.38/width)
      // Stagger shoulders and fold their edges a little below the stem;
      // each leaf catches two different lobes of sky instead of a flat facet.
      let bias = 0.55*sin(span.x*7+span.z*9)
      let l = middle - across*(1+0.12*bias) + span*(0.046*bias) - up*(width*0.18)
      let r = middle + across*(1-0.12*bias) - span*(0.046*bias) - up*(width*0.25)
      let left = QuarterVertex(l,simd_normalize(aim-tilt),[0,0.43],color*0.82)
      let right = QuarterVertex(r,simd_normalize(aim+tilt),[1,0.51],color*0.95)
      batches[.districtLeaf,default:[]] += [base,left,vein, vein,left,end, base,vein,right, vein,end,right]
    }

    // Rain trees spread their branches towards the light above the avenue.
    for (index,site) in DistrictPlanting.rainTrees.enumerated() {
      let inward: Float = site.x < 0 ? 1 : -1
      let foot = V3(site.x,0,site.z)
      let knee = foot + V3(inward*0.27,2.85,0.19)
      let fork = site + V3(inward*1.08,0,-0.20)
      stem(foot,knee,0.35,0.228,bark,sides:8)
      stem(knee,fork,0.235,0.148,bark*0.90,sides:8)
      for j in 0..<9 {
        let angle = Float(j)*2.40 + Float(index)*1.31
        let reach = radial(angle)
        let length: Float = 1.50 + 0.62*cos(angle*3)
        let branch = fork+reach*length+up*(1.06+0.66*sin(angle*2))
        stem(fork,branch,0.116,0.052,bark*0.88)
        for k in -1...1 {
          let twig = branch+radial(angle+Float(k)*1.15)*0.73+up*(k == 0 ? 0.69 : 0.22)
          stem(branch,twig,0.054,0.022,bark,sides:3)
          let sun = (twig.y-site.y)/3.1
          for i in 0..<14 {
            // A spray alternates foliage along its twig, not around one
            // point. The shaded inner leaves overlap the outer silhouette.
            let t = angle + Float(i)*2.39996 + Float(k)*0.62 + Float(index)*0.21
            let root = twig+(branch-twig)*(Float(i%5)*0.045)
            let vigor = 0.5+0.5*cos(t*3+Float(j))
            let span = radial(t)*(0.61+0.27*vigor) + up*(0.22*sin(t*5)-0.11)
            let amount = max(0,min(1,0.20+0.46*sun+0.13*cos(t)))
            let pigment = simd_mix(jade,lime,V3(repeating:amount))
            leaf(root,span,0.166+0.052*sin(t),0.135+0.058*vigor,pigment*(0.66+0.38*sun))
          }
        }
      }
    }

    // Bent coconut trunks with a crown of arching, pinnate fronds.
    for (i,top) in DistrictPlanting.palms.enumerated() {
      let sign: Float = top.x < 0 ? 1 : -1
      func trunk(_ t: Float) -> V3 {
        top * V3(1,t,1) + V3(sign*1.42*t*t,0,0.48*sin(t*3))
      }
      for j in 0..<10 {
        let t = Float(j)/10
        let radius: Float = 0.164-0.063*t
        stem(trunk(t),trunk(t+0.1),radius+0.009,radius-0.006,bark*(j%2 == 0 ? 1.58 : 1.24),sides:7)
      }
      for j in 0..<12 {
        let direction = radial(Float(j)*2.39996+Float(i))
        let side = simd_cross(up,direction)
        let age = Float(j)/11
        let young = 1-simd_smoothstep(0,0.38,age), old = simd_smoothstep(0.64,1,age)
        let reach = 3.15-1.24*young-0.48*old+0.11*sin(Float(j+i))
        let end = 1.21*young-1.16*old
        let arch = 0.73-0.30*young
        func rib(_ t: Float) -> V3 {
          trunk(1) + direction*(reach*t) + up*(end*t+4*arch*t*(1-t))
               + side*(0.21*sin(Float(j)+Float(i))*t*t)
        }
        // Finer, tapered leaflets on a shared curved spine. Their smaller
        // spacing avoids the broad sawtooth outline of the previous frond.
        for k in 0..<12 {
          let t = Float(k)/12
          let a = rib(t), b = rib(Float(k+1)/12)
          let w = side*(0.040-0.026*t)
          quad(a-w,b-w,b+w,a+w,.wood,[0.225,0.223,0.057])
          for hand: Float in [-1,1] {
            let fan = sin(Float.pi*(Float(k)+0.5)/12)
            let grain = 0.5+0.5*sin(Float(i*7+j*5+k)*1.79+hand)
            let span = 0.06+fan*(0.51+0.08*grain)*(1-0.36*young)
            let tail = (a+b)*0.5 + direction*(0.18+0.24*fan)
                     + side*(hand*span) - up*(span*(0.39+0.46*old+0.16*grain))
            let n = simd_normalize(up + direction*(t-0.42) + side*(hand*0.55))
            var tint = jade*(0.86+0.23*grain)+lime*(0.17+0.13*young)
            tint += V3(0.049,0.024,-0.006)*(old*grain*t)
            let root = QuarterVertex(a,n,[0.5,t],tint*0.78)
            let edge = QuarterVertex(a+(b-a)*0.88,n,[0.5,t+0.073],tint)
            let tip = QuarterVertex(tail,n,[hand>0 ? 1 : 0,min(1,t+0.08)],tint*1.07)
            batches[.districtLeaf,default:[]] += hand > 0 ? [root,edge,tip] : [edge,root,tip]
          }
        }
      }
    }

    // Group terracotta pots under the display bays, away from the doorway.
    for (index,z) in DistrictPlanting.pots.enumerated() {
      let foot = V3(9.095,0.345,z)
      let soil = foot+up*(index%2 == 0 ? 0.415 : 0.318)
      let clay = V3(0.40,0.115,0.053)
      stem(foot,soil,0.126,0.183,clay,sides:12,finish:.painted)
      stem(soil-up*0.064,soil,0.195,0.195,clay*1.21,sides:12,finish:.painted)
      stem(soil-up*0.104,soil-up*0.087,0.181,0.181,[0.75,0.52,0.21],sides:12,finish:.painted)
      for j in 0..<12 {
        let a = Float(j)*Float.pi/6
        let earth = V3(0.051,0.027,0.016)
        for p in [soil,soil+radial(a+Float.pi/6)*0.195,soil+radial(a)*0.195] {
          batches[.wood,default:[]].append(QuarterVertex(p,up,[p.x,p.z],earth))
        }
      }
      for j in 0..<25 {
        let t = Float(j)*2.4+Float(index)
        let reach = Float(j)/25
        let outward = radial(t)*V3(0.57,1,1)
        let blade = outward*(0.18+0.20*reach) + up*(0.63-0.54*reach)
        leaf(soil+outward*0.045,blade,0.048,0.106,simd_mix(jade,lime,V3(repeating:reach*0.64)))
      }
    }
  }
}
