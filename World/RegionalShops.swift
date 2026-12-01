import AegisCore
import simd

/// Authored regional businesses share geometry, collision and resident destinations.
public enum RegionalShops {
  public struct Shop: Sendable {
    public let id, name: String
    public let siteIndex: Int
    public let interior: StreetInterior
    public let floorY: Float
    public let ramp: Bounds
    public let furniture: [Bounds]
    public let outside, entry, aisle, seller, shopper: SIMD2<Float>
    public let approachPath, sellerPath, browsingPath: [SIMD2<Float>]
  }

  public static let ceilingHeight: Float = 2.85
  public static let sangam: Shop = {
    let center = RegionalAtlas.sangamShopCenter
    guard let index = RegionalAtlas.sites.firstIndex(where: { $0.kind == .shop && $0.center == center }),
          let interior = StreetInterior(bounds: RegionalAtlas.sites[index].bounds,
                                        facing: .lowX, doorCenter: center.y, doorWidth: 1.8) else {
      preconditionFailure("Missing Sangam provisions shop")
    }
    let front = interior.bounds.lower.x
    let outside = SIMD2<Float>(front - 0.7, center.y)
    let entry = SIMD2<Float>(front + 0.7, center.y)
    let aisle = SIMD2<Float>(front + 1.7, center.y)
    let seller = SIMD2<Float>(front + 4.5, center.y + 1.0)
    let shopper = SIMD2<Float>(front + 3.1, center.y + 1.0)
    let counter = Bounds([front + 3.65, center.y + 0.35], [front + 4.05, center.y + 1.65])
    let shelves = Bounds([interior.bounds.upper.x - 0.73, center.y - 2],
                         [interior.bounds.upper.x - 0.13, center.y + 2])
    return Shop(id:"regional.sangam.provisions", name:"Sangam Provisions", siteIndex:index,
      interior:interior, floorY:RegionalAtlas.surface([front, center.y]),
      ramp:Bounds([front - 1.2, center.y - 0.9], [front, center.y + 0.9]),
      furniture:[counter, shelves], outside:outside, entry:entry, aisle:aisle, seller:seller, shopper:shopper,
      approachPath:[[768,center.y], outside],
      sellerPath:[entry, aisle, [front + 2.6,center.y - 0.7], [front + 4.5,center.y - 0.7], seller],
      browsingPath:[entry, aisle, [front + 2.6,center.y - 1.0],
                    [front + 9.8,center.y - 1.0]])
  }()

  public static let shops = [sangam]
  public static func shop(forSite index: Int) -> Shop? { shops.first { $0.siteIndex == index } }
  public static func shop(at point: SIMD2<Float>) -> Shop? { shops.first { $0.interior.bounds.contains(point) } }
  public static func floor(at point: SIMD2<Float>) -> Float? {
    if let shop = shop(at: point) { return shop.floorY }
    guard let shop = shops.first(where: { $0.ramp.contains(point) }) else { return nil }
    let front = shop.interior.bounds.lower.x
    let t = min(1, max(0, abs(point.x - front) / 1.2))
    let blend = t * t * (3 - 2 * t)
    return shop.floorY + (RegionalAtlas.surface(point) - shop.floorY) * blend
  }
}
