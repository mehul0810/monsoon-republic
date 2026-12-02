import AegisCore
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowActivitiesTests: XCTestCase {
  private func home() -> QuarterSession {
    QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
  }

  private func pressE(_ session: inout QuarterSession) {
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(14, pressed: false)
  }

  private func waitForBasin(_ session: inout QuarterSession) {
    for _ in 0..<180 {
      if session.bungalowActivities.washSeconds > 0 { return }
      session.advance(StreetSimulation.fixedStep)
    }
  }

  func testEachFixtureTriggersFromItsApproachAndIgnoresFacingAway() throws {
    XCTAssertEqual(Set(BungalowQA.fixtureViews.map(\.fixture)), Set(BungalowActivities.Fixture.allCases))
    for shot in BungalowQA.fixtureViews {
      var session = home()
      BungalowQA.face(shot.fixture, from: shot.approach, in: &session)
      XCTAssertFalse(session.layout.pedestrianObstacles.contains { $0.contains(shot.approach, margin: 0.28) })
      session.yaw += .pi
      pressE(&session)
      XCTAssertEqual(session.bungalowActivities.action(for: shot.fixture), home().bungalowActivities.action(for: shot.fixture))
      BungalowQA.face(shot.fixture, from: shot.approach, in: &session)
      guard case .bungalowFixture(let selected, let action) = session.interaction else {
        XCTFail("No fixture prompt for \(shot.fixture) at \(shot.approach)")
        continue
      }
      XCTAssertEqual(selected, shot.fixture)
      pressE(&session)
      if selected == .basin { waitForBasin(&session) }
      let state = session.bungalowActivities
      XCTAssertNotEqual(state.action(for: selected), action)
      if let index = selected.lightIndex {
        for room in 0..<4 { XCTAssertEqual(state.lights[room], room == index ? 0 : 1) }
      }
      // Reset clears the timed and toggled object states together.
      session.input.key(15, pressed: true)
      session.advance(StreetSimulation.fixedStep)
      XCTAssertEqual(session.bungalowActivities.action(for: selected), action)
    }
  }

  func testTimedActionsFinishAndCookingCanBeCanceled() throws {
    var session = home()
    func approach(_ fixture: BungalowActivities.Fixture) throws {
      let shot = try XCTUnwrap(BungalowQA.fixtureViews.first { $0.fixture == fixture })
      BungalowQA.face(fixture, from: shot.approach, in: &session)
      guard case .bungalowFixture(fixture, _) = session.interaction else { return XCTFail("Wrong fixture at \(shot.approach)") }
    }
    try approach(.cooktop)
    pressE(&session)
    XCTAssertEqual(session.bungalowActivities.cooking, .heating)
    pressE(&session)
    XCTAssertEqual(session.bungalowActivities.cooking, .ready)
    pressE(&session)
    for _ in 0..<330 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.bungalowActivities.cooking, .cooked)
    pressE(&session)
    XCTAssertEqual(session.bungalowActivities.cooking, .ready)
    for fixture: BungalowActivities.Fixture in [.basin, .toilet] {
      try approach(fixture)
      let action = try XCTUnwrap(session.bungalowActivities.action(for: fixture))
      pressE(&session)
      if fixture == .basin { waitForBasin(&session) }
      XCTAssertNil(session.bungalowActivities.action(for: fixture))
      for _ in 0..<190 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(session.bungalowActivities.action(for: fixture), action)
    }
  }

  func testPartitionAndOuterWallPreventFixtureUse() {
    let mainHall: SIMD2<Float> = [49.20,-0.44]
    let delta = BungalowActivities.Fixture.television.point - mainHall
    XCTAssertNil(BungalowActivities.candidate(player: mainHall, yaw: atan2(delta.x,-delta.y), doors: BungalowDoors()))
    // The rear of the wardrobe cannot be used through its cabinet.
    XCTAssertNil(BungalowActivities.candidate(player:[44.5,2.4],yaw:.pi,doors:BungalowDoors()))
  }
}
