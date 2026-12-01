import AegisCore
import MonsoonWorld
import XCTest
import simd

final class RegionalFootwayRoutingTests: XCTestCase {
  func testSameSegmentUsesDirectRouteInBothDirections() throws {
    let a = SIMD2<Float>(-2215, -1165), b = SIMD2<Float>(-2170, -1165)
    for (start,end) in [(a,b),(b,a)] {
      let route = try XCTUnwrap(RegionalFootways.route(from:start,to:end))
      XCTAssertEqual(route.first,start)
      XCTAssertEqual(route.last,end)
      let length = zip(route,route.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0,$1.1) }
      XCTAssertEqual(length,simd_distance(a,b),accuracy:0.01)
    }
  }

  func testJoinsMidSegmentAndConnectsHomeToShop() throws {
    let home = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.sangam.courtyard-07" })
    let shop = RegionalShops.sangam
    let western = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.western.courtyard-04" })
    for (start,end) in [(home.outside,shop.outside),(shop.outside,home.outside),
                        (SIMD2<Float>(-2215,-1165),western.outside)] {
      let route = try XCTUnwrap(RegionalFootways.route(from:start,to:end))
      XCTAssertEqual(route.first,start)
      XCTAssertEqual(route.last,end)
      let layout = try DistrictLayout.loadRegion()
      for (a,b) in zip(route,route.dropFirst()) {
        let steps = max(1,Int(ceil(simd_distance(a,b)*4)))
        for step in 0...steps {
          let p = simd_mix(a,b,SIMD2<Float>(repeating:Float(step)/Float(steps)))
          XCTAssertTrue(RegionalAtlas.passable(p,radius:0.28),"\(p)")
          XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p,margin:0.28) },"\(p)")
        }
      }
    }
  }

  func testDisconnectedAndOffPathPointsAreRejected() throws {
    let home = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.sangam.courtyard-07" })
    let western = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.western.courtyard-01" })
    XCTAssertNil(RegionalFootways.route(from:home.outside,to:western.outside))
    XCTAssertNil(RegionalFootways.route(from:home.outside+[20,20],to:home.outside))
    XCTAssertNil(RegionalFootways.route(from:[.nan,0],to:home.outside))
  }
}
