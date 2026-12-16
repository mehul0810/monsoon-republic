import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalRoofscapeTests: XCTestCase {
  func testExistingPlotsHaveDifferentCrownsWithoutIncreasingTowerPayload() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    var before = [Int:Int](), after = [Int:Int]()
    var roofTypes = Set<Int>()
    for site in RegionalAtlas.sites where site.kind == .tower {
      var kit = QuarterStreetscape()
      kit.regionalArchitecture(site)
      let grade = RegionalAtlas.ground(site.center)
      let floors = min(16,Int(site.height/3.3))
      // Previously 11 boxes/storey, 36 jambs, 3 × 18 balcony pieces, 27 roof pieces.
      let original = (11*floors+36+3*18+27)*36
      let count = kit.batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThan(count,original)
      let cell = Int((site.center.x-RegionalAtlas.bounds.lower.x)/RegionalAtlas.sectorSize)
      before[cell, default:0] += original
      after[cell, default:0] += count
      let glass = try XCTUnwrap(kit.batches[.window])
      let clerestory = glass.filter { $0.p.y > grade + site.height + 0.5 }
      XCTAssertFalse(clerestory.isEmpty)
      let cornerCount = Set(clerestory.map { SIMD2($0.p.x,$0.p.z) }).count
      roofTypes.insert(cornerCount)
      // The market side of each lot retains a full-detail authored balcony.
      let balcony = try XCTUnwrap(kit.batches[.metal]).contains {
        $0.p.z > site.bounds.upper.y+0.7 && $0.p.y < grade+site.height
      }
      XCTAssertTrue(balcony)
    }
    XCTAssertTrue(roofTypes.contains(16))
    XCTAssertTrue(roofTypes.contains(4))
    for cell in [20,21] {
      let original = try XCTUnwrap(before[cell])
      let changed = try XCTUnwrap(after[cell])
      XCTAssertLessThan(changed,original)
      print("Regional tower payload saved in",cell,16,(original-changed)*MemoryLayout<QuarterVertex>.stride)
    }
  }

  func testCourtyardDetailsPreserveEntrancesAndTheOriginalHuts() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    var decorated = 0
    for home in RegionalHomes.homes {
      let site = RegionalAtlas.sites[home.siteIndex]
      var kit = QuarterStreetscape()
      kit.regionalRoofscape(site,home:home)
      if site.kind == .hut {
        XCTAssertTrue(kit.batches.isEmpty)
        continue
      }
      decorated += 1
      let vertices = kit.batches.values.flatMap { $0 }
      XCTAssertGreaterThan(vertices.count,500)
      XCTAssertLessThan(vertices.count,8_000)
      XCTAssertTrue(vertices.allSatisfy { v in
        guard abs(simd_length(v.n)-1) < 0.001 else { return false }
        let point = SIMD2(v.p.x,v.p.z)
        guard site.bounds.contains(point,margin:1.1) else { return false }
        guard v.p.y < home.floorY+RegionalHomes.doorwayHeight else { return true }
        return site.bounds.contains(point,margin:0.12) &&
          !home.ramp.contains(point,margin:0.15) && !home.interior.doorway.contains(point,margin:0.15)
      }, home.id)
    }
    XCTAssertEqual(decorated,14)
  }

  func testStationAndFarmRoofsHavePitchedSurfaces() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    let station = try XCTUnwrap(RegionalAtlas.sites.first { $0.kind == .station })
    var rail = QuarterStreetscape()
    rail.regionalArchitecture(station)
    let canopy = try XCTUnwrap(rail.batches[.metal])
    let roofY = RegionalAtlas.ground(station.center)+station.height
    let pitches = Set(canopy.filter { $0.p.y > roofY && $0.n.y > 0.1 }.map { Int($0.n.x*100) })
    XCTAssertGreaterThan(pitches.count,6)
    var hills = QuarterStreetscape()
    hills.regionalLandmarks()
    let tiles = try XCTUnwrap(hills.batches[.firedBrick])
    for center in RegionalLandmarkPlan.hamlets {
      let local = tiles.filter { simd_distance(SIMD2($0.p.x,$0.p.z),center) < 50 }
      XCTAssertTrue(local.contains { $0.n.y > 0.4 && abs($0.n.x) > 0.4 })
      XCTAssertTrue(local.contains { $0.n.y > 0.4 && abs($0.n.z) > 0.4 })
    }
  }
}

extension RegionalRoofscapeTests {
  func testArcadeAndBothLoadingFacesKeepTheApproachClear() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    var entrance = QuarterStreetscape()
    entrance.stationBay(at:.zero,index:0)
    let name = try XCTUnwrap(entrance.batches[.painted]).filter { $0.p.z > 0.88 && $0.p.y > 4 }
    XCTAssertGreaterThan(name.count,300)
    XCTAssertTrue(entrance.batches.values.joined().allSatisfy { $0.p.y >= 2.4 || $0.p.z <= 0.25 })
    var front = QuarterStreetscape(), rear = QuarterStreetscape()
    front.quayBayFittings(at:.zero,side:1,paint:[0.4,0.2,0.1])
    rear.quayBayFittings(at:.zero,side:-1,paint:[0.4,0.2,0.1])
    let outward = try XCTUnwrap(front.batches[.painted])
    let inward = try XCTUnwrap(rear.batches[.painted])
    XCTAssertEqual(outward.count,inward.count)
    XCTAssertTrue(zip(outward,inward).allSatisfy { a,b in
      a.p == b.p*V4(-1,1,-1,1) && a.n.z > 0 && b.n.z < 0 &&
      a.p.y >= 0 && (a.p.y >= 2.4 || a.p.z <= 0.25)
    })
    for x: Float in [-10,0,10] {
      XCTAssertTrue(outward.contains { abs($0.p.x-x)<0.6 && $0.p.z == 0.241 })
    }
  }
}
