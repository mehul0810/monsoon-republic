import XCTest
import simd
@testable import MonsoonApplication

final class DistrictDrainageTests: XCTestCase {
  func testGratesStayInGutterAndBelowMarkings() {
    var kit = QuarterStreetscape()
    kit.districtDrainage()
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertEqual(Set(DistrictStudy.drains).count,30)
    XCTAssertEqual(vertices.count,30*14*36)
    for v in vertices {
      XCTAssertTrue((7.01...7.51).contains(abs(v.p.x)))
      XCTAssertLessThan(abs(v.p.z),117)
      XCTAssertLessThan(v.p.y,0.045)
      XCTAssertEqual(simd_length(SIMD3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.0001)
    }
  }

  func testProbeWeatherIncludesWetRoadAfterRainStops() {
    let probes = DistrictStudy.conditions.map { condition in
      var weather = QuarterWeather()
      weather.advance(condition.shower)
      return weather
    }
    XCTAssertEqual(probes.count,5)
    XCTAssertEqual(probes[0].wetness,0)
    XCTAssertGreaterThan(probes[1].cover,0.5)
    XCTAssertEqual(probes[2].rain,1)
    XCTAssertEqual(probes[4].rain,0)
    XCTAssertGreaterThan(probes[4].wetness,0.9)
  }
}
