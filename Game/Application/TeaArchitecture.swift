import AegisCore
import simd

extension QuarterStreetscape {
  /// Original joinery for the Varsha tea room. Keep the existing solid shell
  /// behind the closed shutters so the daylight apertures stay unchanged.
  mutating func teaArchitecture(_ room: StreetInterior) {
    let inset = StreetInterior.wallThickness
    let near = room.bounds.lower.x + inset
    let back = room.bounds.upper.x - inset
    let left = room.bounds.lower.y + inset
    let right = room.bounds.upper.y - inset
    let width = right - left
    let mid = (left + right) / 2
    let teak = V3(0.244, 0.107, 0.046)
    let dark = V3(0.066, 0.031, 0.016)
    let teal = V3(0.044, 0.196, 0.165)
    let brass = V3(0.66, 0.389, 0.133)
    let iron = V3(0.049, 0.052, 0.043)

    // Recessed beam bays. The central lamp drops between the third and
    // fourth beams, clear of both the beam feet and the brass straps.
    let beams: [Float] = [10.12,12.36,14.64,17.06,19.34,21.48]
    for x in beams {
      box([x,3.311,mid],[0.139,0.18,width],.wood,dark)
      box([x,3.203,mid],[0.188,0.038,width],.wood,teak)
      for z in [left+0.47,right-0.47] {
        box([x,3.289,z],[0.196,0.221,0.058],.metal,iron)
        box([x,3.174,z],[0.055,0.012,0.044],.metal,brass)
      }
    }
    for side: Float in [1,-1] {
      let wall = side > 0 ? left : right
      let cx = (near + back) / 2
      let length = back - near
      box([cx,3.105,wall+side*0.022],[length,0.174,0.044],.wood,dark)
      box([cx,3.016,wall+side*0.033],[length,0.036,0.066],.wood,teak)
      box([cx,2.983,wall+side*0.013],[length,0.025,0.026],.metal,brass)
      box([cx,1.128,wall+side*0.011],[length,0.066,0.022],.wood,teak)
      box([cx,1.128,wall+side*0.023],[length,0.009,0.002],.metal,brass)
      for x in beams {
        // The enamel menu spans two bays. Only the corbel fits above it.
        if side > 0 || x < 13 || x > 16.1 {
          box([x,2.084,wall+side*0.011],[0.117,1.845,0.022],.wood,teak)
          box([x,1.222,wall+side*0.017],[0.147,0.114,0.015],.metal,iron)
        }
        box([x,2.924,wall+side*0.047],[0.192,0.147,0.094],.wood,dark)
        box([x,2.837,wall+side*0.031],[0.157,0.03,0.062],.wood,teak)
      }
      let shutters: [Float] = side > 0 ? [11.27,15.9,20.4] : [11.27,18.2,20.4]
      for x in shutters { teaShutters(x:x, wall:wall, side:side) }
    }

    // Raised mouldings around the existing enamel menu. Keep the text inset clear.
    for y: Float in [1.57,2.72] {
      box([14.55,y,right-0.017],[3.18,0.067,0.016],.wood,teak)
      box([14.55,y,right-0.026],[3.16,0.009,0.002],.metal,brass)
    }
    for x: Float in [13,16.1] {
      box([x,2.145,right-0.018],[0.067,1.08,0.014],.wood,teak)
    }
    teaPrint(x:18.2, wall:left)
    teaPrint(x:13.5, wall:left)

    // Stepped teak reveal and fluted brass edging. The jambs sit entirely on
    // the masonry side of each edge. Nothing crosses the traversable opening.
    let front = room.bounds.lower.x
    let top = VarshaTeaApertures.doorwayTop
    for sign: Float in [-1,1] {
      let edge = sign < 0 ? room.doorway.lower.y : room.doorway.upper.y
      let z = edge + sign*0.154
      box([front-0.028,1.45,z],[0.064,2.82,0.30],.wood,dark)
      box([front-0.069,1.60,z],[0.022,1.96,0.256],.painted,teal)
      for offset: Float in [-0.119,0.119] {
        box([front-0.082,1.60,z+offset],[0.017,1.96,0.024],.wood,teak)
      }
      for j in -3...3 {
        let flute = z + Float(j)*0.028
        box([front-0.082,1.60,flute],[0.008,1.867,0.012],.painted,teal*1.65)
      }
      for y: Float in [0.33,2.714] {
        box([front-0.067,y,z],[0.076,0.26,0.298],.wood,teak)
        box([front-0.106,y,z],[0.004,0.184,0.226],.wood,dark)
        for dz: Float in [-0.083,0.083] {
          box([front-0.111,y,z+dz],[0.01,0.025,0.025],.metal,brass)
        }
      }
      for y: Float in [0.60,2.57] {
        box([front-0.076,y,z],[0.045,0.043,0.302],.metal,brass)
      }
    }
    let span = room.doorway.upper.y - room.doorway.lower.y
    let center = room.doorway.lower.y + span/2
    box([front-0.045,top+0.082,center],[0.11,0.156,span+0.62],.wood,teak)
    box([front-0.106,top+0.046,center],[0.012,0.016,span+0.61],.metal,brass)
  }

