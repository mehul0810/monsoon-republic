import AegisCore
import simd

/// A small quay-side work shelter at the end of Idris's inspection route.
/// Coordinates, roof and supports are shared by rendering and collision.
public enum SagarWorkShelter {
  public static let roof = Bounds([2158,380.2],[2163.8,385.8])
  public static let center = (roof.lower+roof.upper)/2
  public static let lowRoof: Float = RegionalAtlas.surface(center)+2.76
  public static let highRoof: Float = lowRoof+0.18

  public static let posts: [Bounds] = {
    var result: [Bounds] = []
    for x in [roof.lower.x+0.18,roof.upper.x-0.18] {
      for z in [roof.lower.y+0.18,roof.upper.y-0.18] {
        let p = SIMD2<Float>(x,z)
        let radius = SIMD2<Float>(repeating:0.10)
        result.append(Bounds(p-radius,p+radius))
      }
    }
    return result
  }()

  /// A low windbreak follows the back edge, leaving the inspection route open.
  public static let windbreak = Bounds([roof.lower.x+0.18,roof.upper.y-0.28],
                                       [roof.upper.x-0.18,roof.upper.y-0.08])
  public static let obstacles = posts+[windbreak]
}
