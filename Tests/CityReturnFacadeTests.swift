import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class CityReturnFacadeTests: XCTestCase {
  func testStableVariationAndBoundedGeometry() {
    var profiles = Set<String>()
    var shades = 0
    for i in 0..<60 {
      for floor in 1...4 {
        for side: Float in [-1,1] {
          let detail = CityReturnFacade.detail(building:i,floor:floor,bay:2,sign:side)
          XCTAssertEqual(detail, CityReturnFacade.detail(building:i,floor:floor,bay:2,sign:side))
          XCTAssertTrue((0.24...0.4).contains(detail.hoodDepth))
          XCTAssertTrue((0.11...0.2).contains(detail.sillDepth))
          XCTAssertTrue((0...0.6).contains(detail.shadeDrop))
          if detail.shadeDrop > 0 { shades += 1 }
          profiles.insert("\(detail.hoodDepth),\(detail.sillDepth),\(detail.shadeDrop),\(detail.tint)")
          var kit = QuarterStreetscape()
          kit.residentialReturnBay(wallX:20,centerY:5.03,centerZ:-4,sign:side,building:i,floor:floor,bay:2)
          let vertices = kit.batches.values.flatMap { $0 }
          XCTAssertEqual(vertices.count, detail.shadeDrop > 0 ? 144 : 108)
          XCTAssertTrue(vertices.allSatisfy { v in
            (-0.001...0.45).contains((v.p.x-20)*side) && v.p.y>3.5 &&
              abs(v.p.z+4) <= 1.21 && (0..<3).allSatisfy { v.n[$0].isFinite }
          })
        }
      }
    }
    XCTAssertGreaterThan(profiles.count,20)
    XCTAssertGreaterThan(shades,30)
    XCTAssertLessThan(shades,240)
  }

  func testGroundFloorAndInvalidSideStayUntouched() {
    var kit = QuarterStreetscape()
    kit.residentialReturnBay(wallX:10,centerY:1.85,centerZ:0,sign:1,building:1,floor:0,bay:0)
    kit.residentialReturnBay(wallX:10,centerY:5.03,centerZ:0,sign:0,building:1,floor:1,bay:0)
    XCTAssertTrue(kit.batches.isEmpty)
  }
}
