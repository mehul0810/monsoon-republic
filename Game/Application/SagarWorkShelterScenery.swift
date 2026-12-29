import AegisCore
import MonsoonWorld
import simd

enum SagarWorkShelterView {
  static let cameraOccluders: CameraOccluders = {
    let roof = SagarWorkShelter.roof
    let origin = SIMD3<Float>(roof.lower.x,SagarWorkShelter.lowRoof,roof.lower.y)
    let upper = SIMD3<Float>(roof.upper.x-roof.lower.x,
      SagarWorkShelter.highRoof-SagarWorkShelter.lowRoof+0.10,roof.upper.y-roof.lower.y)
    guard let volume = CameraOccluders.Volume(lower:[0,-0.10,0],upper:upper),
          let result = CameraOccluders([volume],origin:origin) else {
      preconditionFailure("Invalid Sagar work shelter roof")
    }
    return result
  }()
}

extension QuarterStreetscape {
  mutating func sagarGutter() {
    let roof = SagarWorkShelter.roof, low = SagarWorkShelter.lowRoof
    let width = roof.upper.y-roof.lower.y
    let iron: V3 = [0.24,0.29,0.27]
    // Open zinc gutter along the low eave. Keep the folded lips, end
    // caps and hangers inside the existing roof camera envelope.
    let gutterX = roof.lower.x+0.081
    let gutterZ = SagarWorkShelter.center.y
    let zincEdge = V3(0.42,0.45,0.41)
    box([gutterX,low-0.077,gutterZ],[0.154,0.012,width-0.016],.metal,iron*0.65)
    for side: Float in [-1,1] {
      box([gutterX+side*0.071,low-0.036,gutterZ],[0.012,0.075,width-0.016],.metal,zincEdge)
      box([gutterX,low-0.036,gutterZ+side*(width/2-0.014)],[0.132,0.075,0.012],.metal,iron)
    }
    for i in 0..<7 {
      let z = roof.lower.y+(Float(i)+0.5)*width/7
      box([gutterX+0.035,low-0.091,z],[0.213,0.016,0.035],.metal,iron*0.56)
      box([gutterX+0.13,low-0.076,z],[0.022,0.024,0.035],.metal,iron)
    }
  }

  mutating func sagarWorkShelter() {
    let roof = SagarWorkShelter.roof
    let low = SagarWorkShelter.lowRoof, high = SagarWorkShelter.highRoof
    let iron: V3 = [0.24,0.29,0.27], roofColor: V3 = [0.36,0.40,0.35]
    let a = V3(roof.lower.x,low,roof.lower.y)
    let b = V3(roof.lower.x,low,roof.upper.y)
    let c = V3(roof.upper.x,high,roof.upper.y)
    let d = V3(roof.upper.x,high,roof.lower.y)
    quad(a,b,c,d,.metal,roofColor)
    quad(b-[0,0.04,0],a-[0,0.04,0],d-[0,0.04,0],c-[0,0.04,0],.metal,roofColor*0.78)

    // Seams, eaves, and roof beams stay at the same slope as the cover.
    let width = roof.upper.y-roof.lower.y
    for i in 0...7 {
      let z = roof.lower.y+Float(i)*width/7
      let left = V3(roof.lower.x,low+0.008,z), right = V3(roof.upper.x,high+0.008,z)
      let direction = simd_normalize(right-left)
      let cross = V3(-direction.y,direction.x,0)*0.018
      quad(left-cross,left+cross,right+cross,right-cross,.metal,[0.27,0.31,0.29])
    }
    for z in [roof.lower.y,roof.upper.y] {
      let left = V3(roof.lower.x,low-0.05,z), right = V3(roof.upper.x,high-0.05,z)
      let cross = V3(0,0,0.035)
      quad(left-cross,left+cross,right+cross,right-cross,.metal,iron)
    }
    sagarGutter()
    for post in SagarWorkShelter.posts {
      let p = (post.lower+post.upper)/2
      let base = RegionalAtlas.surface(p)
      let t = (p.x-roof.lower.x)/(roof.upper.x-roof.lower.x)
      let top = low+(high-low)*t
      let sleeve = base+0.26
      box([p.x,(sleeve+top)/2,p.y],[0.174,top-sleeve,0.174],.metal,iron)
      box([p.x,base+0.13,p.y],[0.2,0.26,0.2],.metal,[0.16,0.13,0.10])
      for h: Float in [0.81,1.02] {
        box([p.x,base+h,p.y],[0.183,0.104,0.183],.painted,[0.68,0.39,0.067])
      }
    }

    // Wooden windbreak stays within its collision footprint.
    let windbreak = SagarWorkShelter.windbreak
    let center = (windbreak.lower+windbreak.upper)/2
    let span = windbreak.upper-windbreak.lower
    let base = min(RegionalAtlas.surface(windbreak.lower),
                   RegionalAtlas.surface(windbreak.upper))
    let top = max(RegionalAtlas.surface(windbreak.lower),
                  RegionalAtlas.surface(windbreak.upper))+1.20
    // Inset the boards so the straps and bolt heads stay inside the blocker.
    let plank = (top-base)/6
    let zinc = V3(0.37,0.39,0.35)
    for row in 0..<6 {
      let y = base+(Float(row)+0.5)*plank
      let tint: Float = [0.83,1.04,0.94,1.12,0.90,1.02][row]
      box([center.x,y,center.y],[span.x,plank-0.008,span.y-0.054],
          .wood,V3(0.29,0.21,0.135)*tint)
    }
    for i in 0...3 {
      let x = center.x+(Float(i)/3-0.5)*(span.x-0.68)
      for side: Float in [-1,1] {
        let face = center.y+side*span.y*0.5
        box([x,(top+base)/2,face-side*0.017],[0.082,top-base,0.021],.metal,iron*0.69)
        for row in [0,2,5] {
          box([x,base+(Float(row)+0.5)*plank,face-side*0.004],[0.029,0.029,0.008],.metal,zinc)
        }
      }
    }
    // Purlins fit inside the existing roof camera volume.
    for i in 0...4 {
      let t = 0.035+Float(i)*0.2325
      let x = roof.lower.x+(roof.upper.x-roof.lower.x)*t
      let y = low+(high-low)*t
      box([x,y-0.069,SagarWorkShelter.center.y],[0.064,0.058,width-0.04],.metal,iron*0.68)
    }
  }
}
