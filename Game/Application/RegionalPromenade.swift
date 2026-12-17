import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// The market's outer verge. Root ownership follows the same half-open
  /// sector rule as the regular groves. No duplicated trees at the seam.
  mutating func regionalPromenade(_ sector: RegionalAtlas.Sector) {
    guard RegionalAtlas.landscape, sector.z == 16, sector.x == 20 || sector.x == 21 else { return }
    let roots = RegionalAtlas.promenadePalms + DenseCoast.shade
    for (index,foot) in roots.enumerated() {
      let p = (foot.lower+foot.upper)*0.5
      guard p.x >= sector.lower.x, p.x < sector.lower.x+RegionalAtlas.sectorSize else { continue }
      coconutPalm(at:[p.x,RegionalAtlas.meshGround(p),p.y],index:index)
    }
  }

  private mutating func coconutPalm(at soil: V3, index: Int) {
    let up = V3(0,1,0)
    let angle = Float(index)*2.39996
    let height = 8.8+Float((index*5+3)%8)*0.69
    func axis(_ a: Float) -> V3 { [cos(a),0,sin(a)] }
    let bend = axis(angle)*(0.48+0.36*sin(angle+0.37))
    let levels: [Float] = [-0.35,0.32,2.24,height*0.51,height*0.77,height-0.53,height]
    let radii: [Float] = [0.396,0.314,0.217,0.196,0.177,0.215,0.356]
    func center(_ y: Float) -> V3 {
      let t = max(0,y/height)
      return soil + up*y + bend*(t*t)
    }
    for j in 1..<levels.count {
      let base = center(levels[j-1]), cap = center(levels[j])
      for k in 0..<6 {
        let a = axis(angle+Float(k)*(.pi/3)), b = axis(angle+Float((k+1)%6)*(.pi/3))
        let bark = j == 6 ? V3(0.141,0.145,0.042) : V3(0.243,0.162,0.099)
        quad(base+a*radii[j-1],cap+a*radii[j],cap+b*radii[j],base+b*radii[j-1],
             .wood,bark*(0.74+0.085*Float((j+2*k)%5)))
      }
    }

    let crown = center(height)
    // A short bunch below the leaf bases. Two tapered halves per fruit.
    for j in 0..<3 {
      let c = crown+axis(angle+Float(j)*2.094395)*0.308-up*0.284
      for k in 0..<3 {
        let a = axis(Float(k)*2.094395), b = axis(Float((k+1)%3)*2.094395)
        let top = QuarterVertex(c+up*0.24,up,[0.5,1],[0.313,0.286,0.068])
        let bottom = QuarterVertex(c-up*0.24,-up,[0.5,0],[0.084,0.065,0.023])
        let l = QuarterVertex(c+a*0.2,a,[0,0.5],[0.19,0.176,0.046])
        let r = QuarterVertex(c+b*0.2,b,[1,0.5],[0.22,0.19,0.037])
        batches[.painted,default:[]] += [top,r,l,bottom,l,r]
      }
    }
    // Lower spent fronds droop below a younger upright fan. Split leaflet
    // edges trail behind the central rib. UV.y drives the shared wind path.
    for j in 0..<15 {
      let phase = angle + Float(j)*2.39996
      let dir = axis(phase), across = simd_cross(dir,up)
      let maturity = Float(j)/14
      let reach = 4.06-1.56*maturity*maturity+0.27*cos(phase)
      let rise = 1.87+3.51*maturity, droop = 4.06-1.09*maturity
      let tint = V3(0.063,0.131,0.032) + V3(0.043,0.083,0.011)*maturity
      func leaf(_ t: Float, _ side: Float) -> QuarterVertex {
        let width = 0.059+0.59*sin(.pi*t)
        let wing = across*(side*width) + dir*(abs(side)*width*0.59)
        let y = t*(rise-t*droop)-abs(side)*0.67*width
        let point = crown + dir*(t*reach) + up*y + wing
        let slope = (rise-2*t*droop)/reach
        let normal = simd_normalize(up-dir*slope+across*(side*0.65))
        let gain = (1.18-0.34*abs(side))*(0.85+0.13*cos(phase)+0.24*t)
        return QuarterVertex(point,normal,[0.5+0.49*side,t],tint*gain)
      }
      for k in 0..<3 {
        let a = Float(k)/3, b = Float(k+1)/3
        let first = leaf(a,0), last = leaf(b,0)
        for side: Float in [-1,1] {
          let l = leaf(a+0.037,side), r = leaf(b-0.024,side)
          batches[.districtLeaf,default:[]] += side > 0
            ? [first,l,r,first,r,last] : [first,r,l,first,last,r]
        }
      }
    }
  }
}
