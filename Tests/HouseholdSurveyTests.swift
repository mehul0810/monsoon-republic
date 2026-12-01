import AegisCore
import MonsoonWorld
import simd
@testable import MonsoonApplication
import XCTest

final class HouseholdSurveyTests: XCTestCase {
  func testHouseholdReplayUsesRealControllerAndRevisitsSameWorker() throws {
    let layout = try DistrictLayout.loadRegion()
    var names: [String] = []
    try HouseholdSurvey.run(layout) { _, name in names.append(name) }
    XCTAssertEqual(names, ["household-home-threshold", "household-home-family",
      "household-worker-commute", "household-shop-threshold", "household-worker-at-counter",
      "household-worker-returning", "household-worker-revisit"])
  }
  func testDevWaitsForClearReturnBeforeDeparture() throws {
    let layout = try DistrictLayout.loadRegion()
    let routine = try XCTUnwrap(HouseholdLife.cityResidents.first { $0.routine.person.usesTeaPerformance }?.routine)
    XCTAssertGreaterThan(routine.duration, 0)
    var session = QuarterSession(layout)
    let workClock = (routine.opens + 20 - 270 + 720).truncatingRemainder(dividingBy: 720)
    session.daylightSeconds = workClock
    session.scene.player.position = [10.5, TeaResident.home.y]
    for _ in 0..<500 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(simd_distance(session.dev.position, TeaResident.home), 0.5)
    session.daylightSeconds = (routine.closes - 270 + 720).truncatingRemainder(dividingBy: 720)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(session.devDepartureHeld)
    XCTAssertTrue(session.devAtWork)
    let delay = session.devClockDelay
    session.scene.player.position = session.dev.position + [0.58, 0]
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.devDepartureHeld)
    XCTAssertGreaterThan(session.devClockDelay, delay)
    session.scene.player.position = [8, 11]
    var previous = session.dev.position
    for _ in 0..<1800 {
      session.advance(StreetSimulation.fixedStep)
      let position = session.devAtWork ? session.dev.position :
        session.householdLife.local.first(where: { $0.routine.person.usesTeaPerformance })?.pose.point
      if let position {
        XCTAssertLessThan(simd_distance(previous, position), 0.10)
        previous = position
      }
      if !session.devAtWork { break }
    }
    XCTAssertFalse(session.devDepartureHeld)
    XCTAssertFalse(session.devAtWork)
  }

  func testWorkerYieldsToPlayerThenResumesWithoutJump() throws {
    let routine = try XCTUnwrap(HouseholdLife.cityResidents.first { $0.routine.person.id == "aarti" }?.routine)
    let start = try XCTUnwrap((0..<2876).map { Float($0) * 0.25 }.first { t in
      let a = routine.pose(daylightSeconds: t), b = routine.pose(daylightSeconds: t + 1)
      return a.activity == .goingToWork && b.activity == .goingToWork
        && simd_distance(a.point, b.point) > 1.0
    })
    let first = routine.pose(daylightSeconds: start)
    let player = routine.pose(daylightSeconds: start + 1).point
    let dt = Float(StreetSimulation.fixedStep)
    var life = HouseholdLife()
    life.update(daylightSeconds: start, observer: first.point, player: player, step: dt)
    var previous = first.point
    var stopped = false
    for i in 1...120 {
      life.update(daylightSeconds: start + Float(i) * dt, observer: first.point, player: player, step: dt)
      let actor = try XCTUnwrap(life.local.first { $0.routine.person.id == "aarti" })
      XCTAssertGreaterThanOrEqual(simd_distance(actor.pose.point, player), 0.61)
      XCTAssertLessThan(simd_distance(previous, actor.pose.point), 0.05)
      if actor.pose.speed == 0 { stopped = true }
      previous = actor.pose.point
    }
    XCTAssertTrue(stopped)
    let held = previous
    for i in 121...180 {
      life.update(daylightSeconds: start + Float(i) * dt, observer: first.point, player: nil, step: dt)
      let actor = try XCTUnwrap(life.local.first { $0.routine.person.id == "aarti" })
      XCTAssertLessThan(simd_distance(previous, actor.pose.point), 0.05)
      previous = actor.pose.point
    }
    XCTAssertGreaterThan(simd_distance(previous, held), 0.5)
  }

  func testPlayerCanSeparateFromHouseholdOverlap() throws {
    let layout = try DistrictLayout.loadRegion()
    let routine = try XCTUnwrap(HouseholdLife.cityResidents.first { $0.routine.person.id == "aarti" }?.routine)
    let time = try XCTUnwrap((0..<2880).map { Float($0) * 0.25 }.first { t in
      let p = routine.pose(daylightSeconds: t).point
      return routine.pose(daylightSeconds: t).activity == .goingToWork
        && !layout.pedestrianObstacles.contains { $0.contains(p, margin: 1) }
    })
    let point = routine.pose(daylightSeconds: time).point
    var session = QuarterSession(layout)
    session.daylightSeconds = time
    session.scene.player.position = point + [0.10, 0]
    session.yaw = .pi / 2
    session.facing = session.yaw
    session.input.key(13, pressed: true)
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    session.input.key(13, pressed: false)
    XCTAssertGreaterThan(session.scene.player.position.x - point.x, 0.5)
  }

}
