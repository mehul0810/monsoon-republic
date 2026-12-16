import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalMarketBehaviourTests: XCTestCase {
  func testBothWindowShoppersTurnAndResumeWithoutMovingTheirStop() {
    for route in MarketLife.errands {
      let duration = simd_distance(route.start,route.end)/route.speed
      for leg in 0...1 {
        let arrival = duration-route.phase + Float(leg)*(duration+route.dwell)
        let middle = arrival+route.dwell/2
        let stopped = route.browsingPose(middle)
        XCTAssertEqual(stopped.position,leg == 0 ? route.end : route.start)
        if route.start.y > 283 {
          XCTAssertEqual(stopped.heading,route.pose(middle).heading)
          continue
        }
        XCTAssertEqual(stopped.heading,0,accuracy:0.001)
        XCTAssertEqual(stopped.pace,0,accuracy:0.001)
        XCTAssertEqual(stopped.velocity,.zero)
        XCTAssertTrue(RegionalAtlas.CoastMarket.bays.contains { abs($0-stopped.position.x)<4.9 })
        var previous = route.browsingPose(arrival-0.5)
        for i in 1...Int((route.dwell+1)*60) {
          let t = arrival-0.5+Float(i)/60
          let next = route.browsingPose(t)
          XCTAssertEqual(next.position,route.pose(t).position)
          XCTAssertLessThan(abs(next.heading-previous.heading),0.04)
          XCTAssertLessThan(abs(next.pace-previous.pace),0.05)
          previous = next
        }
        XCTAssertGreaterThan(simd_length(previous.velocity),0.8)
      }
    }
  }

  func testShopperWaitsThenResumesAtWalkingSpeed() throws {
    guard RegionalAtlas.CoastMarket.showcase else { return }
    var scene = QuarterSession(try DistrictLayout.loadRegion()).scene
    let route = MarketLife.errands[0]
    let start = route.pose(0).position
    scene.player.position = start+[2.5,0]
    var life = MarketLife()
    let dt: Float = 1/60
    var last = start
    for _ in 0..<360 {
      life.step(dt,scene:scene)
      let actor = try XCTUnwrap(life.walkers.first { $0.index == route.mesh })
      XCTAssertLessThanOrEqual(simd_distance(last,actor.pose.position),0.017)
      XCTAssertGreaterThan(simd_distance(scene.player.position,actor.pose.position),0.85)
      last = actor.pose.position
    }
    let waiting = try XCTUnwrap(life.walkers.first { $0.index == route.mesh }).pose
    XCTAssertGreaterThan(last.x,start.x+1)
    XCTAssertEqual(waiting.velocity,.zero)
    XCTAssertEqual(waiting.pace,0)
    life.step(dt,scene:scene)
    XCTAssertEqual(life.walkers.first { $0.index == route.mesh }?.pose.cycle,waiting.cycle)
    scene.player.position.y = 283
    for _ in 0..<120 { life.step(dt,scene:scene) }
    let moving = try XCTUnwrap(life.walkers.first { $0.index == route.mesh }).pose
    XCTAssertGreaterThan(moving.position.x,last.x+1.3)
    XCTAssertGreaterThan(moving.velocity.x,0.85)
    XCTAssertEqual((moving.cycle-waiting.cycle)*RegionalResident.roster[route.mesh].walkCycleDistance,
                   moving.position.x-last.x,accuracy:0.001)
  }

  func testLoopSlowsForBothBendsAndReturnsToCruise() throws {
    guard RegionalAtlas.CoastMarket.detailed else { return }
    var scene = QuarterSession(try DistrictLayout.loadRegion()).scene
    scene.player.position = [1184,283]
    var life = MarketLife()
    var bends = Set<Int>(), exits = Set<Int>()
    var lastSpeed: Float = 3.8
    for _ in 0..<2300 {
      life.step(1/30,scene:scene)
      let car = try XCTUnwrap(life.car)
      let leg = Int(car.distance/MarketLife.Car.halfLap)
      let d = car.distance.truncatingRemainder(dividingBy:MarketLife.Car.halfLap)
      XCTAssertLessThan(abs(car.speed-lastSpeed),0.14)
      if d >= MarketLife.Car.straight {
        bends.insert(leg)
        XCTAssertEqual(car.speed,RegionalAtlas.CoastMarket.showcase ? 2.1 : 3.8,accuracy:0.01)
      } else if (7...10).contains(d) {
        exits.insert(leg)
        XCTAssertEqual(car.speed,3.8,accuracy:0.01)
      }
      lastSpeed = car.speed
    }
    XCTAssertEqual(bends,[0,1])
    XCTAssertEqual(exits,[0,1])
  }
}
