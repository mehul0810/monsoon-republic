import XCTest
import simd
@testable import MonsoonApplication

final class MarketPropsTests: XCTestCase {
  func testCookedTinsStayOnBothCounters() throws {
    for silk in [true,false] {
      var kit = QuarterStreetscape()
      kit.marketProps(.zero,silk:silk)
      let metal = try XCTUnwrap(kit.batches[.metal])
      XCTAssertEqual(metal.count,228)
      XCTAssertEqual(try XCTUnwrap(metal.map { $0.p.y }.min()),0.7465,accuracy:0.0001)
      for v in metal {
        XCTAssertTrue((0.74...1.4).contains(silk ? v.p.x : -v.p.x))
        XCTAssertTrue((-6.51 ... -6.20).contains(v.p.z))
        XCTAssertTrue((0.746...0.99).contains(v.p.y))
        XCTAssertEqual(simd_length(v.n),1,accuracy:0.001)
      }
    }
  }
}
