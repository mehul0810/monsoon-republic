import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class BungalowHouseholdTests: XCTestCase {
  private func tick(_ session: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { session.advance(StreetSimulation.fixedStep) }
  }

  func testKitchenPropsAreBoundedAndTheirOffsetsStayLocal() {
    for piece: BungalowFitting in [.dishPlate, .dishUtensil, .mealPlate, .mealSpoon, .spatula] {
      let vertices = piece.mesh().batches.values.flatMap { $0 }
      XCTAssertGreaterThan(vertices.count, 0)
      XCTAssertTrue(vertices.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
      for time: Float in [0,0.5,1,2] {
        XCTAssertLessThan(simd_length(BungalowProps.offset(piece, time: time)), 0.05)
      }
    }
    XCTAssertNotEqual(BungalowProps.offset(.spatula, time: 0), BungalowProps.offset(.spatula, time: 0.5))
  }

  func testProximityAndFoodStateGateActions() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    XCTAssertFalse(session.homeActions.contains { $0.enabled })
    session.performHomeAction(.sitBed)
    XCTAssertNil(session.activeHomeAction)
    session.scene.player.position = HomeAction.sitSofa.stance
    XCTAssertTrue(session.homeActions.contains { $0.id == .sitSofa && $0.enabled })
    XCTAssertFalse(session.homeActions.contains { $0.id == .sitBed && $0.enabled })
    XCTAssertFalse(session.homeActions.contains { $0.id == .eatFood && $0.enabled })
  }

  func testHUDDispatchChecksCurrentOptionsAndCanExit() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    XCTAssertFalse(session.activateHUD(.routine(.sitSofa), tab: .activities, wardrobe: true, expressions: []))
    session.scene.player.position = HomeAction.sitSofa.stance
    XCTAssertFalse(session.activateHUD(.routine(.sitSofa), tab: .activities, wardrobe: true, expressions: [], clips: []))
    XCTAssertTrue(session.activateHUD(.routine(.sitSofa), tab: .activities, wardrobe: true, expressions: [], clips: ["sitSofa"]))
    tick(&session, 90)
    XCTAssertEqual(session.activeHomeAction, .sitSofa)
    XCTAssertTrue(session.activateHUD(.routine(.exit), tab: .activities, wardrobe: true, expressions: []))
    tick(&session, 90)
    XCTAssertNil(session.activeHomeAction)
  }

  func testFurnitureActivitiesKeepClearStandingPositionAndExit() {
    for action: HomeAction in [.sitSofa, .sitSofaRelaxed, .sitBed, .sleepBed, .useToilet, .shower, .washDishes] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      session.scene.player.position = action.stance
      XCTAssertTrue(session.homeActions.contains { $0.id == action && $0.enabled }, "\(action)")
      session.performHomeAction(action)
      tick(&session, Int(ceil(action.transitionDuration * 60)) + 2)
      XCTAssertEqual(session.activeHomeAction, action)
      XCTAssertEqual(session.homePerformance.clip, action.clip)
      XCTAssertLessThan(simd_distance(session.homePoseOffset, action.poseOffset), 0.001)
      XCTAssertFalse(session.layout.pedestrianObstacles.contains { $0.contains(session.scene.player.position, margin: 0.28) })
      session.performHomeAction(.exit)
      tick(&session, Int(ceil(action.transitionDuration * 60)) + 2)
      XCTAssertNil(session.activeHomeAction)
      XCTAssertEqual(session.homePoseOffset, .zero)
      XCTAssertEqual(session.scene.player.position, action.stance)
      XCTAssertFalse(session.bungalowActivities.showerOn)
      XCTAssertFalse(session.bungalowActivities.kitchenTapOn)
    }
  }

  func testMovementAndEInterruptApproachWithoutStartingRoutine() {
    for cancelWithE in [false, true] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      session.scene.player.position = [43.40,-5.10]
      session.performHomeAction(.sitSofa)
      tick(&session, 4)
      XCTAssertEqual(session.activeHomeAction, .sitSofa)
      session.input.key(cancelWithE ? 14 : 2, pressed: true)
      session.advance(StreetSimulation.fixedStep)
      session.input.key(cancelWithE ? 14 : 2, pressed: false)
      XCTAssertNil(session.activeHomeAction)
      XCTAssertEqual(session.homePoseOffset, .zero)
    }
  }

  func testEarlyExitDoesNotJumpToFullyEnteredPose() {
    var seat = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    seat.scene.player.position = HomeAction.sitSofa.stance
    seat.performHomeAction(.sitSofa)
    tick(&seat, 6)
    let offset = seat.homePoseOffset
    seat.performHomeAction(.exit)
    tick(&seat, 1)
    XCTAssertLessThanOrEqual(simd_length(seat.homePoseOffset), simd_length(offset))
    tick(&seat, 45)
    XCTAssertNil(seat.activeHomeAction)

    var swimmer = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    swimmer.scene.player.position = HomeAction.swim.stance
    swimmer.performHomeAction(.swim)
    tick(&swimmer, 6)
    let entryX = swimmer.scene.player.position.x
    swimmer.performHomeAction(.exit)
    tick(&swimmer, 1)
    XCTAssertLessThanOrEqual(swimmer.scene.player.position.x, entryX)
    tick(&swimmer, 45)
    XCTAssertNil(swimmer.activeHomeAction)
    XCTAssertLessThan(simd_distance(swimmer.scene.player.position, HomeAction.swim.stance), 0.02)
  }

  func testExistingRunningWaterIsPreservedAfterRoutine() {
    for (fixture, action): (BungalowActivities.Fixture, HomeAction) in [(.kitchenTap,.washDishes),(.shower,.shower)] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      let shot = BungalowQA.fixtureViews.first { $0.fixture == fixture }!
      BungalowQA.face(fixture, from: shot.approach, in: &session)
      session.input.key(14, pressed: true)
      session.advance(StreetSimulation.fixedStep)
      session.input.key(14, pressed: false)
      session.scene.player.position = action.stance
      session.performHomeAction(action)
      tick(&session, 45)
      session.performHomeAction(.exit)
      tick(&session, 45)
      XCTAssertNil(session.activeHomeAction)
      if fixture == .kitchenTap { XCTAssertTrue(session.bungalowActivities.kitchenTapOn) }
      else { XCTAssertTrue(session.bungalowActivities.showerOn) }
    }
  }

  func testCookEatAndInterruptedCookPreserveFoodState() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = HomeAction.cookFood.stance
    session.performHomeAction(.cookFood)
    tick(&session, 60)
    XCTAssertEqual(session.bungalowActivities.cooking, .heating)
    session.performHomeAction(.exit)
    tick(&session, 45)
    XCTAssertEqual(session.bungalowActivities.cooking, .ready)
    session.performHomeAction(.cookFood)
    tick(&session, 380)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertEqual(session.bungalowActivities.cooking, .cooked)
    XCTAssertTrue(session.homeActions.contains { $0.id == .eatFood && $0.enabled })
    session.performHomeAction(.eatFood)
    tick(&session, 300)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertEqual(session.bungalowActivities.cooking, .ready)
  }

  func testPoolEntrySwimConfinementExitAndReset() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = HomeAction.swim.stance
    XCTAssertTrue(session.homeActions.contains { $0.id == .swim && $0.enabled })
    session.performHomeAction(.swim)
    tick(&session, 95)
    XCTAssertEqual(session.activeHomeAction, .swim)
    XCTAssertEqual(session.homePerformance.clip, .swim)
    XCTAssertEqual(session.homePoseOffset.y, -0.7, accuracy: 0.001)
    XCTAssertTrue(HomeRoutine.poolBounds.contains(session.scene.player.position))
    session.yaw = .pi / 2
    session.input.key(13, pressed: true)
    tick(&session, 450)
    session.input.key(13, pressed: false)
    XCTAssertTrue(HomeRoutine.poolBounds.contains(session.scene.player.position))
    session.performHomeAction(.exit)
    tick(&session, 500)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertLessThan(simd_distance(session.scene.player.position, HomeAction.swim.stance), 0.02)
    XCTAssertEqual(session.homePoseOffset, .zero)
    session.performHomeAction(.swim)
    tick(&session, 95)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertEqual(session.scene.player.position, KavyaBungalow.start)
    XCTAssertEqual(session.homePoseOffset, .zero)
  }
}
