import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalMarketShopTests: XCTestCase {
  func testEntryAndAisleRemainOpenBelowTheLintel() throws {
    for silk in [true,false] {
      var kit = QuarterStreetscape()
      kit.marketShop(.zero,roof:silk ? 7.9 : 6.8,silk:silk)
      let floor = try XCTUnwrap(kit.batches[.shopFloor])
      XCTAssertEqual(floor.count,6)
      XCTAssertTrue(floor.allSatisfy { $0.p.y == 0 && $0.n.y > 0.99 })
      let glass = try XCTUnwrap(kit.batches[.displayGlass])
      XCTAssertEqual(glass.count,12)
      XCTAssertTrue(glass.allSatisfy { abs($0.p.x) > 1.45 && $0.n.z > 0.99 })
      XCTAssertNil(kit.batches[.window])
      XCTAssertEqual(kit.batches[.lampDiffuser]?.count,7*36)
      for batch in kit.batches.values {
        XCTAssertEqual(batch.count%3,0)
        for j in stride(from:0,to:batch.count,by:3) {
          let a = batch[j].p, b = batch[j+1].p, c = batch[j+2].p
          let lo = simd_min(a,simd_min(b,c)), hi = simd_max(a,simd_max(b,c))
          guard hi.y > 0.001, lo.y < 2.519, hi.z > -5.6 else { continue }
          let clear: Float = lo.z < -0.201 ? 3.5 : 1.449
          XCTAssertTrue(hi.x <= -clear || lo.x >= clear,"Obstruction between \(lo) and \(hi)")
        }
      }
    }
  }

  func testShowcaseIncrementPerSector() {
    var west = 0, east = 0
    for (i,x) in RegionalAtlas.CoastMarket.bays.enumerated() {
      let origin = V3(x,0,RegionalAtlas.CoastMarket.front)
      let roof = Float(i%3)*0.55+6.8
      var kit = QuarterStreetscape()
      let open = i == 2 || i == 3
      if open {
        kit.marketShop(origin,roof:roof,silk:i == 2)
      } else {
        kit.marketCrown(origin,roof:roof,index:i)
      }
      let vertices = kit.batches.values.flatMap { $0 }
      XCTAssertFalse(vertices.isEmpty)
      XCTAssertTrue(vertices.allSatisfy {
        abs($0.p.x-x) <= 4.96 && $0.p.z >= origin.z-8.01 && $0.p.z <= origin.z+0.11
          && abs(simd_length($0.n)-1) < 0.001
      })
      // The two open shells replace the original 21 boxes and one opaque pane each.
      let increment = vertices.count - (open ? 21*36+6 : 0)
      if x < 1200 { west += increment } else { east += increment }
    }
    XCTAssertLessThanOrEqual(west,15_500)
    XCTAssertLessThanOrEqual(east,4_500)
  }
}
