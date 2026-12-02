import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Render-only surroundings extend the sightline beyond the fenced property.
  /// All solid planting within the playable plot uses its existing planter footprints.
  mutating func bungalowFrontage() {
    func face(_ center: V3,_ width: Float,_ height: Float,_ finish: Finish,_ color: V3) {
      let right=V3(width/2,0,0),up=V3(0,height/2,0)
      quad(center-right-up,center+right-up,center+right+up,center-right+up,finish,color)
    }
    func inlay(_ center: V3,_ width: Float,_ depth: Float,_ finish: Finish,_ color: V3) {
      let right=V3(width/2,0,0),along=V3(0,0,depth/2)
      quad(center-right-along,center-right+along,center+right+along,center+right-along,finish,color)
    }
    let curb = V3(0.41,0.40,0.36), stone = V3(0.63,0.59,0.48)
    inlay([50,-0.09,0],325,290,.bungalowLawn,[0.76,0.85,0.74])
    inlay([50,0.0495,-20.0],238,4.5,.asphalt,[0.17,0.17,0.165])
    for z: Float in [-17.7,-22.3] {
      box([50,0.04,z],[238,0.052,0.31],.cement,curb)
    }
    // A strip drain and contrasting threshold meet the garden path at grade.
    inlay([50,0.0665,-16.97],235,1.28,.gardenPaving,[0.47,0.45,0.41])
    inlay([50,0.0735,-23.14],235,1.52,.gardenPaving,curb)
    box([50,0.050,-12.88],[2.2,0.06,9.76],.gardenPaving,stone)
    for x: Float in [48.85,51.15] {
      box([x,0.044,-12.35],[0.095,0.054,9.18],.cement,[0.43,0.41,0.34])
    }
    inlay([50,0.085,-16.22],2.17,0.092,.metal,[0.15,0.155,0.14])
    for index in 0..<12 {
      inlay([49.02+Float(index)*0.18,0.088,-16.22],0.018,0.072,.painted,curb)
    }
    for x in stride(from: Float(-62), through: 161, by: 7) {
      inlay([x,0.058,-20.1],2.3,0.085,.marking,[0.59,0.57,0.43])
    }

    // Distinct borders, pitched roofs, windows in deep reveals and balcony rails
    // sit behind the verge. Their walls stay outside the walking bounds.
    for (i,x): (Int,Float) in [4,23,45,67,90].enumerated() {
      let z = Float(-35 - (i*3)%7), width = Float(10+(i*3)%6)
      let height: Float = i.isMultiple(of:2) ? 5.85 : 3.20
      let wallColor = [V3(0.56,0.50,0.40),V3(0.46,0.51,0.46),V3(0.66,0.63,0.54)][i%3]
      let dark = V3(0.16,0.19,0.17)
      box([x,height/2,z],[width,height,7.4],.plaster,wallColor)
      let front=z+3.7
      for level in 0..<(height>4 ? 2 : 1) {
        let y=1.5+Float(level)*2.65
        for bay in 0..<3 {
          let wx=x+Float(bay-1)*width*0.3
          face([wx,y,front+0.035],2.03,1.37,.wood,dark)
          face([wx,y,front+0.046],1.85,1.22,.window,[0.18,0.26,0.265])
          face([wx,y,front+0.055],0.052,1.22,.wood,dark)
          if (i+level+bay).isMultiple(of:2) {
            face([wx,y+0.12,front+0.058],1.85,0.045,.wood,dark)
          }
          box([wx,y-0.72,front+0.11],[2.22,0.085,0.24],.cement,curb)
        }
      }
      // Recessed entry, projecting porch roof and narrow posts give each
      // facade a readable entrance and cast a deeper shadow than a flat wall.
      face([x,1.04,front+0.06],1.04,2.08,.wood,V3(0.18,0.16,0.13))
      box([x,2.30,front+0.72],[2.05,0.12,1.55],.wood,dark)
      for side: Float in [-1,1] {
        box([x+side*0.92,1.14,front+1.38],[0.09,2.28,0.09],.wood,dark)
      }
      let over=width*0.5+0.39, roofColor=V3(0.26,0.20,0.15)
      quad([x-over,height,z+4.14],[x+over,height,z+4.14],[x+over,height+1.22,z],[x-over,height+1.22,z],.wood,roofColor)
      quad([x-over,height+1.22,z],[x+over,height+1.22,z],[x+over,height,z-4.14],[x-over,height,z-4.14],.wood,roofColor)
      box([x,height-0.03,z+4.13],[width+0.82,0.15,0.13],.metal,dark)
      for side: Float in [-1,1] {
        box([x+side*(width*0.31),0.55,-26],[width*0.48,1.24,0.26],.plaster,wallColor*0.78)
        box([x+side*(width*0.31),1.19,-26],[width*0.49,0.08,0.34],.cement,stone)
      }
      inlay([x,0.036,-28.6],1.75,8.4,.gardenPaving,curb)
    }

    for (i,bed) in KavyaBungalow.planters.enumerated() {
      let c=(bed.lower+bed.upper)*0.5
      box([c.x,0.14,c.y],[0.68,0.23,0.68],.gardenPaving,stone*0.72)
      inlay([c.x,0.264,c.y],0.60,0.60,.painted,[0.095,0.067,0.038])
      _ = i
    }
    // The boundary sits beyond the playable footprint, leaving the pool and
    // both side routes clear. A cap and evenly spaced piers break up the wall.
    box([50,0.72,21.18],[30.5,1.44,0.18],.plaster,[0.52,0.51,0.46])
    box([50,1.47,21.18],[30.55,0.08,0.25],.cement,[0.40,0.39,0.35])
    for x: Float in [36,41,46,51,56,61,64] {
      box([x,0.76,21.18],[0.27,1.52,0.28],.cement,[0.46,0.45,0.41])
    }
  }

  static var bungalowTrees: [(base: V3, height: Float, rotation: Float)] {
    let planters = KavyaBungalow.planters.enumerated().map { i, bed in
      let c=(bed.lower+bed.upper)*0.5
      return (base: V3(c.x,0.26,c.y), height: i%3 == 0 ? Float(3.26) : 1.33+Float(i%2)*0.23,
              rotation: Float(i)*2.399)
    }
    let woods: [SIMD2<Float>] = [[34,-28],[56,-28],[29,20],[61,29]]
    return planters + woods.enumerated().map { i,p in
      (base:V3(p.x,-0.08,p.y),height:5.8+Float(i*7%9)*0.41,rotation:Float(i)*1.7)
    }
  }
}
