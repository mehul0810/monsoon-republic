import AegisCore
import simd

extension RegionalAtlas {
  /// Non-enterable buildings, separate from named destinations and interior IDs.
  public struct Infill: Sendable {
    public enum District: Sendable { case coast, station, fort, valley }
    public let district: District
    public let bounds: Bounds
    public let low, high: Float
    public let floors: Int
    public let seed: UInt32
    public var center: Point { (bounds.lower + bounds.upper) * 0.5 }
    public var roof: Float { high + 3.1 * Float(floors) }
  }

  // Rows are intentionally different lengths. Leave space for local streets,
  // the market shipment lane, approaches to homes and the rail reservation.
  public static let infillBlocks: [Infill] = {
    guard landscape else { return [] }
    var blocks = [Infill]()
    func row(_ district: Infill.District, _ first: Point, count: Int, pitch: Float, rise: Float = 0) {
      for i in 0..<count {
        let x = first.x + pitch * Float(i)
        let z = first.y + rise * Float(i)
        var seed = UInt32(truncatingIfNeeded: Int(x)) &* 0x9e3779b9
        seed ^= UInt32(truncatingIfNeeded: Int(z)) &* 0x85ebca77
        seed = (seed ^ (seed >> 16)) &* 0x7feb352d
        // Keep staggered service alleys rather than a continuous city grid.
        let setback: Float = district == .coast && z<180 ? 7 : 2
        let p = Point(x, z + setback * (Float(seed % 41)/20 - 1))
        let rural = district == .valley || district == .fort
        let width = min(pitch-4, (rural ? 8 : 12) + Float((seed >> 4) % 6))
        let depth = (rural ? 7 : 10) + Float((seed >> 8) % 5)
        let half = Point(width,depth) * 0.5
        let radius = simd_length(half)
        let parcel = Bounds(p-half,p+half)
        if DenseCoast.enabled && DenseCoast.approach.contains(p,margin:radius+1) { continue }
        guard carriageway(p).distance > 13 + radius, bank(p) > 19 + radius,
              !RegionalLandmarkPlan.blocked(p,radius:radius+4),
              !CoastMarket.blocked(p,radius:radius+4),
              !RegionalFlyover.overlapsDeck(p, radius:radius+2),
              !sites.contains(where: { $0.bounds.contains(p,margin:radius+3) }),
              !blocks.contains(where: { $0.bounds.contains(p,margin:radius+2) })
        else { continue }
        let elevations = [p, parcel.lower, parcel.upper, Point(p.x-half.x,p.y+half.y),
                          Point(p.x+half.x,p.y-half.y)].map(meshGround)
        guard let lo = elevations.min(), let hi = elevations.max(),
              hi-lo < (district == .fort ? 6 : 3.4) else { continue }
        var wooded = false
        for j in Int(floor((p.y-radius)/32))...Int(floor((p.y+radius)/32)) {
          for k in Int(floor((p.x-radius)/32))...Int(floor((p.x+radius)/32)) {
            if let grove = tree(cellX:k,cellZ:j), parcel.contains(grove.center,margin:3) { wooded = true }
          }
        }
        if wooded { continue }
        let floors: Int
        switch district {
        case .coast:
          let mass = 0.5 + 0.5*sin(p.x/89+p.y/53)
          let height = (p.y>200 ? 2 : 3) + Int(3*mass)
          floors = height + Int((seed >> 13) % (p.y>200 ? 3 : 6))
        case .station: floors = 2 + Int((seed >> 19) % 4)
        case .fort: floors = 2 + Int((seed >> 13) % 3)
        case .valley: floors = 1 + Int((seed >> 19) % 2)
        }
        blocks.append(Infill(district:district, bounds:parcel, low:lo, high:hi, floors:floors, seed:seed))
      }
    }
    for i in 0..<9 {
      row(.coast, [836+Float((i*13)%65),-92+Float(i*33)], count:32, pitch:23, rise:0.87)
    }
    row(.coast,[910,204],count:25,pitch:22)
    row(.coast,[940,232],count:24,pitch:22)
    row(.coast,[998,254],count:20,pitch:22)
    for i in 0..<4 {
      row(.station,[480+Float(i*11),-1350-Float(i*28)],count:18,pitch:24,rise:-0.38)
    }
    row(.station,[480,-1261],count:9,pitch:22)
    row(.station,[810,-1255],count:8,pitch:22)
    for i in 0..<8 {
      row(.fort,[-2470+Float(i*27),-1269-Float(i*19)],count:16,pitch:16,rise:-0.72)
    }
    for village in RegionalLandmarkPlan.hamlets {
      row(.valley,village+Point(-82,-49),count:6,pitch:21,rise:1.4)
      row(.valley,village+Point(-65,44),count:5,pitch:19,rise:-1.7)
    }
    return blocks
  }()

  private static let lotsBySector = Dictionary(grouping: infillBlocks) { block in
    let cell = (block.center - bounds.lower) / sectorSize
    return Sector(Int(cell.x),Int(cell.y))
  }

  public static func infill(in sector: Sector) -> [Infill] { lotsBySector[sector] ?? [] }

  static func insideInfill(_ p: Point, radius: Float) -> Bool {
    // Include neighboring lots across sector edges, even before streaming.
    let minimum = (p - bounds.lower - (radius+10)) / sectorSize
    let maximum = (p - bounds.lower + (radius+10)) / sectorSize
    for z in max(0,Int(minimum.y))...min(19,Int(maximum.y)) {
      for x in max(0,Int(minimum.x))...min(29,Int(maximum.x)) {
        if infill(in: Sector(x,z)).contains(where: { $0.bounds.contains(p,margin:radius) }) { return true }
      }
    }
    return false
  }
}