  private mutating func teaShutters(x: Float, wall: Float, side: Float) {
    let teal = V3(0.043,0.209,0.184)
    let teak = V3(0.205,0.085,0.036)
    let brass = V3(0.53,0.30,0.074)
    box([x,2.08,wall+side*0.003],[1.43,1.33,0.006],.painted,[0.01,0.025,0.02])
    for off: Float in [-0.703,0,0.703] {
      box([x+off,2.08,wall+side*0.012],[0.067,1.37,0.024],.wood,teak)
    }
    for y: Float in [1.412,2.748] {
      box([x,y,wall+side*0.012],[1.53,0.078,0.025],.wood,teak)
    }
    for h: Float in [-1,1] {
      let center = x + h * 0.3515
      for end: Float in [-1,1] {
        box([center+end*0.29,2.08,wall+side*0.013],[0.05,1.255,0.019],.painted,teal)
      }
      for row in 0..<14 {
        let y = 1.463 + 0.089 * Float(row)
        let shade = 0.84 + Float((row*7)%5)*0.069
        let a = V3(center-side*0.266,y,wall+side*0.021)
        let b = V3(center+side*0.266,y,wall+side*0.021)
        let lip = V3(0,0.011,0), rise = V3(0,0.086,-side*0.014)
        quad(a,b,b+lip,a+lip,.painted,teal*0.51)
        quad(a+lip,b+lip,b+rise,a+rise,.painted,teal*shade)
      }
      for y: Float in [1.58,2.60] {
        box([center+h*0.285,y,wall+side*0.023],[0.117,0.047,0.004],.metal,brass)
      }
    }
  }

  /// Framed landscape prints with offset ridgelines and terraced tea fields.
  /// The pigment layers stand just proud of the panel, within 24 mm of plaster.
  private mutating func teaPrint(x: Float, wall: Float) {
    let ochre = V3(0.86,0.56,0.272)
    let walnut = V3(0.114,0.046,0.022)
    box([x,2.06,wall+0.006],[1.674,1.071,0.011],.painted,ochre)
    for y: Float in [1.525,2.595] {
      box([x,y,wall+0.012],[1.755,0.069,0.024],.wood,walnut)
    }
    for offset: Float in [-0.837,0.837] {
      box([x+offset,2.06,wall+0.012],[0.068,1.004,0.024],.wood,walnut)
    }
    for i in 0..<16 {
      func sun(_ j: Int) -> V3 {
        let angle = Float(j)*Float.pi/16
        return [x+0.31+0.167*cos(angle),2.197+max(0.001,0.167*sin(angle)),wall+0.013]
      }
      let a = sun(i), b = sun(i+1)
      quad(a,b,[b.x,4.394-b.y,b.z],[a.x,4.394-a.y,a.z],.painted,[0.96,0.85,0.59])
    }
    for (layer, pigment) in [
      V3(0.58,0.301,0.164),V3(0.243,0.286,0.184),
      V3(0.09,0.214,0.165),V3(0.032,0.109,0.089)
    ].enumerated() {
      let z = wall+0.015+Float(layer)*0.002
      func ridge(_ j: Int) -> V3 {
        let t = Float(j)/28
        let wave = Float(layer)*1.84 + x
        let crest = 0.102*sin(t*6+wave) + 0.048*sin(t*12-wave) + 0.008*cos(t*89)
        return [x-0.8+1.6*t,2.195-Float(layer)*0.136+crest,z]
      }
      for i in 0..<28 {
        let a = ridge(i), b = ridge(i+1)
        quad([a.x,1.559,z],[b.x,1.559,z],b,a,.painted,pigment)
      }
    }
  }
}
