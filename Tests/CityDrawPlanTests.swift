import AegisCore
import XCTest
import simd
@testable import MonsoonApplication

final class CityDrawPlanTests: XCTestCase {
  func testConsecutiveRangesShareDrawsAndPreserveTriangleOrder() throws {
    let size = CityDrawPlan.batch
    let inside = try XCTUnwrap(StaticClipBounds(minimum:[-0.3,-0.2,0.3],maximum:[0,0.4,0.8]))
    let behind = try XCTUnwrap(StaticClipBounds(minimum:[-0.4,0,-2],maximum:[0.4,0.4,-1]))
    let planes = try XCTUnwrap(StaticClipPlanes(worldToClip:matrix_identity_float4x4))
    for mask: Int in 0..<128 {
      let count = 6*size+9
      let plan = try XCTUnwrap(CityDrawPlan(count:count,active:true) { range in
        (mask & (1 << (range.lowerBound/size))) == 0 ? inside : behind
      })
      var actual = [Int]()
      var last = -1
      let result = plan.encode(planes) { start,count in
        XCTAssertGreaterThan(start,last)
        XCTAssertTrue(start.isMultiple(of:3) && count.isMultiple(of:3) && count>0)
        last = start+count
        actual.append(contentsOf:stride(from:start,to:last,by:3))
      }
      let expected = stride(from:0,to:count,by:3).filter { (mask & (1 << ($0/size))) == 0 }
      XCTAssertEqual(actual,expected)
      XCTAssertEqual(result.skipped,mask.nonzeroBitCount)
      XCTAssertEqual(result.submittedVertices,expected.count*3)
      XCTAssertEqual(result.submittedVertices+result.avoidedVertices,count)
    }
  }

  func testUnknownBoundsAndInvalidCamerasKeepGeometry() throws {
    let size = CityDrawPlan.batch
    XCTAssertNil(CityDrawPlan(count:2,active:true) { _ in nil })
    XCTAssertNil(CityDrawPlan(count:4097*size,active:true) { _ in XCTFail(); return nil })
    for enabled in [false,true] {
      let plan = try XCTUnwrap(CityDrawPlan(count:size+3,active:enabled) { _ in
        XCTAssertTrue(enabled)
        return nil
      })
      for planes in [nil,StaticClipPlanes(worldToClip:matrix_identity_float4x4)] {
        let report = plan.encode(planes) { start,count in
          XCTAssertEqual(start,0)
          XCTAssertEqual(count,size+3)
        }
        XCTAssertEqual(report.draws,1)
        XCTAssertEqual(report.avoidedVertices,0)
      }
    }
  }
}
