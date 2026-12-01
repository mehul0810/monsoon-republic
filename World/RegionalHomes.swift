import AegisCore
import simd

/// Stable, game-owned residential addresses for the authored regional sites.
/// Household entries are positions only; identities and schedules live elsewhere.
public enum RegionalHomes {
  public static let doorwayHeight: Float = 2.45
  public static let ceilingHeight: Float = 2.85
  public struct Home: Sendable {
    public let id: String
    public let siteIndex: Int
    public let floorY: Float
    /// Threshold grading strip outside the X-facing door.
    public let ramp: Bounds
    public let interior: StreetInterior
    public let furniture: [Bounds]
    public let outside: SIMD2<Float>
    public let entry: SIMD2<Float>
    public let aisle: SIMD2<Float>
    public let household: [SIMD2<Float>]
    public let householdPaths: [[SIMD2<Float>]]
  }
  private static let addresses: [(String, SIMD2<Float>)] = [
    ("regional.western.courtyard-01", [-2240,-1222]), ("regional.western.courtyard-02", [-2240,-1177]),
    ("regional.western.courtyard-03", [-2190,-1222]), ("regional.western.courtyard-04", [-2190,-1177]),
    ("regional.western.courtyard-05", [-2135,-1222]), ("regional.western.courtyard-06", [-2135,-1177]),
    ("regional.sangam.courtyard-01", [590,-1290]), ("regional.sangam.courtyard-02", [621,-1318]),
    ("regional.sangam.courtyard-03", [652,-1290]), ("regional.sangam.courtyard-04", [683,-1318]),
    ("regional.sangam.courtyard-05", [714,-1290]), ("regional.sangam.courtyard-06", [745,-1318]),
    ("regional.sangam.courtyard-07", [776,-1290]), ("regional.sangam.courtyard-08", [807,-1318]),
    ("regional.foothill.hut-01", [1530,-1820]), ("regional.foothill.hut-02", [1555,-1820]),
    ("regional.foothill.hut-03", [1580,-1820]), ("regional.foothill.hut-04", [1530,-1850]),
    ("regional.foothill.hut-05", [1555,-1850]), ("regional.foothill.hut-06", [1580,-1850]),
  ]
  public static let homes: [Home] = addresses.map { id, center in
    guard let index = RegionalAtlas.sites.firstIndex(where: { $0.center == center }),
          RegionalAtlas.sites[index].kind == .courtyard || RegionalAtlas.sites[index].kind == .hut else {
      preconditionFailure("Missing authored residential site: \(id)")
    }
    let bounds = RegionalAtlas.sites[index].bounds
    guard let interior = StreetInterior(bounds: bounds, doorCenter: center.y, doorWidth: 1.8) else {
      preconditionFailure("Invalid regional home doorway: \(id)")
    }
    let front = interior.facingNegativeX ? bounds.lower.x : bounds.upper.x
    let inward: Float = interior.facingNegativeX ? 1 : -1
    func point(_ z: Float, _ distance: Float) -> SIMD2<Float> { [front + inward * distance, center.y + z] }
    func rectangle(_ z0: Float, _ d0: Float, _ z1: Float, _ d1: Float) -> Bounds {
      let a = point(z0, d0), b = point(z1, d1)
      return Bounds(simd_min(a, b), simd_max(a, b))
    }
    // Keep the bed and storage by the family, even in large courtyards;
    // these extents remain clear of the entrance and household paths.
    let furniture = [rectangle(-2.8, 5.2, -1.2, 6.9), rectangle(1.2, 5.2, 2.8, 6.9)]
    let entry = point(0, 0.7), aisle = point(0, 1.7)
    var household = [SIMD2<Float>](), paths = [[SIMD2<Float>]]()
    for depth: Float in [2.6, 4.0] { for side: Float in [-1, 1] {
      let anchor = point(side * 0.7, depth)
      household.append(anchor)
      paths.append([aisle, point(side * 0.7, 1.7), anchor])
    }}
    let floorY = RegionalAtlas.surface([front, center.y])
    let rampA = point(-0.9, -1.2), rampB = point(0.9, 0)
    let ramp = Bounds(simd_min(rampA, rampB), simd_max(rampA, rampB))
    return Home(id: id, siteIndex: index, floorY: floorY, ramp: ramp, interior: interior, furniture: furniture,
                outside: point(0, -0.7), entry: entry, aisle: aisle,
                household: household, householdPaths: paths)
  }
  public static func home(forSite index: Int) -> Home? { homes.first { $0.siteIndex == index } }
  public static func home(at point: SIMD2<Float>) -> Home? { homes.first { $0.interior.bounds.contains(point) } }
  public static func floor(at point: SIMD2<Float>) -> Float? {
    if let home = home(at: point) { return home.floorY }
    guard let home = homes.first(where: { $0.ramp.contains(point) }) else { return nil }
    let front = home.interior.facingNegativeX ? home.interior.bounds.lower.x : home.interior.bounds.upper.x
    let t = min(1, max(0, abs(point.x - front) / 1.2))
    let blend = t * t * (3 - 2 * t)
    return home.floorY + (RegionalAtlas.surface(point) - home.floorY) * blend
  }
}
