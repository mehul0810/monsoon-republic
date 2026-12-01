import AegisCore

/// A named destination in the private game world. Addresses describe places,
/// not owners, residents, access permissions, or guarantees of an interior.
public struct CityAddress: Sendable {
  public enum Kind: String, CaseIterable, Sendable {
    case home, shop, workplace, civic, education, health, transport, recreation

    public var label: String {
      switch self {
      case .home: return "Home"
      case .shop: return "Shop"
      case .workplace: return "Workplace"
      case .civic: return "Civic"
      case .education: return "Education"
      case .health: return "Health"
      case .transport: return "Transport"
      case .recreation: return "Recreation"
      }
    }
  }

  /// Persistent game-local identity; it is not derived from displayed text.
  public let id: String
  public let name: String
  public let kind: Kind
  /// A clear exterior destination in world X/Z metres, not an interior spawn.
  public let approach: SIMD2<Float>
  public let bounds: Bounds
  /// The CityPlan lot, when the address belongs to the outer city plan.
  public let lot: CityPlan.Lot?
}

public enum CityAddresses {
  private struct Site: Hashable {
    let x, z: Int
  }

  // Stable identities are deliberately spelled out rather than generated
  // from a display name or enumeration index. If a lot moves, update its
  // site while retaining the same ID; adding a lot requires assigning an ID.
  private static let idsBySite: [Site: String] = [
    Site(x: -203, z: -150): "city.cotton-exchange",
    Site(x: -203, z: -80): "city.loom-hall",
    Site(x: -150, z: -80): "city.dye-house",
    Site(x: -203, z: -33): "city.bus-workshop",
    Site(x: -150, z: -38): "city.west-bus-station",
    Site(x: -151, z: 1): "city.parcel-exchange",
    Site(x: -203, z: 1): "city.water-works",
    Site(x: -149, z: 51): "city.cooperative-bank",
    Site(x: -203, z: 54): "city.fabric-market",
    Site(x: -150, z: 101): "city.spice-arcade",
    Site(x: -202, z: 102): "city.union-house",
    Site(x: 149, z: -79): "city.tamarind-court",
    Site(x: 201, z: -79): "city.gulmohar-court",
    Site(x: 151, z: -38): "city.municipal-school",
    Site(x: 201, z: -33): "city.reading-rooms",
    Site(x: 149, z: 2): "city.primary-care",
    Site(x: 202, z: 3): "city.dispensary",
    Site(x: 149, z: 44): "city.east-pavilion",
    Site(x: 203, z: 54): "city.community-hall",
    Site(x: 150, z: 101): "city.post-office",
    Site(x: 203, z: 101): "city.rain-court",
    Site(x: -201, z: -205): "city.north-weaving-sheds",
    Site(x: -150, z: -149): "city.north-fire-station",
    Site(x: -150, z: -205): "city.north-print-works",
    Site(x: -91, z: -149): "city.north-engineering-college",
    Site(x: -91, z: -205): "city.north-goods-station",
    Site(x: -36, z: -149): "city.north-terraces",
    Site(x: -36, z: -205): "city.north-iron-market",
    Site(x: 37, z: -149): "city.north-produce-market",
    Site(x: 37, z: -205): "city.north-ward-office",
    Site(x: 91, z: -149): "city.north-tram-terminus",
    Site(x: 91, z: -205): "city.north-training-centre",
    Site(x: 149, z: -149): "city.north-garden-flats",
    Site(x: 149, z: -205): "city.north-workers-court",
    Site(x: 202, z: -149): "city.north-arts-school",
    Site(x: 202, z: -205): "city.north-orchard-flats",
    Site(x: -201, z: 149): "city.south-flower-exchange",
    Site(x: -201, z: 205): "city.south-bus-exchange",
    Site(x: -150, z: 149): "city.south-registry",
    Site(x: -150, z: 205): "city.south-potters-arcade",
    Site(x: -91, z: 149): "city.south-cricket-pavilion",
    Site(x: -91, z: 205): "city.south-stepwell-flats",
    Site(x: -36, z: 149): "city.south-secondary-school",
    Site(x: -36, z: 205): "city.south-library",
    Site(x: 37, z: 149): "city.south-courtyard-flats",
    Site(x: 37, z: 205): "city.south-night-market",
    Site(x: 91, z: 149): "city.south-health-centre",
    Site(x: 91, z: 205): "city.south-nursery-school",
    Site(x: 149, z: 149): "city.south-ambulance-garage",
    Site(x: 149, z: 205): "city.south-veranda-flats",
    Site(x: 202, z: 149): "city.south-balcony-flats",
    Site(x: 202, z: 205): "city.south-sports-club",
  ]

  private static func category(for lot: CityPlan.Lot, id: String) -> CityAddress.Kind {
    // A few health destinations use another visual CityPlan building use.
    if [
      "city.primary-care", "city.dispensary", "city.south-health-centre",
      "city.south-ambulance-garage",
    ].contains(id) {
      return .health
    }
    switch lot.use {
    case .flats: return .home
    case .bazaar: return .shop
    case .mill: return .workplace
    case .civic, .emergency: return .civic
    case .school: return .education
    case .depot: return .transport
    case .recreation: return .recreation
    }
  }

  /// The five original quarter frontages. These coordinates mirror the
  /// checked-in quarter fixture and rendered street-facing frontage; tests
  /// catch drift. The two gallery markers identify exterior building fronts,
  /// not modeled entrance doors or inhabited units.
  private static let quarter: [CityAddress] = [
    CityAddress(
      id: "quarter.varsha-tea", name: "Varsha Tea", kind: .shop,
      approach: [8.8, 7], bounds: Bounds([9.5, 0], [22, 11]), lot: nil),
    CityAddress(
      id: "quarter.nira-hospital", name: "Nira Hospital", kind: .health,
      approach: [9.3, -16.5], bounds: Bounds([10, -21], [21, -12]), lot: nil),
    CityAddress(
      id: "quarter.city-tickets", name: "City Tickets", kind: .civic,
      approach: [-9.3, -11.8], bounds: Bounds([-20, -17], [-10, -8]), lot: nil),
    CityAddress(
      id: "quarter.west-gallery-north", name: "West gallery apartments (north)", kind: .home,
      approach: [-8.8, -30.4], bounds: Bounds([-21, -34], [-9.5, -24]), lot: nil),
    CityAddress(
      id: "quarter.west-gallery-south", name: "West gallery apartments (south)", kind: .home,
      approach: [-13.3, 7.31], bounds: Bounds([-29, 0], [-14, 17]), lot: nil),
  ]

  public static let all: [CityAddress] = {
    let city = CityPlan.lots.map { lot -> CityAddress in
      let center = (lot.bounds.lower + lot.bounds.upper) / 2
      let site = Site(x: Int(center.x), z: Int(center.y))
      guard let id = idsBySite[site] else {
        preconditionFailure("City lot has no stable address ID at \(site)")
      }
      return CityAddress(
        id: id, name: lot.name, kind: category(for: lot, id: id),
        approach: CityFootways.approach(for: lot), bounds: lot.bounds, lot: lot)
    }
    return quarter + city
  }()
}
