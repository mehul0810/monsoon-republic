import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalReliefTests: XCTestCase {
  func testCoastDrainageAndProtectedHarbour() throws {
    let enabled = RegionalAtlas.rebuilt
    XCTAssertEqual(RegionalAtlas.shoreline(2170),440.5,accuracy:0.01)
    XCTAssertEqual(RegionalAtlas.ground([2170,420]),RegionalAtlas.berthDeck,accuracy:0.001)
    XCTAssertEqual(RegionalAtlas.ground([0,26]),0)
    if enabled {
      XCTAssertGreaterThan(RegionalAtlas.ground([-2400,-1480]),120)
      XCTAssertLessThan(RegionalAtlas.shoreline(836),510)
      XCTAssertLessThan(RegionalAtlas.bank([-1910,420]),-70)
      XCTAssertGreaterThan(RegionalAtlas.ground([1990,-2840]),780)
    }
    for x in stride(from:-2950,through:2950,by:50) {
      let coast = RegionalAtlas.shoreline(Float(x))
      XCTAssertLessThan(RegionalAtlas.bank([Float(x),coast+5]),0)
      XCTAssertFalse(RegionalAtlas.passable([Float(x),coast+5],radius:0.35))
    }
    for stop in RegionalAtlas.stops {
      XCTAssertTrue(RegionalAtlas.passable(stop.point,radius:0.35))
      XCTAssertTrue(RegionalAtlas.surface(stop.point).isFinite)
    }
  }

  func testLandmarkCollision() {
    for village in RegionalLandmarkPlan.hamlets {
      for offset in RegionalLandmarkPlan.houses {
        XCTAssertTrue(RegionalLandmarkPlan.blocked(village+offset,radius:0.3))
        if RegionalAtlas.rebuilt { XCTAssertFalse(RegionalAtlas.passable(village+offset,radius:0.3)) }
      }
      XCTAssertFalse(RegionalLandmarkPlan.blocked(village,radius:0.3))
    }
    let fort = RegionalLandmarkPlan.summit
    XCTAssertTrue(RegionalLandmarkPlan.blocked(fort,radius:0.3))
    XCTAssertTrue(RegionalLandmarkPlan.blocked(fort+[-12,-59],radius:0.3))
    XCTAssertFalse(RegionalLandmarkPlan.blocked(fort+[165,0],radius:2.36))
  }

  func testFarSectorsMeetTheTenMetreLattice() throws {
    let kit = QuarterStreetscape.regionalBackdrop()
    let land = try XCTUnwrap(kit.batches[.distantLand])
    XCTAssertLessThanOrEqual(land.count,400_000)
    print("Regional backdrop vertices",land.count)
    var rim = Set<SIMD2<Int>>()
    for v in land where v.uv.x >= 0 {
      let p = SIMD2(v.p.x,v.p.z)
      let k = SIMD2(Int(p.x),Int(p.y))
      if k.x%200 == 0 || k.y%200 == 0 {
        if rim.insert(k).inserted {
          XCTAssertEqual(v.p.y,RegionalAtlas.ground(p),accuracy:0.001)
        }
      }
    }
    XCTAssertEqual(rim.count,31*401+21*601-31*21)
  }
}
