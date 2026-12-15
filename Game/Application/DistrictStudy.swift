import Foundation
import MonsoonWorld
import simd

/// Same opt-in path for playable and exported Varsha. No change to the regional atlas.
enum DistrictStudy {
  static let enabled = CommandLine.arguments.contains("--varsha-quarter-250m")
    && ProcessInfo.processInfo.environment["MR_DISTRICT_REALISM"] == "1"
  static let conditions: [(name: String, clock: Float, shower: Float)] = [
    ("day", 0, 0), ("cloud", 0, 15), ("storm", 0, 58),
    ("sunset", 221, 117), ("night", 360, 99)
  ]

  // Both gutters share the same drain spacing as the shader's runoff mask.
  static let drains: [SIMD2<Float>] = [-1,1].flatMap { (side: Float) in
    stride(from: -116, through: 116, by: 16).map { SIMD2<Float>(7.26*side,Float($0)) }
  }
}

extension QuarterStreetscape {
  mutating func districtDrainage() {
    for place in DistrictStudy.drains {
      let x = place.x, z = place.y
      // Shallow cast-iron rims stay below the height of the road markings.
      box([x,0.037,z],[0.48,0.005,0.82],.metal,[0.026,0.021,0.016])
      for offset in [-0.219,0.219] as [Float] {
        box([x+offset,0.041,z],[0.037,0.005,0.82],.metal,[0.16,0.115,0.08])
      }
      for i in -5...5 {
        box([x,0.041,z+Float(i)*0.076],[0.40,0.005,0.028],.metal,[0.112,0.095,0.075])
      }
    }
  }
}
