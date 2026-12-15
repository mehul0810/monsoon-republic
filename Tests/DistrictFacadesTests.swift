import AegisCore
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class DistrictFacadesTests: XCTestCase {
  func testFrontageBudgetAndAvenueClearance() throws {
    var kit = QuarterStreetscape()
    kit.districtFacades(try DistrictLayout.loadQuarterFixture())
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(vertices.count,0)
    XCTAssertLessThanOrEqual(vertices.count,30_000)
    print("Varsha facade vertices",vertices.count)
    for group in kit.batches.values {
      XCTAssertTrue(group.count.isMultiple(of:3))
      for j in stride(from:0,to:group.count-2,by:3) {
        var low = V3(repeating:.infinity)
        var high = -low
        for v in group[j...j+2] {
          XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
          let p = V3(v.p.x,v.p.y,v.p.z)
          low = simd_min(low,p)
          high = simd_max(high,p)
        }
        if low.y < 5 {
          XCTAssertTrue(low.x > 7.9 || high.x < -7.9)
        }
        if low.y < 2.479 {
          XCTAssertGreaterThan(low.x,9.40)
          XCTAssertLessThan(high.x,9.51)
          XCTAssertGreaterThan(low.z,4.60)
          XCTAssertLessThan(high.z,5.5)
        }
        if low.y < 4.75 && low.z < -34.94 && high.z > -35.06 {
          XCTAssertTrue(high.x < 7.86 || low.x > 8.98)
        }
      }
    }
  }

  func testSmallerDistrictOmitsTheAvenueKit() throws {
    var kit = QuarterStreetscape()
    kit.districtFacades(try DistrictLayout.loadBootstrap())
    XCTAssertTrue(kit.batches.isEmpty)
  }
}
