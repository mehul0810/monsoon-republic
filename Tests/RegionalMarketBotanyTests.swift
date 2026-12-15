import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalMarketBotanyTests: XCTestCase {
  func testPlanterBudgetRootsAndWindClearance() throws {
    let z = RegionalAtlas.CoastMarket.planter
    for (index,x) in RegionalAtlas.CoastMarket.bays.enumerated() {
      let ground = RegionalAtlas.surface([x,z])
      var kit = QuarterStreetscape()
      kit.marketBotany(x,index)
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      XCTAssertEqual(kit.batches.count,1)
      XCTAssertEqual(leaves.count,2016)
      XCTAssertLessThanOrEqual(leaves.count,2600)
      let roots = leaves.filter { $0.uv.y == 0 }
      XCTAssertEqual(roots.count,2*(8*6 + 4*3 + 12*5))
      XCTAssertTrue(roots.allSatisfy { abs($0.p.y-ground-0.444) < 0.0001 })
      XCTAssertTrue(leaves.allSatisfy { v in
        let weight = v.uv.y*v.uv.y
        let dx = abs(v.p.x-x), dz = v.p.z-z
        return (0...1).contains(v.uv.x) && (0...1).contains(v.uv.y)
          && v.n.y > 0 && abs(simd_length(v.n)-1) < 0.001
          && v.p.y >= ground+0.44 && v.p.y <= ground+1.21
          && dx+0.14*weight < 2.1 && dx-0.14*weight > 0.18
          && dz-0.056*weight > -0.315 && dz+0.056*weight < 0.71
      })
      for i in stride(from:0,to:leaves.count,by:3) {
        let a = leaves[i].p, b = leaves[i+1].p, c = leaves[i+2].p
        XCTAssertGreaterThan((b.z-a.z)*(c.x-a.x) - (b.x-a.x)*(c.z-a.z),0)
      }
    }
  }
}
