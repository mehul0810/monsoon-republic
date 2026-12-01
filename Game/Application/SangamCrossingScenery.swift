import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Fine grid follows the same bounded walking surface used by actors.
  mutating func appendSangamCrossing() {
    let bounds = RegionalAtlas.sangamCrossing
    let step: Float = 0.25
    let columns = Int((bounds.upper.x-bounds.lower.x)/step)
    let rows = Int((bounds.upper.y-bounds.lower.y)/step)
    func vertex(_ x: Int, _ z: Int) -> V3 {
      let point = bounds.lower + SIMD2(Float(x),Float(z))*step
      return [point.x,RegionalAtlas.surface(point)+0.002,point.y]
    }
    for x in 0..<columns { for z in 0..<rows {
      quad(vertex(x,z),vertex(x,z+1),vertex(x+1,z+1),vertex(x+1,z),
           .cement,[0.42,0.39,0.33])
    }}
    // Rails taper from the raised siding to the walking surface over three
    // metres on each side, with their caps visible just above the paving.
    for offset in RegionalAtlas.sangamRailOffsets {
      func railVertex(_ x: Float, _ z: Float) -> V3 {
        let embedded = simd_smoothstep(762,765,x) * (1-simd_smoothstep(769,772,x))
        let original = RegionalAtlas.meshGround([x,RegionalAtlas.sangamRailZ]) + 0.335
        let paving = RegionalAtlas.surface([x,z]) + 0.006
        return [x,original+(paving-original)*embedded,z]
      }
      let center = RegionalAtlas.sangamRailZ+offset
      for segment in 0..<40 {
        let a = 762 + Float(segment)*0.25, b = a+0.25
        quad(railVertex(a,center-0.0425),railVertex(a,center+0.0425),
             railVertex(b,center+0.0425),railVertex(b,center-0.0425),.metal,[0.34,0.31,0.27])
      }
    }
  }
}
