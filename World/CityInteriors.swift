import AegisCore
import simd

/// Game-owned ground-floor rooms and shared collision/occupancy anchors.
public enum CityInteriors {
  public struct Room: Sendable {
    public let id: String
    /// Outer-lot index or original quarter building index, respectively.
    public let lotIndex: Int?
    public let coreBuildingIndex: Int?
    public let kind: CityAddress.Kind
    public let interior: StreetInterior
    public let furniture: [Bounds]
    /// Furniture entries from this index are room partitions, not movable items.
    public let partitionStart: Int
    public let entry: SIMD2<Float>
    public let aisle: SIMD2<Float>
    public let household: [SIMD2<Float>]
    /// Starts at the shared aisle and ends at the corresponding household anchor.
    public let householdPaths: [[SIMD2<Float>]]
    public let seller: SIMD2<Float>?
    public let shopper: SIMD2<Float>?
    /// Starts at the aisle and goes around the counter to the seller anchor.
    public let sellerPath: [SIMD2<Float>]
  }

  private static func make(_ address: CityAddress, lotIndex: Int?, coreBuildingIndex: Int?,
                           facing: StreetInterior.Facing, door: Float) -> Room {
    let bounds = address.bounds
    guard let room = StreetInterior(bounds: bounds, facing: facing, doorCenter: door, doorWidth: 1.6) else {
      preconditionFailure("Invalid room at \(address.id)")
    }
    // Local u runs along the entrance wall; v goes inward. These two
    // orientations cover all outer lots and the original west galleries.
    let xFacing = facing == .highX
    precondition(xFacing || facing == .highZ)
    let tangentLow = (xFacing ? bounds.lower.y : bounds.lower.x) - door
    let tangentHigh = (xFacing ? bounds.upper.y : bounds.upper.x) - door
    let depth = xFacing ? bounds.upper.x - bounds.lower.x : bounds.upper.y - bounds.lower.y
    func point(_ u: Float, _ v: Float) -> SIMD2<Float> {
      xFacing ? [bounds.upper.x - v, door + u] : [door + u, bounds.upper.y - v]
    }
    func rectangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bounds {
      let p = point(a.x, a.y), q = point(b.x, b.y)
      return Bounds(simd_min(p, q), simd_max(p, q))
    }
    // Make a compact habitable unit inside each authored building footprint.
    // The partitions are shared collision bounds, not visual-only barriers.
    let left = max(tangentLow + 0.28, -4.0)
    let right = min(tangentHigh - 0.28, 4.0)
    let back = min(depth - 0.5, 8.0)
    var furniture = [
      rectangle([left + 0.25, 5.90], [left + 1.30, 7.55]),
      rectangle([right - 1.35, 6.70], [right - 0.25, 7.35]),
    ]
    let entry = point(0, 0.70), aisle = point(0, 2.80)
    var household: [SIMD2<Float>] = []
    var householdPaths: [[SIMD2<Float>]] = []
    var seller: SIMD2<Float>?
    var shopper: SIMD2<Float>?
    var sellerPath: [SIMD2<Float>] = []
    if address.kind == .home {
      furniture.append(rectangle([-0.42, 4.28], [0.42, 5.12]))
      // A chair stays inside its own collision footprint beside the side wall.
      furniture.append(rectangle([left + 0.30, 3.30], [left + 0.95, 3.95]))
      for v: Float in [3.5, 5.9] {
        for side: Float in [-1, 1] {
          let anchor = point(side * 1.05, v)
          household.append(anchor)
          // Keep the front pair inside the table lane. A family member
          // leaving the rear seat needs to pass beside, not through, them.
          let path = v == 3.5
            ? [aisle, point(side * 0.30, 3.5), anchor]
            : [aisle, point(side * 1.90, 2.8), point(side * 1.90, 4.4), anchor]
          householdPaths.append(path)
        }
      }
    } else if address.kind == .shop || address.kind == .health {
      furniture.append(rectangle([-1.30, 4.65], [1.30, 5.20]))
      seller = point(0, 5.95)
      shopper = point(0, 3.8)
      sellerPath = [aisle, point(2, 3.8), point(2, 5.95), seller!]
    }
    let partitionStart = furniture.count
    furniture += [
      rectangle([left, 0], [left + 0.18, back]),
      rectangle([right - 0.18, 0], [right, back]),
      rectangle([left, back - 0.18], [right, back]),
    ]
    return Room(id: address.id, lotIndex: lotIndex, coreBuildingIndex: coreBuildingIndex,
                kind: address.kind, interior: room, furniture: furniture, partitionStart: partitionStart, entry: entry,
                aisle: aisle, household: household, householdPaths: householdPaths,
                seller: seller, shopper: shopper, sellerPath: sellerPath)
  }

  /// Ordered exactly like CityPlan.lots, independent of displayed names.
  public static let rooms: [Room] = {
    let addresses = CityAddresses.all.filter { $0.lot != nil }
    precondition(addresses.count == CityPlan.lots.count)
    return addresses.enumerated().map { index, address in
      let lot = CityPlan.lots[index]
      precondition(address.bounds == lot.bounds)
      return make(address, lotIndex: index, coreBuildingIndex: nil,
                  facing: .highZ, door: CityFootways.frontageDoorX(for: lot))
    }
  }()

  /// The two previously exterior-only west gallery buildings.
  public static let galleryRooms: [Room] = {
    [("quarter.west-gallery-north", 0), ("quarter.west-gallery-south", 25)].map { id, index in
      guard let address = CityAddresses.all.first(where: { $0.id == id }) else {
        preconditionFailure("Missing gallery address \(id)")
      }
      return make(address, lotIndex: nil, coreBuildingIndex: index,
                  facing: .highX, door: address.approach.y)
    }
  }()

  public static func room(at point: SIMD2<Float>) -> Room? {
    if let room = rooms.first(where: { $0.interior.bounds.contains(point) }) { return room }
    return galleryRooms.first { $0.interior.bounds.contains(point) }
  }
}
