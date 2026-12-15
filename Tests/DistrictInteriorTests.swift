import AegisCore
import simd
import XCTest

@testable import MonsoonApplication

final class DistrictInteriorTests: XCTestCase {
  func testBakeryDressingStaysOnSlabAndClearOfUrn() {
    var kit = QuarterStreetscape()
    kit.districtInterior()
    let slab = QuarterSession.serviceCounter
    let wall: Float = 22 - StreetInterior.wallThickness
    XCTAssertLessThanOrEqual(kit.batches.values.reduce(0) { $0+$1.count },22_000)
    XCTAssertFalse(kit.batches[.lampDiffuser,default:[]].isEmpty)
    XCTAssertFalse(kit.batches[.tapLever,default:[]].isEmpty)
    for (finish,batch) in kit.batches {
      XCTAssertTrue(batch.count.isMultiple(of:3))
      for i in stride(from:0,to:batch.count-2,by:3) {
        var low = V3(repeating:.infinity)
        var high = -low
        for v in batch[i...i+2] {
          let p = V3(v.p.x,v.p.y,v.p.z)
          XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite)
          XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
          low = simd_min(low,p)
          high = simd_max(high,p)
        }
        XCTAssertGreaterThanOrEqual(low.y,1.0049)
        XCTAssertLessThanOrEqual(high.y,3.4)
        if finish == .tapLever {
          XCTAssertGreaterThan(low.x,19.615)
          XCTAssertLessThan(high.x,19.68)
          XCTAssertGreaterThan(low.y,1.27)
          XCTAssertLessThan(high.y,1.33)
          XCTAssertGreaterThan(low.z,4.22)
          XCTAssertLessThan(high.z,4.28)
        } else if high.x > slab.upper.x {
          XCTAssertGreaterThanOrEqual(low.x,wall-0.025)
          XCTAssertLessThanOrEqual(high.x,wall+0.0001)
          XCTAssertGreaterThan(low.z,0.5)
          XCTAssertLessThan(high.z,2.1)
        } else {
          XCTAssertGreaterThanOrEqual(low.x,slab.lower.x)
          XCTAssertGreaterThanOrEqual(low.z,slab.lower.y)
          XCTAssertLessThanOrEqual(high.z,slab.upper.y)
          XCTAssertTrue(high.z <= 3.0 || low.z >= 6.25 || low.y >= 2.5)
        }
      }
    }
  }

  func testThumbPadTravelsWithTapWithoutStrikingCup() throws {
    var kit = QuarterStreetscape()
    kit.districtInterior()
    let grip = try XCTUnwrap(kit.batches[.tapLever])
    // Match the quarter vertex shader's existing 0.28 radian travel.
    for v in grip {
      let x = v.p.x-19.71, y = v.p.y-1.16
      for step in 0...8 {
        let angle = Float(step)*0.035
        let height = 1.16+x*sin(angle)+y*cos(angle)
        XCTAssertGreaterThan(height,1.20)
        if step == 8 {
          XCTAssertLessThan(19.71+x*cos(angle)-y*sin(angle),v.p.x-0.025)
        }
      }
    }
  }
}
