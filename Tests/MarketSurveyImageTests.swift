import XCTest
@testable import MonsoonApplication

final class MarketSurveyImageTests: XCTestCase {
  func testBlockageIsDetectedEvenWithManyColours() {
    var pixels = (0..<(96*54)).map { UInt32(0xff000000) | UInt32($0) }
    XCTAssertFalse(MarketSurveyImage.showsStreet(pixels, width: 96, height: 54))
    for i in 36..<54 {
      for j in 0..<32 { pixels[i*96+j] = 0xff797578 }
    }
    XCTAssertFalse(MarketSurveyImage.showsStreet(pixels, width: 96, height: 54))
    for i in 36..<54 {
      for j in 64..<96 { pixels[i*96+j] = 0xff797578 }
    }
    XCTAssertTrue(MarketSurveyImage.showsStreet(pixels, width: 96, height: 54))
    XCTAssertFalse(MarketSurveyImage.showsStreet(pixels, width: 96, height: 53))
  }
}
