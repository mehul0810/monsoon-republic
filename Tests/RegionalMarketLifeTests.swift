import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalMarketLifeTests: XCTestCase {
  func testShopperPathsAndServiceLoopStayClear() throws {
    let layout = try DistrictLayout.loadRegion()
    for errand in MarketLife.errands {
      for i in 0...80 {
        let p = errand.start+(errand.end-errand.start)*Float(i)/80
        XCTAssertTrue(RegionalAtlas.passable(p,radius:0.33),"Shopper at \(p)")
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p,margin:0.33) })
        XCTAssertGreaterThan(abs(p.y-283),1)
      }
    }
    guard RegionalAtlas.CoastMarket.detailed else { return }
    typealias Car = MarketLife.Car
    var previous = Car.route(0)
    for i in 0...1000 {
      let distance = 2*Car.halfLap*Float(i)/1000
      let (p,f) = Car.route(distance)
      let half = Car.extent(f)
      XCTAssertGreaterThanOrEqual(p.x-half.x,1130)
      XCTAssertLessThanOrEqual(p.x+half.x,1238)
      XCTAssertGreaterThanOrEqual(p.y-half.y,290)
      XCTAssertLessThanOrEqual(p.y+half.y,304)
      XCTAssertLessThan(simd_distance(previous.position,p),0.23)
      XCTAssertGreaterThan(simd_dot(previous.forward,f),0.998)
      if i.isMultiple(of:5) {
        let model = Car(distance:distance).transform
        XCTAssertEqual(simd_determinant(model),1,accuracy:0.001)
        for x: Float in [-0.793,0.793] {
          for z: Float in [-1.26,1.26] {
            let tire = model * SIMD4<Float>(x,0,z,1)
            let contact = SIMD2(tire.x,tire.z)
            XCTAssertTrue(RegionalAtlas.passable(contact,radius:0.15),"Tire at \(contact)")
            XCTAssertEqual(tire.y,RegionalAtlas.surface(contact),accuracy:0.055)
          }
        }
      }
      previous = (p,f)
    }
  }

  func testYieldResumeAndLocalActivation() throws {
    var session = QuarterSession(try DistrictLayout.loadRegion())
    session.scene.player.position = [1184,292]
    session.advance(StreetSimulation.fixedStep)
    var life = session.regionalLife.market
    XCTAssertEqual(life.walkers.count,RegionalAtlas.CoastMarket.detailed ? 4 : 0)
    XCTAssertNil(session.regionalLife.eligible)
    guard RegionalAtlas.CoastMarket.detailed else {
      XCTAssertNil(life.car)
      return
    }
    let initial = try XCTUnwrap(life.car)
    life.step(.nan,scene:session.scene)
    life.step(1,scene:session.scene)
    XCTAssertEqual(life.car?.distance,initial.distance)
    for _ in 0..<480 {
      life.step(1/60,scene:session.scene)
      XCTAssertFalse(life.blocked(session.scene.player.position,half:[0.28,0.28]))
    }
    let stopped = try XCTUnwrap(life.car)
    XCTAssertTrue(stopped.braking)
    XCTAssertEqual(stopped.speed,0)
    XCTAssertGreaterThan(stopped.distance,initial.distance+4)
    XCTAssertTrue(life.blocked(MarketLife.Car.route(stopped.distance).position,half:[0.28,0.28]))
    session.scene.player.position = [1184,283]
    for _ in 0..<180 { life.step(1/60,scene:session.scene) }
    let resumed = try XCTUnwrap(life.car)
    XCTAssertGreaterThan(resumed.speed,3)
    XCTAssertGreaterThan(resumed.distance,stopped.distance+5)
    XCTAssertNotEqual(resumed.wheel,stopped.wheel)
    session.scene.player.position = .zero
    life.step(1/60,scene:session.scene)
    XCTAssertNil(life.car)
    XCTAssertTrue(life.walkers.isEmpty)
  }
}
