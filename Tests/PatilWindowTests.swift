import AegisCore
import MonsoonWorld
import simd
@testable import MonsoonApplication
import XCTest

final class PatilWindowTests: XCTestCase {
  func testWindowHasRealApertureWithCollisionAndCanOnlyBeOperatedInside() throws {
    let room = PatilWindow.room
    let plan = try XCTUnwrap(room.lotIndex)
    let wall = try XCTUnwrap(room.interior.streetFacingWalls.first {
      $0.contains([PatilWindow.center.x,PatilWindow.center.y-0.1])
    })
    let pieces = try XCTUnwrap(PatilWindow.wallPieces(for:wall,height:3.18))
    XCTAssertEqual(pieces.count,4)
    let opening = PatilWindow.center - [0,0.1]
    XCTAssertTrue(wall.contains(opening))
    XCTAssertFalse(pieces.contains { $0.0.contains(opening) && $0.1 < 1.7 && $0.2 > 1.7 })
    var scenery = QuarterStreetscape()
    scenery.frontage(CityPlan.lots[plan],index:plan)
    let glass = try XCTUnwrap(scenery.batches[.displayGlass])
    XCTAssertEqual(glass.count,6)
    XCTAssertTrue(glass.allSatisfy { abs($0.p.z - (PatilWindow.center.y-0.17)) < 0.001 })
    XCTAssertTrue(PatilWindow.reachable(from:PatilWindow.interactionPoint,facing:[0,1]))
    XCTAssertFalse(PatilWindow.reachable(from:PatilWindow.interactionPoint,facing:[0,-1]))
    XCTAssertFalse(PatilWindow.reachable(from:PatilWindow.center+[0,0.5],facing:[0,-1]))
  }

  func testNativeInputClosesAndReopensAfterLeavingThePatilHome() throws {
    let layout = try DistrictLayout.loadRegion()
    var frames: [String] = []
    try PatilWindowSurvey.run(layout) { state,name in
      frames.append(name)
      XCTAssertEqual(state.blindDown,name == "patil-blind-lowered")
    }
    XCTAssertEqual(frames,["patil-street","patil-living-area","patil-blind-raised",
                          "patil-blind-lowered","patil-blind-reopened"])
  }
}
