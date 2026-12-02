import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Two low beds flank the entrance. Leaves and fittings sit within the
  /// same borders that stop the character and the follow camera.
  mutating func entryGardenBeds() {
    for (i, bed) in KavyaBungalow.approachBeds.enumerated() {
      let center=(bed.lower+bed.upper)*0.5, span=bed.upper-bed.lower
      let basalt=V3(0.25,0.25,0.22), mulch=V3(0.14,0.095,0.057)
      box([center.x,0.085,center.y],[span.x,0.12,span.y],.gardenPaving,basalt)
      quad([bed.lower.x+0.045,0.146,bed.lower.y+0.045],[bed.lower.x+0.045,0.146,bed.upper.y-0.045],
           [bed.upper.x-0.045,0.146,bed.upper.y-0.045],[bed.upper.x-0.045,0.146,bed.lower.y+0.045],.painted,mulch)
      // Sculptural rosettes with ridged, arching leaves. Bronze strands
      // pick up the warm light between larger green leaves.
      for clump in 0..<4 {
        let x=bed.lower.x+0.39+0.54*Float(clump)
        let z=center.y+0.11*sin(Float(i+clump)*3.76)
        for j in 0..<8 {
          let turn=Float(j)*2.399+Float(i*3+clump)
          let dir=V3(cos(turn),0,sin(turn)), side=V3(-dir.z,0,dir.x)
          let size=0.40+0.115*sin(Float(clump*17+j*3))
          let start=V3(x,0.147,z)
          let arch=start+size*(dir*0.28+V3(0,0.78,0))
          let tip=start+size*(dir*0.90+V3(0,0.59,0))
          let ridge=arch+V3(0,0.031,0)
          let pigment=j%5 == 0 ? V3(0.30,0.27,0.095) : V3(0.11,0.23,0.115)
          for sign: Float in [-1,1] {
            let wing=arch+side*sign*(0.04+0.01*sin(turn))
            let normal=simd_normalize(simd_cross(wing-start,ridge-start))*sign
            for p in [start,wing,ridge,ridge,wing,tip] {
              batches[.gardenLeaf,default:[]].append(QuarterVertex(p,normal,[p.x,p.z],pigment))
            }
          }
        }
      }
      // A shielded bollard points light down toward the edge of each path.
      let x=i == 0 ? bed.upper.x-0.15 : bed.lower.x+0.15
      let iron=V3(0.09,0.104,0.10)
      box([x,0.36,center.y],[0.065,0.49,0.065],.metal,iron)
      box([x,0.605,center.y],[0.14,0.036,0.14],.streetLamp,[0.79,0.61,0.37])
      box([x,0.644,center.y],[0.17,0.052,0.17],.metal,iron)
    }
  }
}
