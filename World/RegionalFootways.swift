import simd

/// Game-authored walking approaches. Coordinates are local metres in the
/// regional X/Z plane; endpoints stay outside the closed destination buildings.
public enum RegionalFootways {
  public struct Route: Sendable {
    public let name: String
    public let points: [SIMD2<Float>]
  }

  /// Paths connect road shoulders to frontages or branch from another path.
  public static let routes: [Route] = [
    Route(name: "Sangam Station", points: [[734, -1233], [730, -1241], [728, -1253]]),
    Route(name: "Western Courtyards south", points: [[-2106, -1144], [-2115, -1150], [-2128, -1165], [-2190, -1165], [-2240, -1165]]),
    Route(name: "Western Courtyards north", points: [[-2240, -1165], [-2256, -1165], [-2256, -1210], [-2190, -1210], [-2135, -1210]]),
    Route(name: "Foothill Homes south", points: [[1566, -1802], [1561, -1809], [1555, -1814], [1530, -1814]]),
    Route(name: "Foothill Homes east", points: [[1555, -1814], [1580, -1814]]),
    Route(name: "Foothill Homes north", points: [[1530, -1814], [1523, -1814], [1523, -1844], [1555, -1844], [1580, -1844]]),
  ]
}
