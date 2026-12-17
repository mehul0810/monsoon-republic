import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Low verge dressing on the outer shoulder of the service road.
  /// Each ten-metre span belongs to one terrain cell and one sector.
  mutating func marketVerge(_ sector: RegionalAtlas.Sector) {
    let origin = sector.lower, size = RegionalAtlas.sectorSize
    guard origin.y <= 306 && 306 < origin.y + size else { return }
    let up = V3(0,1,0)
    func ground(_ x: Float, _ z: Float, _ lift: Float) -> V3 {
      [x,RegionalAtlas.meshGround([x,z])+lift,z]
    }
    func strip(_ a: Float, _ b: Float, _ near: Float, _ far: Float,
               _ lift: Float, _ material: Finish, _ color: V3) {
      quad(ground(a,near,lift),ground(a,far,lift),ground(b,far,lift),ground(b,near,lift),
           material,color)
    }

    for cell in 0..<11 {
      let start = 1130 + Float(cell)*10
      guard start >= origin.x && start < origin.x + size else { continue }
      let end = min(start+10,1238)
      let phase = Float(cell)*2.39996
      let stone = V3(0.29,0.251,0.18)*(0.9+0.09*sin(phase))
      // A shallow cast channel, with flush slotted iron covers and paint
      // marks. These surfaces follow the ground and need no solid posts.
      strip(start+0.016,end-0.016,305.61,305.79,0.022,.cement,stone)
      strip(start,end,305.79,306.12,0.012,.metal,[0.035,0.041,0.038])
      strip(start+0.016,end-0.016,306.12,306.22,0.019,.cement,stone*0.77)
      let drain = start+3.8+0.87*sin(phase)
      for j in 0..<10 {
        let x = drain+Float(j)*0.088
        strip(x,x+0.058,305.77,306.14,0.031,.metal,[0.145,0.139,0.113])
      }
      for offset: Float in [-0.23,0.97] {
        strip(drain+offset,drain+offset+0.15,305.63,305.76,0.03,.painted,[0.77,0.51,0.12])
      }

      // The middle through street crosses the old linear verge. Preserve
      // its flush drain, but stop both planting rows before the paving.
      let plantingEnd = DenseCoast.enabled && start < 1200 ? min(end,1188) : end
      guard plantingEnd > start else { continue }
      // Arching sedges in staggered tufts. The root stays fixed in the soil,
      // while UV.y gives the shared leaf shader a continuous wind weight.
      for j in 0..<7 {
        let spin = phase + Float(j)*1.87
        let x = start + (Float(j)+0.5)*(plantingEnd-start)/7 + 0.085*sin(spin)
        let root = ground(x,306.79+0.17*cos(spin),-0.013)
        let scale = 0.87+0.25*sin(spin*1.7)
        for k in 0..<9 {
          let angle = spin + Float(k)*2.4
          let ray = V3(cos(angle),0,sin(angle))
          let across = simd_cross(up,ray)
          let reach = scale*(0.18+0.11*sin(angle*3))
          let height = scale*(0.34+0.12*cos(angle*2))
          let tint = V3(0.117,0.21,0.036)*(0.79+0.26*cos(angle))
          let waist = root + ray*(reach*0.36) + up*(height*0.76)
          let n = simd_normalize(up*reach-ray*height)
          let a = QuarterVertex(root,n,[0.5,0],tint*0.48)
          let b = QuarterVertex(waist-across*0.021,n,[0,0.54],tint)
          let c = QuarterVertex(waist+across*0.021,n,[1,0.54],tint)
          let d = QuarterVertex(root+ray*reach+up*height,n,[0.5,1],tint+V3(0.12,0.09,0.015))
          batches[.districtLeaf,default:[]] += [a,b,c, b,d,c]
        }
      }

      // Broad folded leaves with pale ribs and fresh lime-coloured centres.
      for offset: Float in [1.75,6.61] {
        let spin = phase+offset
        let root = ground(start+offset+0.38*cos(spin),307.88+0.34*sin(spin),-0.018)
        for k in 0..<8 {
          let t = Float(k)/7, angle = spin+Float(k)*2.4
          let ray = V3(cos(angle),0,sin(angle))
          let across = simd_cross(up,ray)
          let reach = 0.62-0.4*t
          let height = 0.32+0.48*t+0.09*cos(spin)
          let middle = root + ray*(reach*0.51) + up*(height*0.56+0.17)
          let n = simd_normalize(up*reach-ray*height)
          let tint = V3(0.026,0.126,0.042)+V3(0.115,0.126,0.006)*t
          func edge(_ sign: Float) -> QuarterVertex {
            let p = middle+across*(sign*(0.15-0.08*t))
            return QuarterVertex(p,simd_normalize(n+across*(sign*0.29)),[0.5+sign*0.5,0.55],tint)
          }
          let base = QuarterVertex(root,n,[0.5,0],tint*0.48)
          let rib = QuarterVertex(middle+up*0.041,n,[0.5,0.55],tint*1.36)
          let tip = QuarterVertex(root+ray*reach+up*height,n,[0.5,1],tint*1.13)
          let a = edge(-1), b = edge(1)
          batches[.districtLeaf,default:[]] += [
            base,a,rib, base,rib,b, a,tip,rib, rib,tip,b
          ]
        }
      }
    }
  }
}
