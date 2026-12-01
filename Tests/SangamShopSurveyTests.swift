import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class SangamShopSurveyTests: XCTestCase {
  func testWorkerCommutesGreetsInsideShopAndReturnsHome() throws {
    var frames = [String]()
    var daylight: [String:(Float,Float,Float)] = [:]
    var views: [String:QuarterViewpoint] = [:]
    try SangamShopSurvey.run(DistrictLayout.loadRegion()) { state, name, view in
      frames.append(name)
      if name.hasPrefix("sangam-shop-") {
        daylight[name] = (state.dusk,state.weather.rain,state.weather.cover)
        views[name] = view
      }
    }
    XCTAssertEqual(frames, [
      "sangam-meera-walking", "sangam-provisions-entrance", "sangam-meera-at-counter",
      "sangam-venu-shopping", "sangam-meera-home",
      "sangam-shop-clear-interior", "sangam-shop-clear-entrance",
      "sangam-shop-rain-interior", "sangam-shop-rain-entrance",
      "sangam-shop-night-interior", "sangam-shop-night-entrance"
    ])
    XCTAssertLessThan(try XCTUnwrap(daylight["sangam-shop-clear-interior"]).0,0.01)
    XCTAssertLessThan(try XCTUnwrap(daylight["sangam-shop-clear-interior"]).1,0.01)
    XCTAssertGreaterThan(try XCTUnwrap(daylight["sangam-shop-rain-interior"]).1,0.99)
    XCTAssertGreaterThan(try XCTUnwrap(daylight["sangam-shop-rain-interior"]).2,0.99)
    XCTAssertGreaterThan(try XCTUnwrap(daylight["sangam-shop-night-interior"]).0,0.99)
    XCTAssertLessThan(try XCTUnwrap(daylight["sangam-shop-night-interior"]).1,0.01)
    for kind in ["interior","entrance"] {
      let first = try XCTUnwrap(views["sangam-shop-clear-\(kind)"])
      for weather in ["rain","night"] {
        let other = try XCTUnwrap(views["sangam-shop-\(weather)-\(kind)"])
        XCTAssertEqual(first.eye,other.eye)
        XCTAssertEqual(first.target,other.target)
      }
    }
  }
}
