import AegisCore
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class PavementTests: XCTestCase {
  func testJumpLandingAndSquatUseThePlayableInput() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.input.key(49, pressed: true)
    var peak: Float = 0
    for _ in 0..<110 {
      s.advance(1 / 60)
      peak = max(peak, s.jumpHeight)
      if s.jumpHeight > 0 { XCTAssertNil(s.interaction.prompt) }
    }
    XCTAssertGreaterThan(peak, 0.65)
    XCTAssertLessThan(peak, 0.75)
    XCTAssertEqual(s.jumpHeight, 0)
    s.input.key(6, pressed: true)
    s.input.key(13, pressed: true)
    let at = s.scene.player.position
    for _ in 0..<40 { s.advance(1 / 60) }
    XCTAssertEqual(s.squat, 1)
    XCTAssertEqual(s.scene.player.position, at)
    s.focusLost()
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertEqual(s.squat, 0)
    s.scene.player.position = [16, 2.7]
    s.input.key(49, pressed: true)
    for _ in 0..<50 {
      s.advance(1 / 60)
      XCTAssertEqual(s.jumpHeight, 0)
    }
    XCTAssertEqual(s.crouch, 1)
  }

  func testCarPromptIsTheActionThatRuns() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    let car = s.scene.car
    XCTAssertNil(s.interaction.prompt)
    s.scene.player.position = car.position + [1.48, 0]
    XCTAssertEqual(s.interaction.prompt, "E · Enter hatchback")
    s.input.key(14, pressed: true)
    s.advance(1 / 60)
    XCTAssertTrue(s.scene.driving)
    XCTAssertNil(s.interaction.prompt)
    for _ in 0..<300 where s.transfer != nil { s.advance(1 / 60) }
    XCTAssertEqual(s.interaction.prompt, "E · Leave hatchback")
    s.scene.speed = 1
    XCTAssertNil(s.interaction.prompt)
  }

  func testOpposingPedestriansPassYieldWaitAndResume() throws {
    let layout = try DistrictLayout.loadQuarter()
    let car = QuarterSession(layout).scene.car
    var walkers = Array(PavementWalker.initial.prefix(2))
    var passed = false
    var rested = false
    for _ in 0..<2200 {
      for i in walkers.indices {
        let other = walkers[1 - i].position
        walkers[i].advance(1 / 60, player: nil, car: car, other: other)
        XCTAssertTrue((-8.001...19.001).contains(walkers[i].position.y))
        XCTAssertFalse(
          layout.pedestrianObstacles.contains { $0.contains(walkers[i].position, margin: 0.22) })
        rested = rested || walkers[i].wait > 1
      }
      passed = passed || walkers[0].position.y > walkers[1].position.y
      XCTAssertGreaterThan(simd_distance(walkers[0].position, walkers[1].position), 0.9)
    }
    XCTAssertTrue(passed && rested)
    var w = PavementWalker.initial[0]
    let visitor = w.position + [0, 1.1]
    for _ in 0..<150 { w.advance(1 / 60, player: visitor, car: car, other: [-7, 0]) }
    let stop = w.position
    XCTAssertGreaterThan(simd_distance(stop, visitor), 0.7)
    for _ in 0..<60 { w.advance(1 / 60, player: visitor, car: car, other: [-7, 0]) }
    XCTAssertEqual(w.position, stop)
    for _ in 0..<60 { w.advance(1 / 60, player: nil, car: car, other: [-7, 0]) }
    XCTAssertGreaterThan(w.position.y, stop.y + 0.75)
  }
}
