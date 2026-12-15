import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class RegionalDetailTests: XCTestCase {
  func testRapidMatchesBackdropInterpolationAndDownstreamLevel() {
    let top = RegionalAtlas.waterLevel([-290,-2280])
    let bottom = RegionalAtlas.waterLevel([-290,-2240])
    XCTAssertEqual(top-bottom, RegionalAtlas.enhanced ? 12.48 : 0.48, accuracy: 0.0001)
    XCTAssertEqual(bottom,19.76,accuracy:0.0001)
    for step in 1...3 {
      let level = RegionalAtlas.waterLevel([-290,-2280+Float(step)*10])
      XCTAssertEqual(level,top+(bottom-top)*Float(step)/4,accuracy:0.0001)
    }
  }

  func testHorizonVisibilityContinuousAcrossIndependentTileEdges() {
    let west = RegionalTerrainGrid(origin:[1380,-2600],columns:20,rows:20,step:10)
    let east = RegionalTerrainGrid(origin:[1580,-2600],columns:20,rows:20,step:10)
    var minimum: Float = 1
    for z in 0...20 {
      let value = west[20,z].tint.w
      XCTAssertEqual(value,east[0,z].tint.w)
      XCTAssertTrue((0...1).contains(value))
      minimum = min(minimum,value)
    }
    if RegionalAtlas.enhanced { XCTAssertLessThan(minimum,0.999) }
  }
}
