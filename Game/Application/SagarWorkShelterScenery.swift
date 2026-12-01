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
    for post in SagarWorkShelter.posts {
      let p = (post.lower+post.upper)/2
      let base = RegionalAtlas.surface(p)
      let t = (p.x-roof.lower.x)/(roof.upper.x-roof.lower.x)
      let top = low+(high-low)*t
      box([p.x,(base+top)/2,p.y],[0.2,top-base,0.2],.metal,iron)
      box([p.x,base+0.05,p.y],[0.2,0.10,0.2],.metal,[0.32,0.31,0.26])
    }

    // Wooden windbreak stays within its collision footprint.
    let windbreak = SagarWorkShelter.windbreak
    let center = (windbreak.lower+windbreak.upper)/2
    let span = windbreak.upper-windbreak.lower
    let base = min(RegionalAtlas.surface(windbreak.lower),
                   RegionalAtlas.surface(windbreak.upper))
    let top = max(RegionalAtlas.surface(windbreak.lower),
                  RegionalAtlas.surface(windbreak.upper))+1.20
    box([center.x,(base+top)/2,center.y],[span.x,top-base,span.y],.wood,[0.29,0.24,0.17])
    for row in 0..<5 {
      let y = base+0.14+Float(row)*0.23
      box([center.x,y,windbreak.lower.y+0.01],[span.x-0.02,0.035,0.02],
          .metal,[0.31,0.29,0.23])
    }
  }
}
