import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalSilhouetteTests: XCTestCase {
  func testOrchardFansAndRushesRetainTheirAnchors() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    var grove: RegionalAtlas.Grove?
    for z in -55 ... -45 where grove == nil {
      for x in -22 ... -7 where grove == nil {
        grove = RegionalAtlas.tree(cellX:x,cellZ:z)
      }
    }
    let tree = RegionalCanopy(try XCTUnwrap(grove))
    var kit = QuarterStreetscape()
    tree.appendNear(to:&kit)
    let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
    XCTAssertEqual(leaves.count,720)
    for leader in 0..<6 {
      // A hollow rim of six fans around the secondary crown.
      let start = leader*120+60+24
      let hub = leaves[start].p
      var tips = Set<SIMD4<Float>>()
      for blade in stride(from:start,to:start+36,by:6) {
        XCTAssertEqual(leaves[blade].p,hub)
        XCTAssertEqual(leaves[blade+3].p,hub)
        XCTAssertEqual(leaves[blade+2].p,leaves[blade+4].p)
        XCTAssertLessThan(leaves[blade+2].p.y,hub.y)
        tips.insert(leaves[blade+2].p)
      }
      XCTAssertEqual(tips.count,6)
    }
    let patch = try XCTUnwrap(RegionalGroundCover.scrub.lazy.compactMap { $0.first }.first)
    var rushes = [QuarterVertex]()
    patch.append(to:&rushes,distant:false)
    XCTAssertEqual(rushes.count,96)
    let anchor = rushes[0].p
    for k in stride(from:48,to:96,by:6) {
      XCTAssertEqual(rushes[k].p,anchor)
      XCTAssertEqual(rushes[k+3].p,anchor)
      XCTAssertEqual(rushes[k+2].p,rushes[k+4].p)
      XCTAssertGreaterThan(rushes[k+2].p.y,anchor.y+0.38)
    }
  }

  func testRoofSilhouettesAndStreamedFittingsStayWithinTheirLots() throws {
    var shells = QuarterStreetscape()
    shells.settlementShells()
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(shells.batches.isEmpty)
      return
    }
    let roofs = try XCTUnwrap(shells.batches[.firedBrick])
    var offset = 0
    var forms = Set<Int>()
    for lot in RegionalAtlas.infillBlocks {
      let pitched = lot.district == .valley || (lot.district == .station && lot.seed%3 == 1)
      if pitched {
        let count = lot.seed & 1 == 0 ? 12 : 18
        forms.insert(count)
        let roof = roofs[offset..<(offset+count)]
        XCTAssertTrue(roof.allSatisfy {
          $0.n.y > 0.7 && lot.bounds.contains([$0.p.x,$0.p.z],margin:0.45)
        })
        XCTAssertLessThan(try XCTUnwrap(roof.map { $0.p.y }.min()),lot.roof)
        XCTAssertGreaterThan(try XCTUnwrap(roof.map { $0.p.y }.max()),lot.roof+1)
        offset += count
      }
      var kit = QuarterStreetscape()
      kit.regionalInfill(lot)
      let cap = kit.batches[.metal,default:[]].filter { $0.p.y > lot.roof }
      XCTAssertEqual(cap.count,pitched ? 0 : 24)
      XCTAssertTrue(cap.allSatisfy {
        $0.n.y == 1 && lot.bounds.contains([$0.p.x,$0.p.z])
      })
      let fittings = kit.batches.values.joined()
      XCTAssertTrue(fittings.allSatisfy { $0.p.y > lot.high+2.4 })
      XCTAssertLessThanOrEqual(fittings.count,72+144*(lot.floors-1))
    }
    XCTAssertEqual(forms,[12,18])
    XCTAssertEqual(offset,roofs.count)
  }
}
