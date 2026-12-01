import Foundation
import simd

/// Game-authored walking approaches. Coordinates are local metres in the
/// regional X/Z plane; endpoints stay outside the closed destination buildings.
public enum RegionalFootways {
  public struct Route: Sendable {
    public let name: String
    public let points: [SIMD2<Float>]
  }

  /// Paths connect road shoulders to frontages or branch from another path.
  public static let routes: [Route] = {
    func door(_ number: Int) -> SIMD2<Float> {
      let id = String(format: "regional.sangam.courtyard-%02d", number)
      guard let home = RegionalHomes.homes.first(where: { $0.id == id }) else {
        preconditionFailure("Missing Sangam home: \(id)")
      }
      return home.outside
    }
    func home(_ region: String, _ kind: String, _ number: Int) -> SIMD2<Float> {
      let id = String(format: "regional.%@.%@-%02d", region, kind, number)
      guard let result = RegionalHomes.homes.first(where: { $0.id == id }) else {
        preconditionFailure("Missing regional home: \(id)")
      }
      return result.outside
    }
    let westernEast = home("western", "courtyard", 6).x
    let e = door(7), m = door(5), w = door(3), far = door(1)
    let east = SIMD2<Float>(e.x, -1275), middle = SIMD2<Float>(m.x, -1275)
    let west = SIMD2<Float>(w.x, -1275), farWest = SIMD2<Float>(far.x, -1275)
    var result: [Route] = [
    Route(name: "Sangam Station", points: [[734, -1233], [730, -1241], [728, -1253]]),
    Route(name: "Western Courtyards south", points: [[-2106, -1144], [-2115, -1150], [westernEast, -1165], [-2128, -1165], [-2190, -1165], [-2240, -1165]]),
    Route(name: "Western Courtyards north", points: [[-2240, -1165], [-2256, -1165], [-2256, -1210], [-2190, -1210], [-2135, -1210], [westernEast, -1210]]),
    Route(name: "Foothill Homes south", points: [[1566, -1802], [1561, -1809], [1555, -1814], [1530, -1814]]),
    Route(name: "Foothill Homes east", points: [[1555, -1814], [1580, -1814]]),
    Route(name: "Foothill Homes north", points: [[1530, -1814], [1523, -1814], [1523, -1844], [1555, -1844], [1580, -1844]]),
    ]
    result.append(Route(name: "Sangam homes east", points: [[734,-1233],[768,-1233],[768,-1253],[768,RegionalAtlas.sangamShopCenter.y],[768,-1275],east,e]))
    result.append(Route(name: "Sangam Provisions", points: RegionalShops.sangam.approachPath))
    result.append(Route(name: "Sangam homes middle", points: [east,middle,m]))
    result.append(Route(name: "Sangam homes west", points: [middle,west,farWest,far]))
    result.append(Route(name: "Sangam courtyard 03", points: [west,w]))
    for (number, junction) in [(2,farWest), (4,west), (6,middle), (8,east)] {
      let target = door(number)
      result.append(Route(name: "Sangam courtyard \(number)", points: [junction,[target.x,-1275],target]))
    }
    for number in 1...6 {
      let target = home("western", "courtyard", number)
      let lane: Float = number.isMultiple(of: 2) ? -1165 : -1210
      result.append(Route(name: "Western home \(number)", points: [[target.x, lane], target]))
    }
    for number in 1...6 {
      let target = home("foothill", "hut", number)
      let lane: Float = number <= 3 ? -1814 : -1844
      if number == 1 {
        result.append(Route(name: "Foothill home \(number)", points: [[1530,lane], [target.x,lane], target]))
      } else {
        result.append(Route(name: "Foothill home \(number)", points: [[target.x,lane], target]))
      }
    }
    return result
  }()
}
