import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class NeighborTests: XCTestCase {
  func testWalkFromSpawnMeetsFourResidentsAndLeavesKavyaUnderPlayerControl() throws {
    var seen = [String]()
    try QuarterMotionQA.visitNeighbors(try DistrictLayout.loadQuarter()) { s, _ in
      seen.append(s.event)
      if seen.count <= 5 { XCTAssertNil(s.interaction.prompt) }
      XCTAssertFalse(s.scene.driving)
    }
    XCTAssertEqual(seen.count, 6)
    XCTAssertEqual(seen[4], QuarterAdult.ritu.spaceLine)
    XCTAssertTrue(seen[0].contains("delivery"))
    XCTAssertTrue(seen[1].contains("chai"))
    XCTAssertTrue(seen[2].contains("urn"))
    XCTAssertTrue(seen[3].contains("ticket") || seen[3].contains("queue"))
    XCTAssertEqual(Set(QuarterAdult.allCases.map(\.routine)).count, 5)
    XCTAssertEqual(QuarterCityClock(seconds: 0).display, "09:00")
    XCTAssertEqual(QuarterCityClock(seconds: 360).display, "21:00")
  }

  func testPassSprintBriefBumpAndRepeatedEncroachment() {
    let dt: Float = 1 / 60
    for adult in [QuarterAdult.mei, .amara, .ritu, .dev] {
      var e = NeighborEncounter()
      func visit(
        _ n: Int, _ offset: SIMD2<Float>, _ v: SIMD2<Float>, press: Bool = false,
        visible: Bool = true
      ) -> Int {
        var count = 0
        for _ in 0..<n {
          if e.observe(
            dt, adult: adult, visible: visible, offset: offset, velocity: v,
            walkingToward: press, heading: 0)
          {
            count += 1
          }
        }
        return count
      }
      XCTAssertEqual(visit(36, [1.5, 0], [-5.5, 0]), 0)
      XCTAssertEqual(visit(180, [1.5, 0], .zero), 0)
      XCTAssertEqual(visit(12, [0.8, 0], [-2.25, 0]), 0)
      XCTAssertEqual(visit(360, [0.8, 0], .zero), 0)
      XCTAssertEqual(visit(300, [0.8, 0], [-1, 0], press: true, visible: false), 0)
      var warnings = 0
      for _ in 0..<5 {
        warnings += visit(62, [0.75, 0], [-1, 0], press: true)
        warnings += visit(15, [1.43, 0], .zero)
      }
      XCTAssertEqual(warnings, 1)
      XCTAssertTrue(e.needsSpace)
      XCTAssertEqual(visit(720, [0.8, 0], .zero, press: true), 0)
      XCTAssertEqual(visit(155, [3.5, 0], .zero), 0)
      XCTAssertFalse(e.needsSpace)
      XCTAssertEqual(e.pressure, 0)
    }
  }
  func testPacingRequiresSustainedVisibleTravelAndSchedulesRunWithoutKavya() throws {
    let dt: Float = 1 / 60
    var friend = NeighborEncounter()
    var notices = 0
    for frame in 0..<900 {
      if friend.observe(
        dt, adult: .amara, visible: true, offset: [1.20, 0],
        velocity: [0, -1.08], walkingToward: false, heading: 0)
      {
        notices += 1
        XCTAssertGreaterThan(frame, 450)
      }
    }
    XCTAssertEqual(notices, 1)
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.daylightSeconds = 89.95  // Two real-time city minutes per second, just before noon.
    for _ in 0..<160 { s.advance(1 / 60) }
    XCTAssertNotEqual(s.dev.phase, .seated)
    XCTAssertGreaterThan(s.dev.stride, 0.5)
    let ritu = s.walkers[2].position
    for _ in 0..<500 { s.advance(1 / 60) }
    XCTAssertGreaterThan(simd_distance(s.walkers[2].position, ritu), 1)
    XCTAssertEqual(s.scene.player.position, s.layout.playerStart)
  }

  func testIdleArrivalAndReturnToInterruptedTicketErrand() throws {
    let layout = try DistrictLayout.loadQuarter()
    var idle = QuarterSession(layout)
    for _ in 0..<2400 where !idle.walkers[2].northbound { idle.advance(1 / 60) }
    XCTAssertEqual(idle.scene.player.position, layout.playerStart)
    XCTAssertEqual(idle.walkers[2].position.y, -11.8, accuracy: 0.001)
    XCTAssertGreaterThan(idle.walkers[2].wait, 13)
    XCTAssertGreaterThan(idle.cityClock.minute, 540)

    var interruptedDirection: Bool?
    var completed = false
    try QuarterMotionQA.visitNeighbors(layout) { state, label in
      if label == "neighbor-ritu" { interruptedDirection = state.walkers[2].northbound }
      guard label == "neighbor-ritu-space" else { return }
      var s = state
      let prior = try XCTUnwrap(interruptedDirection)
      XCTAssertTrue(s.encounters[QuarterAdult.ritu.rawValue].needsSpace)
      XCTAssertEqual(s.walkers[2].northbound, prior)
      XCTAssertGreaterThan(abs(s.walkers[2].position.y - (prior ? -23.8 : -11.8)), 0.05)
      // Back away from her actual position, keeping the approach to the ticket counter clear.
      let delta = s.walkers[2].position - s.scene.player.position
      s.look(dx: (atan2(delta.x, -delta.y) - s.yaw) / 0.0028, dy: 0)
      s.input.key(1, pressed: true)
      for _ in 0..<115 { s.advance(1 / 60) }
      s.input.key(1, pressed: false)
      for _ in 0..<15 { s.advance(1 / 60) }
      let visitor = s.scene.player.position
      for _ in 0..<2600 where s.walkers[2].northbound == prior { s.advance(1 / 60) }
      XCTAssertEqual(s.walkers[2].position.y, prior ? -23.8 : -11.8, accuracy: 0.001)
      XCTAssertGreaterThan(s.walkers[2].wait, 0)
      for _ in 0..<150 { s.advance(1 / 60) }
      XCTAssertFalse(s.encounters[QuarterAdult.ritu.rawValue].needsSpace)
      XCTAssertEqual(s.scene.player.position, visitor)
      completed = true
    }
    XCTAssertTrue(completed)
  }

  func testRituPlaysHerOwnFloorAlignedWalkStream() throws {
    let mesh = try DistrictDecoration.authoredMesh("ritu")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("ritu", extension: "poses"))
    let n = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + 24 * n * 12)
    guard data.count == 16 + 24 * n * 12 else { return }
    let forwardTravel = data.withUnsafeBytes { raw -> Float in
      func axis(_ pose: Int, _ vertex: Int, _ axis: Int) -> Int {
        Int(
          raw.loadUnaligned(
            fromByteOffset: 16 + (pose * n + vertex) * 12 + axis * 2, as: Int16.self))
      }
      var longest: Float = 0
      for pose in 0..<24 {
        XCTAssertEqual((0..<n).map { axis(pose, $0, 1) }.min(), 0)
      }
      for i in 0..<n where axis(0, i, 1) < 85 {
        longest = max(longest, Float(abs(axis(15, i, 2) - axis(21, i, 2))) / 1000)
      }
      return longest
    }
    XCTAssertGreaterThan(forwardTravel, 0.23)
  }

  func testClosedFrontageAndOpenThresholdGiveDifferentSightlines() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.walkers[0].position = [9.0, 4]
    s.walkers[0].heading = .pi / 2
    s.scene.player.position = [10.2, 4]
    XCTAssertNil(s.interaction.prompt)
    s.walkers[0].position.y = 7
    s.scene.player.position.y = 7
    XCTAssertEqual(s.interaction.prompt, "E · Greet Mei")
  }
}
