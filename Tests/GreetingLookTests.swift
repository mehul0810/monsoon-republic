import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class GreetingLookTests: XCTestCase {
  private func step(_ s: inout QuarterSession, _ count: Int = 1) {
    for _ in 0..<count { s.advance(StreetSimulation.fixedStep) }
  }

  private func doorway(_ offset: Float) throws -> QuarterSession {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.scene.player.position = [10.4, 6.9]
    for _ in 0..<300 where !s.canGreetDev { step(&s) }
    XCTAssertTrue(s.canGreetDev)
    let toDev = s.dev.position - s.scene.player.position
    s.facing = atan2(toDev.x, -toDev.y) + offset
    s.yaw = s.facing
    step(&s)
    return s
  }

  private func greet(_ s: inout QuarterSession) {
    s.input.key(14, pressed: true)
    step(&s)
    s.input.key(14, pressed: false)
  }

  func testReplyTurnsTowardSpeakerOnEitherSideThenReturnsWithoutMovingPlayerOrCamera() throws {
    for sign: Float in [-1, 1] {
      var s = try doorway(0.75 * sign)
      let start = s.scene.player.position, yaw = s.yaw, pitch = s.pitch
      XCTAssertEqual(s.upperBody.headAngles, .zero)
      greet(&s)
      XCTAssertTrue(s.dev.acknowledged)
      XCTAssertLessThan(abs(s.upperBody.headAngles.x), 0.05)
      step(&s, 35)
      let combinedYaw = 0.55 * s.upperBody.angles.z + s.upperBody.headAngles.x + s.upperBody.ribYaw
      let delta = s.dev.position - start
      let expected = atan2(sin(yaw - atan2(delta.x, -delta.y)), cos(yaw - atan2(delta.x, -delta.y)))
      XCTAssertEqual(combinedYaw, expected, accuracy: 0.035)
      XCTAssertLessThan(s.upperBody.headAngles.y, -0.035, "Dev's pupils are above Kavya's")
      step(&s, 105)
      XCTAssertLessThan(simd_length(s.upperBody.headAngles), 0.001)
      XCTAssertLessThan(abs(s.upperBody.ribYaw), 0.002)
      XCTAssertEqual(s.scene.player.position, start)
      XCTAssertEqual(s.facing, yaw)
      XCTAssertEqual(s.yaw, yaw)
      XCTAssertEqual(s.pitch, pitch)
    }
  }

  func testLookingAwayWalkingAndFocusLossReleaseGreetingEarly() throws {
    var s = try doorway(0.85)
    greet(&s)
    step(&s, 17)
    XCTAssertGreaterThan(s.upperBody.headAngles.x, 0.25)
    var walking = s, unfocused = s
    s.look(dx: 150, dy: 0)
    step(&s, 24)
    XCTAssertLessThan(s.upperBody.headAngles.x, -0.08)
    walking.input.key(13, pressed: true)
    step(&walking, 22)
    XCTAssertLessThan(abs(walking.upperBody.headAngles.x), 0.025)
    unfocused.focusLost()
    step(&unfocused, 20)
    XCTAssertEqual(unfocused.upperBody.headAngles, .zero)

    var behind = try doorway(.pi)
    greet(&behind)
    step(&behind, 24)
    XCTAssertTrue(behind.dev.acknowledged)
    XCTAssertEqual(behind.upperBody.headAngles, .zero)
  }

  func testMouseLookAfterQueuedGreetWinsOnTheSameTick() throws {
    var s = try doorway(0.85)
    s.input.key(14, pressed: true)
    s.look(dx: 150, dy: 0)
    step(&s, 22)
    XCTAssertTrue(s.dev.acknowledged)
    XCTAssertLessThan(s.upperBody.headAngles.x, -0.08)
  }

  func testBusyWalkerReleasesGlanceAtEndOfShortReply() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    let mei = s.walkers[0]
    s.scene.player.position = mei.position + [0, 1.6]
    s.facing = 0.70
    s.yaw = s.facing
    step(&s)
    guard case .greet(.mei) = s.interaction else { return XCTFail("Expected Mei's greeting") }
    greet(&s)
    step(&s, 18)
    XCTAssertTrue(s.event.contains("delivery first"))
    XCTAssertGreaterThan(s.upperBody.headAngles.x, 0.15)
    step(&s, 39)
    XCTAssertLessThan(simd_length(s.upperBody.headAngles), 0.002)
  }

  func testRegionalGreetingLooksDownToShorterSpeaker() throws {
    let layout = try DistrictLayout.loadRegion()
    var s = QuarterSession(layout)
    let i = try XCTUnwrap(RegionalResident.roster.firstIndex { $0.name == "Lin" })
    let person = RegionalResident.roster[i].scheduled(0)
    s.scene.player.position = person.position + Pose(position: .zero, heading: person.heading).forward * 1.4
    s.facing = person.heading + .pi - 0.58
    s.yaw = s.facing
    step(&s)
    guard case .greetRegional(i) = s.interaction else { return XCTFail("Expected Lin's greeting") }
    greet(&s)
    step(&s, 29)
    XCTAssertTrue(s.event.hasPrefix("Lin:"))
    XCTAssertLessThan(s.upperBody.headAngles.x, -0.15)
    XCTAssertGreaterThan(s.upperBody.headAngles.y, 0.02)
  }
}
