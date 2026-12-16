import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalEcologyTests: XCTestCase {
  func testFloodplainBrushKeepsBothMeshBudgetsAndGroundsBothViews() throws {
    let groups = RegionalGroundCover.scrub
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(groups.isEmpty)
      return
    }
    XCTAssertEqual(groups.count,112)
    var far = [QuarterVertex]()
    RegionalGroundCover.distantScrub(to:&far)
    let count = groups.reduce(0) { $0 + $1.count }
    XCTAssertGreaterThan(count,100)
    XCTAssertEqual(far.count,count*12)
    XCTAssertLessThanOrEqual(far.count,17_472)
    for base in stride(from:0,to:far.count,by:3) {
      let a = far[base].p, b = far[base+1].p, c = far[base+2].p
      let projected = (b.z-a.z)*(c.x-a.x) - (b.x-a.x)*(c.z-a.z)
      XCTAssertGreaterThan(projected,0)
    }
    var offset = 0
    for (i,group) in groups.enumerated() {
      XCTAssertLessThanOrEqual(group.count,13)
      let sector = RegionalAtlas.Sector(7+i%16,i/16)
      var near = QuarterStreetscape()
      RegionalGroundCover.nearScrub(in:sector,to:&near)
      let vertices = near.batches[.districtLeaf,default:[]]
      XCTAssertEqual(vertices.count,96*group.count)
      XCTAssertTrue(vertices.allSatisfy {
        $0.p.y.isFinite && (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y)
      })
      for (j,patch) in group.enumerated() {
        let point = patch.center, local = point-sector.lower
        XCTAssertTrue((18...182).contains(local.x) && (18...182).contains(local.y))
        XCTAssertGreaterThan(RegionalAtlas.bank(point),7)
        XCTAssertGreaterThan(RegionalAtlas.carriageway(point).distance,30)
        XCTAssertFalse(RegionalLandmarkPlan.blocked(point,radius:10))
        XCTAssertFalse(RegionalAtlas.infillBlocks.contains { $0.bounds.contains(point,margin:10) })
        let v = vertices[j*96]
        XCTAssertEqual(v.p.y,RegionalAtlas.meshGround(point)-0.38,accuracy:0.0001)
        XCTAssertEqual(SIMD2(v.p.x,v.p.z),point)
        XCTAssertEqual(far[offset].p.y,RegionalCanopy.backdropHeight(point)-0.38,accuracy:0.0001)
        XCTAssertTrue(far[offset..<(offset+12)].allSatisfy {
          SIMD2($0.uv.x-4000,$0.uv.y) == point
        })
        offset += 12
      }
    }
  }

  func testUpperValleyHasLowShelvesBelowTheHeadwall() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    var shelves = 0
    for z in stride(from:-2480,through:-2050,by:20) {
      for x in stride(from:-940,through:100,by:20) {
        let p = SIMD2(Float(x),Float(z))
        guard (15...50).contains(RegionalAtlas.bank(p)) else { continue }
        let above = RegionalAtlas.ground(p)-RegionalAtlas.waterLevel(p)
        XCTAssertGreaterThan(above,0)
        XCTAssertLessThan(above,48)
        shelves += 1
      }
    }
    XCTAssertGreaterThan(shelves, 35)
    XCTAssertGreaterThan(RegionalAtlas.ground([1990,-2840]),780)
    XCTAssertEqual(RegionalAtlas.ground([2170,420]),RegionalAtlas.berthDeck,accuracy:0.001)
  }
}
