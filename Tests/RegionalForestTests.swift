import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalForestTests: XCTestCase {
  func testGroveCoverageAndClearance() {
    guard RegionalAtlas.enhanced else { return }
    for center: SIMD2<Float> in [[-410,-1530],[-2400,-1480],[-2110,120],[890,372]] {
      var trees = 0
      for i in -5...5 {
        for j in -5...5 {
          let x = Int(floor(center.x/32))+i, z = Int(floor(center.y/32))+j
          guard let g = RegionalAtlas.tree(cellX:x,cellZ:z) else { continue }
          XCTAssertEqual(RegionalAtlas.tree(cellX:x,cellZ:z)?.center,g.center)
          XCTAssertEqual(Int(floor(g.center.x/32)),x)
          XCTAssertEqual(Int(floor(g.center.y/32)),z)
          XCTAssertGreaterThan(RegionalAtlas.carriageway(g.center).distance,24)
          XCTAssertFalse(RegionalLandmarkPlan.blocked(g.center,radius:8))
          XCTAssertFalse(RegionalAtlas.passable(g.center,radius:0.28))
          trees += 1
        }
      }
      XCTAssertGreaterThan(trees,8)
    }
  }

  func testGroveSectorFoliageIsBoundedAndRooted() {
    let kit = QuarterStreetscape(region:.init(12,7))
    let leaves = kit.batches[.districtLeaf,default:[]]
    XCTAssertEqual(!leaves.isEmpty,RegionalAtlas.enhanced)
    XCTAssertLessThanOrEqual(leaves.count,64*720)
    XCTAssertEqual(leaves.count%720,0)
    for v in leaves {
      XCTAssertTrue(v.p.y.isFinite)
      XCTAssertTrue((0...1).contains(v.uv.y))
      XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
    }
    XCTAssertLessThanOrEqual(kit.batches.values.reduce(0) { $0+$1.count } * MemoryLayout<QuarterVertex>.stride,
                             RegionalGroundWindow<Int>.sectorBytes)
  }
}
