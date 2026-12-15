import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class DistrictCanopyTests: XCTestCase {
  func testRoadFootwayAndEntranceClearance() {
    var kit = QuarterStreetscape()
    kit.districtCanopy()
    let total = kit.batches.values.reduce(0) { $0 + $1.count }
    XCTAssertLessThanOrEqual(total,50_000)
    print("Varsha canopy vertices",total)
    for vertices in kit.batches.values {
      XCTAssertTrue(vertices.count.isMultiple(of:3))
      for i in stride(from:0,to:vertices.count,by:3) {
        let a = vertices[i].p, b = vertices[i+1].p, c = vertices[i+2].p
        let low = simd_min(a,simd_min(b,c))
        let high = simd_max(a,simd_max(b,c))
        XCTAssertGreaterThanOrEqual(low.y,0)
        XCTAssertLessThan(high.y,12)
        XCTAssertEqual(simd_length(vertices[i].n),1,accuracy:0.0001)
        if low.y < 4.5 {
          XCTAssertTrue(high.x < -7.9 || low.x > 7.9)
        }
        if low.y < 2.5 {
          for z in CityPlan.avenueCrossings {
            XCTAssertTrue(high.z < z-4 || low.z > z+4)
          }
          if low.x < 9.46 && high.x > -9.46 {
            // Only storefront containers may occupy the outer paving strip.
            XCTAssertGreaterThan(low.x,8.78)
            XCTAssertLessThan(high.x,9.40)
            XCTAssertTrue(high.z < 4.60 || low.z > 8.95)
          }
        }
      }
    }
  }

  func testLeafWeightsAndDeterministicGeometry() throws {
    var first = QuarterStreetscape(), second = QuarterStreetscape()
    first.districtCanopy()
    second.districtCanopy()
    let leaves = try XCTUnwrap(first.batches[.districtLeaf])
    let replay = try XCTUnwrap(second.batches[.districtLeaf])
    XCTAssertGreaterThan(leaves.count,20_000)
    XCTAssertEqual(leaves.map(\.p),replay.map(\.p))
    XCTAssertEqual(leaves.map(\.tint),replay.map(\.tint))
    XCTAssertTrue(leaves.contains { $0.uv.y == 0 })
    XCTAssertTrue(leaves.contains { $0.uv.y == 1 })
    XCTAssertTrue(leaves.allSatisfy {
      (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y)
        && abs(simd_length($0.n)-1) < 0.0001 && $0.n.y > 0 && $0.tint.y > $0.tint.x
    })
    XCTAssertTrue(leaves.contains { $0.p.y > 5 && $0.p.z < -35 && abs($0.p.x) < 7.9 })
    XCTAssertTrue(leaves.contains { $0.p.y < 1.5 && $0.p.z > 9 })
  }
}
