import XCTest

@testable import MonsoonApplication

final class QuarterWeatherTests: XCTestCase {
  func testCloudPrecedesShowerAndRoadDriesLast() {
    var w = QuarterWeather()
    XCTAssertEqual(w.cover, 0)
    XCTAssertEqual(w.wetness, 0)
    w.advance(14)
    XCTAssertGreaterThan(w.cover, 0.35)
    XCTAssertEqual(w.rain, 0)
    w.advance(46)
    XCTAssertEqual(w.rain, 1)
    XCTAssertEqual(w.wetness, 1)
    w.advance(45)
    XCTAssertEqual(w.rain, 0)
    XCTAssertGreaterThan(w.wetness, 0.9)
    w.advance(75)
    XCTAssertEqual(w.seconds, 0)
    XCTAssertEqual(w.wetness, 0)
    w.advance(.nan)
    XCTAssertEqual(w.seconds, 0)
  }
}
