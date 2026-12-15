import simd
import XCTest
@testable import MonsoonApplication

final class TeaServicePropsTests: XCTestCase {
  func testCounterAndShelfPropsStayWithinTheFurnitureAndClearTheServicePose() {
    var kit = QuarterStreetscape()
    kit.teaServiceProps()
    let props = kit.batches.values.flatMap { $0 }
    XCTAssertFalse(props.isEmpty)
    XCTAssertLessThanOrEqual(props.count,14000)
    print("Tea service props vertices",props.count)
    var counter = 0, upper = 0, lower = 0
    for v in props {
      let p = v.p
      XCTAssertTrue((2.52...8.56).contains(p.z))
      XCTAssertEqual(simd_length(V3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.0001)
      if p.x < 21 {
        counter += 1
        XCTAssertTrue((19.615...20.405).contains(p.x))
        XCTAssertTrue((1.005...1.24).contains(p.y))
        XCTAssertGreaterThan(p.z,4.54)
        for z: Float in [5.04,5.39] {
          XCTAssertGreaterThan(simd_length(SIMD2(p.x-20.01,p.z-z)),0.111)
        }
      } else {
        XCTAssertTrue((21.475...21.73).contains(p.x))
        if p.y > 2 {
          upper += 1
          XCTAssertTrue((2.2435...2.46).contains(p.y))
          for z: Float in [3.01,5.02,7.62] { XCTAssertGreaterThan(abs(p.z-z),0.235) }
        } else {
          lower += 1
          XCTAssertTrue((1.4635...1.60).contains(p.y))
          for z: Float in [3.11,3.39,3.66,4.44,4.75,5.53,5.76,6.48,6.77,7.74] {
            XCTAssertGreaterThan(abs(p.z-z),0.12)
          }
        }
      }
    }
    XCTAssertGreaterThan(min(counter,lower,upper),0)
    for batch in kit.batches.values {
      XCTAssertEqual(batch.count % 3,0)
      for i in stride(from:0,to:batch.count-2,by:3) {
        let a = batch[i+1].p-batch[i].p, b = batch[i+2].p-batch[i].p
        let area = simd_cross(V3(a.x,a.y,a.z),V3(b.x,b.y,b.z))
        XCTAssertGreaterThan(simd_length_squared(area),1e-14)
      }
    }
  }
}
