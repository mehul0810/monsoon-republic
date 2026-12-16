import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalMarketEntryTests: XCTestCase {
  func testShopWalkAndReturn() throws {
    typealias Market = RegionalAtlas.CoastMarket
    guard Market.showcase else {
      XCTAssertTrue(Market.openShops.isEmpty)
      XCTAssertNil(Market.floor(at:[1167,276]))
      return
    }
    let layout = try DistrictLayout.loadRegion()
    XCTAssertEqual(Market.openShops,[1167,1178])
    for x in Market.openShops {
      var state = QuarterSession(layout)
      state.scene.player.position = [x,280.1]
      let floor = RegionalAtlas.surface([x,279])
      XCTAssertFalse(RegionalAtlas.passable([x+3.85,276],radius:0.28))
      XCTAssertFalse(RegionalAtlas.passable([x,273],radius:0.28))
      XCTAssertFalse(RegionalAtlas.passable([x+2,279],radius:0.28))
      for target: Float in [274.5,280.1] {
        let heading: Float = target < 279 ? 0 : .pi
        state.look(dx:(heading-state.yaw)/0.0028,dy:0)
        state.input.key(13,pressed:true)
        for _ in 0..<350 {
          if abs(state.scene.player.position.y-target)<0.09 { break }
          state.advance(StreetSimulation.fixedStep)
          let p = state.scene.player.position
          if p.y < 279 {
            XCTAssertEqual(QuarterSession.floor(at:p),floor,accuracy:0.001)
            let camera = QuarterViewpoint.follow(state,occluders:.empty)
            XCTAssertTrue(camera.eye.y.isFinite)
            XCTAssertFalse(Market.blocked([camera.eye.x,camera.eye.z],radius:0))
          }
        }
        state.input.key(13,pressed:false)
        XCTAssertLessThan(abs(state.scene.player.position.y-target),0.12)
      }
      var driver = QuarterSession(layout)
      driver.scene.driving = true
      driver.scene.car = Pose(position:[x,282.9],heading:0)
      driver.input.key(13,pressed:true)
      for _ in 0..<100 { driver.advance(StreetSimulation.fixedStep) }
      XCTAssertGreaterThanOrEqual(driver.scene.car.position.y,281.17)
    }
  }
}
