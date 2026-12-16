import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalInfillTests: XCTestCase {
  func testLotsRespectPathsAndHaveOneOwner() throws {
    let lots = RegionalAtlas.infillBlocks
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(lots.isEmpty)
      return
    }
    print("Residential shells", lots.count)
    XCTAssertLessThanOrEqual(lots.count, 600)
    let layout = try DistrictLayout.loadRegion()
    XCTAssertEqual(Array(layout.buildings.suffix(lots.count)), lots.map(\.bounds))
    for district: RegionalAtlas.Infill.District in [.coast,.station,.fort,.valley] {
      let count = lots.filter { $0.district == district }.count
      print("Neighborhood",district,count)
      XCTAssertGreaterThan(count, 0)
    }
    var seen = Set<RegionalAtlas.Point>()
    for z in 0..<20 {
      for x in 0..<30 {
        let sector = RegionalAtlas.Sector(x,z)
        let blocks = RegionalAtlas.infill(in: sector)
        for b in blocks {
          let q = b.center - sector.lower
          XCTAssertTrue(q.x>=0 && q.y>=0 && q.x<200 && q.y<200)
          XCTAssertTrue(seen.insert(b.center).inserted)
          let radius = simd_distance(b.center,b.bounds.lower)
          XCTAssertGreaterThan(RegionalAtlas.bank(b.center),radius)
          XCTAssertGreaterThan(RegionalAtlas.carriageway(b.center).distance,radius+8)
          XCTAssertFalse(RegionalAtlas.passable(b.center,radius:0.3))
          XCTAssertFalse(RegionalAtlas.passable(b.bounds.lower,radius:0.3))
          XCTAssertFalse(RegionalAtlas.passable(b.bounds.upper,radius:0.3))
          XCTAssertTrue(layout.pedestrianObstacles.contains(b.bounds))
          XCTAssertFalse(RegionalAtlas.sites.contains { $0.bounds.contains(b.center,margin:radius) })
        }
      }
    }
    XCTAssertEqual(seen.count,lots.count)
    for route in RegionalFootways.routes {
      for (a,b) in zip(route.points,route.points.dropFirst()) {
        let v = b-a
        for lot in lots {
          let t = simd_clamp(simd_dot(lot.center-a,v)/max(0.00001,simd_length_squared(v)),0,1)
          XCTAssertGreaterThan(simd_distance(a+v*t,lot.center),simd_distance(lot.bounds.lower,lot.center)+0.5,
                               "\(route.name) intersects \(lot.center)")
        }
      }
    }
    for p in [RegionalAtlas.Point(-3000,-3000),[3000,1000]] {
      _ = RegionalAtlas.passable(p,radius:0)
      XCTAssertFalse(RegionalAtlas.passable(p,radius:-1))
    }
  }

  func testWorldCoverAnchorsAndUpperRelief() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    let building = try XCTUnwrap(RegionalAtlas.infillBlocks.first)
    let anchor = (building.center / 10).rounded(.toNearestOrAwayFromZero) * 10
    XCTAssertLessThan(RegionalGroundCover.sample(anchor),0.65)
    XCTAssertEqual(RegionalGroundCover.sample([Float.nan,0]),1)
    XCTAssertEqual(RegionalGroundCover.sample([0,0]),1)
    var peak: Float = 0
    for z in stride(from:-3000,through:-2100,by:20) {
      for x in stride(from:500,through:3000,by:20) {
        let height = RegionalAtlas.ground([Float(x),Float(z)])
        XCTAssertTrue(height.isFinite)
        peak = max(peak,height)
      }
    }
    print("Upper relief height sample",peak)
    XCTAssertGreaterThan(peak,900)
    XCTAssertLessThan(peak,1650)
  }

  func testClosedShellCountAndNormals() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    var kit = QuarterStreetscape()
    kit.settlementShells()
    let walls = try XCTUnwrap(kit.batches[.limeRender])
    let tagged = walls.filter { $0.uv.x < -4000 }
    XCTAssertEqual(tagged.count,RegionalAtlas.infillBlocks.count*24)
    XCTAssertLessThanOrEqual(kit.batches.values.reduce(0) { $0+$1.count },600*132)
    for (i,b) in RegionalAtlas.infillBlocks.enumerated() {
      for j in 0..<24 {
        let v = tagged[i*24+j]
        let delta = SIMD2(v.p.x,v.p.z)-b.center
        XCTAssertGreaterThan(simd_dot(delta,SIMD2(v.n.x,v.n.z)),0)
        XCTAssertEqual(v.p.y,b.high+3.1*v.uv.y,accuracy:0.0002)
      }
    }
  }
}
