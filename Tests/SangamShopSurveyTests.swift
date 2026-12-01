import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class SangamShopSurveyTests: XCTestCase {
  func testWorkerCommutesGreetsInsideShopAndReturnsHome() throws {
    var frames = [String]()
    try SangamShopSurvey.run(DistrictLayout.loadRegion()) { _, name, _ in frames.append(name) }
    XCTAssertEqual(frames, ["sangam-meera-walking", "sangam-provisions-entrance", "sangam-meera-at-counter", "sangam-venu-shopping", "sangam-meera-home"])
  }
}
