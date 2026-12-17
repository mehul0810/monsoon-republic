import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalMarketVergeTests: XCTestCase {
  func testSectorOwnershipBudgetAndWindClearance() throws {
    var total = 0
    for id in RegionalAtlas.nearby([1184,306]) {
      var kit = QuarterStreetscape()
      kit.marketVerge(id)
      if id.z != 16 || (id.x != 20 && id.x != 21) {
        XCTAssertTrue(kit.batches.isEmpty)
        continue
      }
      let cells = id.x == 20 ? 7 : 4
      let all = kit.batches.values.flatMap { $0 }
      XCTAssertLessThanOrEqual(all.count,4800)
      XCTAssertEqual(kit.batches[.metal]?.count,cells*11*6)
      let lo = max(id.lower.x,1130), hi = min(id.lower.x+RegionalAtlas.sectorSize,1238)
      XCTAssertTrue(all.allSatisfy { v in
        (lo...hi).contains(v.p.x) && v.p.y.isFinite && v.p.z > 305.5 && v.p.z < 309
          && v.n.y > 0 && abs(simd_length(v.n)-1) < 0.001
      })
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      let planted = DenseCoast.enabled && id.x == 20 ? 6 : cells
      XCTAssertEqual(leaves.count,planted*(7*9*6 + 2*8*12))
      XCTAssertTrue(leaves.allSatisfy { v in
        let weight = v.uv.y*v.uv.y
        return (0...1).contains(v.uv.x) && (0...1).contains(v.uv.y)
          && v.p.x-0.14*weight > lo && v.p.x+0.14*weight < hi
          && v.p.z-0.056*weight > 306.22
      })
      let roots = Set(leaves.filter { $0.uv.y == 0 }.map { $0.p })
      XCTAssertEqual(roots.count,planted*9)
      if DenseCoast.enabled {
        // Include the widest part of each leaf and the wind displacement.
        XCTAssertTrue(leaves.allSatisfy { abs($0.p.x - 1193) > 4.4 })
      }
      for root in roots {
        let soil = RegionalAtlas.meshGround([root.x,root.z])
        XCTAssertTrue((0.012...0.019).contains(soil-root.y))
      }
      for i in stride(from:0,to:leaves.count,by:3) {
        let a = leaves[i].p, b = leaves[i+1].p, c = leaves[i+2].p
        XCTAssertGreaterThan((b.z-a.z)*(c.x-a.x) - (b.x-a.x)*(c.z-a.z),0)
      }
      total += all.count
    }
    // One 570-vertex planting span yields to the compact junction.
    XCTAssertEqual(total,DenseCoast.enabled ? 11*660-570 : 11*660)
  }
}
