import AegisCore
import Foundation
import simd

/// A second play space within the source atlas. Keep the original metres,
/// sector keys, named sites and interior indices for both layouts.
public enum DenseCoast {
  public typealias Point = RegionalAtlas.Point
  public static let enabled = ProcessInfo.processInfo.environment["MR_DENSE_COAST"] == "1"
  public static let bounds = Bounds([400,-1400], [2400,600])
  public static let neighborhood = Bounds([1060,162], [1310,412])
  public static let start = Point(1167,280.1)
  public static let vehicle = Point(1195,297)

  // Clip the high-detail window at the edge. The original terrain
  // continues as the low-detail horizon beyond the playable square.
  static func clampSector(_ sector: Sector) -> Sector {
    let lo = (bounds.lower - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
    let hi = (bounds.upper - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
    return Sector(min(Int(hi.x)-1,max(Int(lo.x),sector.x)),
                  min(Int(hi.y)-1,max(Int(lo.y),sector.z)))
  }

  public typealias Sector = RegionalAtlas.Sector
  public static func window(_ x: Int, _ z: Int) -> (first: Sector, last: Sector) {
    let c = clampSector(Sector(x,z))
    return (clampSector(Sector(c.x-2,c.z-2)),clampSector(Sector(c.x+2,c.z+2)))
  }

  public struct Building: Sendable {
    public let lot: StreetFrontage.Lot
    public let floors: Int
    public let low, high: Float
    public var roof: Float { high + Float(floors) * 3.1 }
  }

  // First north-south street meets the arterial at X 1106, Z 97.46.
  // Keep its ground-level route clear under the distributor.
  public static let approach = Bounds([1100,97], [1112,297])
  public static let lanes: [Float] = [1106,1193,1293]
  // Root collars along the busier eastern shopping street. Preserve
  // vehicle sight lines at junctions and keep the door approaches clear.
  public static let shade: [Bounds] = {
    guard enabled else { return [] }
    let roots: [Point] = [[1205,363],[1222,375],[1234,363],[1251,375],
                          [1266,363],[1280,375],[1208,318],[1240,322],[1272,318]]
    return roots.map { Bounds($0-0.43,$0+0.43) }
  }()

  public static let buildings: [Building] = {
    guard enabled else { return [] }
    let reserves = RegionalAtlas.sites.map(\.bounds) + RegionalAtlas.infillBlocks.map(\.bounds)
      + RegionalAtlas.CoastMarket.obstacles + RegionalAtlas.promenadePalms + RegionalFlyover.obstacles + shade
    var plan = [Building]()
    func row(_ id: UInt32, _ west: Float, _ east: Float, _ z: Float, _ depth: Float,
             _ count: Int, _ front: StreetFrontage.Front, _ gap: Float) {
      let strip = Bounds([west,z], [east,z+depth])
      guard let street = StreetFrontage(streetID:id,strip:strip,front:front,count:count,gap:gap,
                                          excluding:reserves,clearance:1.5) else {
        preconditionFailure("Invalid authored coastal street")
      }
      for lot in street.lots {
        let a = lot.bounds.lower, b = lot.bounds.upper
        let p = lot.center
        guard !RegionalFlyover.overlapsDeck(p,radius:simd_distance(p,a)+1) else { continue }
        let elevations = [a,b,p,Point(a.x,b.y),Point(b.x,a.y)].map(RegionalAtlas.meshGround)
        guard let low = elevations.min(), let high = elevations.max(), high-low < 1.6 else { continue }
        let index = Int(lot.id & 0xffff)
        // The warehouse lane is a lower, walk-up row. Avoid forming
        // a canyon behind the old bazaar and along the flyover.
        let range = (id == 2 || id == 12 || id == 31) ? 2 : 4
        let floors = 2 + (Int(id) * 3 + index * 5 + index / 2) % range
        plan.append(Building(lot:lot,floors:floors,low:low,high:high))
      }
    }
    // Promenade palms shade the north pavement. Two different depths of
    // tenements share a service alley, then face the southern cross street.
    for (block,west,east,n) in [(0,1061,1099,3), (1,1113,1186,5), (2,1200,1286,6)] {
      let i = UInt32(block*10), x = Float(west), end = Float(east)
      row(i+1,x,end,330,12,n,.negativeZ,1.15)
      row(i+2,x,end,347,13,n,.positiveZ,2.3)
      // The south-west set-back leaves room for a shaded forecourt.
      row(i+3,x,end,block == 2 ? 378 : 395,14,n,.negativeZ,1.7)
    }
    row(31,1062,1099,266,13,3,.positiveZ,1.35)
    row(32,1113,1139,267,12,2,.positiveZ,1.45)
    row(33,1230,1285,267,12,4,.positiveZ,1.5)
    return plan
  }()

  public static func blocked(_ p: Point, radius: Float) -> Bool {
    guard neighborhood.contains(p,margin:radius) else { return false }
    return buildings.contains { $0.lot.bounds.contains(p,margin:radius) }
      || shade.contains { $0.contains(p,margin:radius) }
  }
}
