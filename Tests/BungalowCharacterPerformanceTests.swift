import AegisCore
import MonsoonWorld
import MonsoonAssets
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowCharacterPerformanceTests: XCTestCase {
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

  func testLocomotionTracksActualVelocityAndPosture() {
    var performance = BungalowCharacterPerformance()
    func update(_ velocity: SIMD2<Float>, crouch: Float = 0, squat: Float = 0, jump: Float = 0) {
      performance.advance(1 / 60, velocity: velocity, facing: 0, crouch: crouch,
                          squat: squat, jumpPhase: jump, interrupted: false)
    }
    update(.zero)
    XCTAssertEqual(performance.clip, .idle)
    update([0,-1.58]); XCTAssertEqual(performance.clip, .walk)
    update([0,-2.2]); XCTAssertEqual(performance.clip, .jog)
    update([0,-3.35]); XCTAssertEqual(performance.clip, .run)
    update([0,-5.2]); XCTAssertEqual(performance.clip, .sprint)
    update([0,1]); XCTAssertEqual(performance.clip, .back)
    update([-1,0]); XCTAssertEqual(performance.clip, .left)
    update([1,0]); XCTAssertEqual(performance.clip, .right)
    update(.zero, crouch: 1); XCTAssertEqual(performance.clip, .crouch)
    update(.zero, crouch: 1, squat: 1); XCTAssertEqual(performance.clip, .squat)
    update(.zero, jump: 0.5)
    XCTAssertEqual(performance.clip, .jump)
    XCTAssertEqual(performance.time, 1.625 / 2, accuracy: 0.001)
  }

  func testGaitPhaseUsesTravelDistanceWithoutMinimumPlaybackRate() {
    func walked(_ velocity: Float, steps: Int) -> BungalowCharacterPerformance {
      var performance = BungalowCharacterPerformance()
      for _ in 0..<steps {
        performance.advance(0.1, velocity: [0,-velocity], facing: 0, crouch: 0,
                            squat: 0, jumpPhase: 0, interrupted: false)
      }
      return performance
    }
    let normal = walked(1.15, steps: 10)
    let slow = walked(0.575, steps: 20)
    XCTAssertEqual(normal.clip, .walk)
    XCTAssertEqual(slow.clip, .walk)
    XCTAssertEqual(normal.time, slow.time, accuracy: 0.0001)
    XCTAssertEqual(normal.time, (1.15 / 1.22) * 1.25, accuracy: 0.0001)

    var stopped = normal
    stopped.advance(0.1, velocity: .zero, facing: 0, crouch: 0,
                    squat: 0, jumpPhase: 0, interrupted: false)
    XCTAssertEqual(stopped.clip, .idle)
  }

  func testHomeWalkUsesCalibratedSpeedAfterAcceleration() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = [46.5,4.5]
    session.yaw = 0
    session.input.key(13, pressed:true)
    for _ in 0..<30 { session.advance(StreetSimulation.fixedStep) }
    let start = session.scene.player.position
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    session.input.key(13, pressed:false)
    XCTAssertEqual(simd_distance(start,session.scene.player.position),1.15,accuracy:0.025)
    XCTAssertEqual(session.homePerformance.clip,.walk)
  }

  func testHomeSprintCapAndJumpStylesLandWithinClearance() {
    var runner = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    runner.scene.player.position = [42.7,-15.8]
    runner.yaw = .pi / 2
    runner.facing = .pi / 2
    runner.input.shift = true
    runner.input.key(13, pressed: true)
    for _ in 0..<45 { runner.advance(StreetSimulation.fixedStep) }
    let start = runner.scene.player.position
    for _ in 0..<30 { runner.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(simd_distance(start, runner.scene.player.position), 2.35, accuracy: 0.04)
    XCTAssertEqual(runner.homePerformance.clip, .sprint)

    func peak(shift: Bool) -> Float {
      var jumper = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      jumper.scene.player.position = [42.7,-15.8]
      jumper.input.shift = shift
      jumper.input.key(49, pressed: true)
      var highest: Float = 0
      for _ in 0..<120 {
        jumper.advance(StreetSimulation.fixedStep)
        highest = max(highest, jumper.jumpHeight)
      }
      XCTAssertEqual(jumper.jumpHeight, 0)
      XCTAssertEqual(jumper.verticalSpeed, 0)
      return highest
    }
    let hop = peak(shift: false)
    let high = peak(shift: true)
    XCTAssertGreaterThan(hop, 0.35)
    XCTAssertGreaterThan(high, hop + 0.10)
    XCTAssertLessThanOrEqual(high, 0.60)
  }

  func testStretchAndDistinctHighJumpClipsAreInterruptibleAndRecover() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = [42.7,-15.8]
    session.input.key(38, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(38, pressed: false)
    XCTAssertEqual(session.homePerformance.clip, .stretch)
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.homePerformance.clip, .stretch)
    session.input.key(13, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertNotEqual(session.homePerformance.clip, .stretch)
    session.input.key(13, pressed: false)

    for high in [false, true] {
      var jumper = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      jumper.scene.player.position = [42.7,-15.8]
      jumper.input.shift = high
      jumper.input.key(49, pressed: true)
      for _ in 0..<18 { jumper.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(jumper.homePerformance.clip, high ? .jumpHigh : .jump)
      for _ in 0..<120 { jumper.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(jumper.jumpHeight, 0)
      XCTAssertEqual(jumper.homePerformance.clip, .idle)
    }
  }

  func testSprintPlaybackUsesAuthoredCycleDistance() {
    var performance = BungalowCharacterPerformance()
    for _ in 0..<10 {
      performance.advance(0.1, velocity: [0,-5.2], facing: 0, crouch: 0,
                          squat: 0, jumpPhase: 0, interrupted: false)
    }
    XCTAssertEqual(performance.clip, .sprint)
    let phase: Float = (5.2 / 1.8).truncatingRemainder(dividingBy: 1)
    XCTAssertEqual(performance.time, phase * (14.0 / 24), accuracy: 0.0001)
  }

  func testAcceptedFixtureStartsReachFacesTargetAndMovementInterrupts() {
    for fixture: BungalowActivities.Fixture in [.bed, .wardrobe, .basin, .toilet] {
      let shot = BungalowQA.fixtureViews.first { $0.fixture == fixture }!
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      BungalowQA.face(fixture, from: shot.approach, in: &session)
      session.facing += 0.7
      pressE(&session)
      if fixture == .basin { waitForBasin(&session) }
      let expected: BungalowCharacterPerformance.Clip = fixture == .basin ? .washHands : .reach
      XCTAssertEqual(session.homePerformance.clip, expected, "\(fixture)")
      let delta = fixture.point - shot.approach
      let wanted = atan2(delta.x, -delta.y)
      if fixture == .basin { XCTAssertEqual(session.facing, .pi, accuracy: 0.001) }
      else { XCTAssertEqual(session.facing, wanted, accuracy: 0.001) }
      session.input.key(13, pressed: true)
      session.advance(StreetSimulation.fixedStep)
      session.input.key(13, pressed: false)
      XCTAssertNotEqual(session.homePerformance.clip, expected)
    }
  }

  func testWashAnimationRunsForTapDuration() {
    let shot = BungalowQA.fixtureViews.first { $0.fixture == .basin }!
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    BungalowQA.face(.basin, from: shot.approach, in: &session)
    pressE(&session)
    waitForBasin(&session)
    for _ in 0..<90 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.homePerformance.clip, .washHands)
    XCTAssertEqual(session.homePerformance.time, 1.4, accuracy: 0.05)
    XCTAssertGreaterThan(session.bungalowActivities.washSeconds, 1)
    for _ in 0..<100 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.homePerformance.clip, .idle)
    XCTAssertEqual(session.bungalowActivities.washSeconds, 0)
  }

  func testOffCenterBasinApproachStaysCollisionFreeAndStartsOnlyAtStance() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    BungalowQA.face(.basin, from: [54.60,6.75], in: &session)
    guard case .bungalowFixture(.basin, _) = session.interaction else {
      return XCTFail("Off-center basin must be reachable")
    }
    pressE(&session)
    XCTAssertEqual(session.bungalowActivities.washSeconds, 0)
    for _ in 0..<180 {
      let previous = session.scene.player.position
      session.advance(StreetSimulation.fixedStep)
      let current = session.scene.player.position
      XCTAssertLessThanOrEqual(simd_distance(previous,current), 0.016)
      XCTAssertFalse(session.layout.pedestrianObstacles.contains { $0.contains(current, margin: 0.28) })
      XCTAssertFalse(session.bungalowDoors.blockers.contains { $0.contains(current, margin: 0.28) })
      if session.bungalowActivities.washSeconds > 0 { break }
    }
    XCTAssertGreaterThan(session.bungalowActivities.washSeconds, 0)
    XCTAssertEqual(session.scene.player.position.x, 53.45, accuracy: 0.02)
    XCTAssertEqual(session.scene.player.position.y, 6.66, accuracy: 0.02)
    XCTAssertEqual(session.facing, .pi, accuracy: 0.001)
  }

  func testBasinApproachCancelsOnMovementOrReset() {
    for cancellation in ["move", "reset", "focus"] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      BungalowQA.face(.basin, from: [54.60,6.75], in: &session)
      pressE(&session)
      for _ in 0..<5 { session.advance(StreetSimulation.fixedStep) }
      if cancellation == "reset" { session.input.key(15, pressed: true) }
      else if cancellation == "focus" { session.focusLost() }
      else { session.input.key(0, pressed: true) }
      session.advance(StreetSimulation.fixedStep)
      session.input.key(0, pressed: false)
      for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(session.bungalowActivities.washSeconds, 0)
      XCTAssertNotEqual(session.homePerformance.clip, .washHands)
      if cancellation == "reset" { XCTAssertEqual(session.scene.player.position, KavyaBungalow.start) }
    }
  }

  func testNonHomeSessionLeavesHomePerformanceUntouched() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.input.key(13, pressed: true)
    for _ in 0..<30 { session.advance(StreetSimulation.fixedStep) }
    session.input.key(13, pressed: false)
    pressE(&session)
    XCTAssertEqual(session.homePerformance.clip, .idle)
    XCTAssertEqual(session.homePerformance.time, 0)
  }

  func testDoorActionDirectionTimingBlockingAndReset() {
    let room = BungalowDoors.Room.bathroom
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = room.threshold + [1.2,0]
    session.yaw = -.pi / 2
    pressE(&session)
    XCTAssertEqual(session.homePerformance.clip, .pullDoor)
    for _ in 0..<40 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.bungalowDoors.progress(room), 0, accuracy: 0.001)
    XCTAssertEqual(session.homePerformance.clip, .idle)
    pressE(&session)
    XCTAssertEqual(session.homePerformance.clip, .pushDoor)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.homePerformance.clip, .idle)
    XCTAssertEqual(session.homePerformance.time, 0)

    var blocked = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    blocked.scene.player.position = BungalowDoors.Room.living.threshold
    blocked.yaw = -.pi / 2
    pressE(&blocked)
    for _ in 0..<45 { blocked.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(blocked.event.contains("door blocked"))
    XCTAssertNotEqual(blocked.homePerformance.clip, .pushDoor)
    XCTAssertNotEqual(blocked.homePerformance.clip, .pullDoor)
  }

  func testRejectedInteractionDoesNotStartAction() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    pressE(&session)
    XCTAssertEqual(session.homePerformance.clip, .idle)
    XCTAssertFalse(session.bungalowActivities.showerOn)

    for fixture: BungalowActivities.Fixture in [.basin, .toilet] {
      let shot = BungalowQA.fixtureViews.first { $0.fixture == fixture }!
      BungalowQA.face(fixture, from: shot.approach, in: &session)
      pressE(&session)
      if fixture == .basin { waitForBasin(&session) }
      // Interrupt the pose while the fixture is still in its cooldown.
      session.input.key(13, pressed: true)
      session.advance(StreetSimulation.fixedStep)
      session.input.key(13, pressed: false)
      for _ in 0..<15 { session.advance(StreetSimulation.fixedStep) }
      BungalowQA.face(fixture, from: shot.approach, in: &session)
      XCTAssertNil(session.bungalowActivities.action(for: fixture))
      pressE(&session)
      XCTAssertNotEqual(session.homePerformance.clip, .washHands)
      XCTAssertNotEqual(session.homePerformance.clip, .reach)
    }
  }
}
