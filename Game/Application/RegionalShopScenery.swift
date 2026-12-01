import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func regionalShop(_ shop: RegionalShops.Shop, site: RegionalAtlas.Site) {
    let bounds = site.bounds, center = site.center, size = bounds.upper - bounds.lower
    let floor = shop.floorY, roof = floor + site.height
    var low = floor
    for x in stride(from: bounds.lower.x, through: bounds.upper.x, by: 2.5) {
      for z in stride(from: bounds.lower.y, through: bounds.upper.y, by: 2.5) {
        low = min(low, RegionalAtlas.meshGround([x,z]))
      }
    }
    let plaster: V3 = [0.68, 0.57, 0.40]
    for part in shop.interior.walls { wall(part, low - 1, roof, .limeRender, plaster) }
    wall(shop.interior.doorway, floor + 2.45, roof, .limeRender, plaster)
    // The polished floor meets the threshold at its physical height. The
    // cement below and the floor never share a coplanar top face.
    wall(bounds, floor - 0.12, floor - 0.01, .cement, [0.43, 0.365, 0.29])
    let a = bounds.lower, b = bounds.upper
    quad([a.x,floor,a.y], [a.x,floor,b.y], [b.x,floor,b.y], [b.x,floor,a.y],
         .sangamTerrazzo, [1,1,1])
    shopWallTiles(shop)
    wall(bounds, floor + RegionalShops.ceilingHeight, floor + RegionalShops.ceilingHeight + 0.12,
         .limeRender, [0.72, 0.66, 0.54])
    box([center.x,roof + 0.12,center.y],[size.x+0.6,0.24,size.y+0.7],.metal,[0.36,0.36,0.31])
    addRoomFixture(at: shop.aisle)
    let ramp = shop.ramp
    for x in 0..<6 { for z in 0..<9 {
      func corner(_ a: Int, _ b: Int) -> V3 {
        let p = ramp.lower + (ramp.upper - ramp.lower) * SIMD2(Float(a) / 6, Float(b) / 9)
        return [p.x, (RegionalShops.floor(at: p) ?? RegionalAtlas.surface(p)) + 0.004, p.y]
      }
      quad(corner(x,z), corner(x,z+1), corner(x+1,z+1), corner(x+1,z), .cement, [0.43, 0.365, 0.29])
    }}
    sangamShopFittings(shop)
    sangamStorefront(shop)
  }
  /// Glazed washable dado on the inside faces of the five solid wall panels.
  /// Coordinates are local metres so the tile courses align above this floor.
  private mutating func shopWallTiles(_ shop: RegionalShops.Shop) {
    let center = (shop.interior.bounds.lower + shop.interior.bounds.upper) / 2
    let y = shop.floorY
    for panel in shop.interior.walls {
      let p = (panel.lower+panel.upper)/2, span = panel.upper-panel.lower
      let xFacing = span.y > span.x
      let inward: SIMD2<Float> = xFacing ? [p.x < center.x ? 1 : -1,0] : [0,p.y < center.y ? 1 : -1]
      let right = SIMD2<Float>(inward.y,-inward.x)
      let half = (xFacing ? span.y : span.x)/2
      let face = p + inward * ((xFacing ? span.x : span.y)/2+0.008)
      let lo = face - right*half, hi = face + right*half
      let top: Float = 1.08
      let normal = V3(inward.x,0,inward.y)
      let pigment = V3(0.23,0.38,0.32)
      func corner(_ point: SIMD2<Float>, _ height: Float, _ u: Float) -> QuarterVertex {
        QuarterVertex([point.x,y+height,point.y],normal,[u,height],pigment)
      }
      let bl = corner(lo,0,0), br = corner(hi,0,2*half)
      let tl = corner(lo,top,0), tr = corner(hi,top,2*half)
      batches[.sangamWallTile,default:[]] += [bl,br,tr,bl,tr,tl]
    }
  }

}
