import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalSeafrontTests: XCTestCase {
  func testDetachedMoleClearsBerthAndLaunch() throws {
    var kit = QuarterStreetscape()
    kit.regionalSeafront()
    let count = kit.batches.values.reduce(0) { $0 + $1.count }
    XCTAssertLessThanOrEqual(count,45_000)
    XCTAssertGreaterThan(count,18_000)
    print("Sagar outer mole vertices",count)
    for batch in kit.batches.values {
      XCTAssertTrue(batch.count.isMultiple(of:3))
      for i in stride(from:0,to:batch.count,by:3) {
        let a = batch[i].p, b = batch[i+1].p, c = batch[i+2].p
        let lo = simd_min(a,simd_min(b,c))
        let hi = simd_max(a,simd_max(b,c))
        // Entire triangle east of the ferry, below the shoreline and
        // within the existing harbour-water material coverage.
        XCTAssertGreaterThan(lo.x,2195)
        XCTAssertLessThan(hi.x,2314)
        XCTAssertGreaterThan(lo.z,460)
        XCTAssertLessThan(hi.z,556)
        XCTAssertGreaterThanOrEqual(lo.y,-12.51)
        XCTAssertLessThan(hi.y,26)
        XCTAssertLessThan(RegionalAtlas.bank([lo.x,lo.z]),-10)
        XCTAssertEqual(simd_length(batch[i].n),1,accuracy:0.0001)
      }
    }
    let lantern = try XCTUnwrap(kit.batches[.lampDiffuser])
    XCTAssertFalse(lantern.isEmpty)
    XCTAssertTrue(lantern.allSatisfy {
      abs($0.p.x-2204) < 1.71 && abs($0.p.z-546) < 1.71 && $0.p.y > 20
    })
    for x: Float in [2241,2274] {
      let hull = try XCTUnwrap(kit.batches[.painted]).filter {
        abs($0.p.x-x) < 9 && abs($0.p.z-(x == 2241 ? 506 : 522)) < 3
      }
      XCTAssertTrue(hull.contains { $0.p.y < -4 })
      XCTAssertTrue(hull.contains { $0.p.y > -3 })
    }
  }
}
