import AegisCore
import MonsoonAssets
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowHygieneTests: XCTestCase {
  private func tick(_ session: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { session.advance(StreetSimulation.fixedStep) }
  }

  func testEightMinuteRateAndBoundedPuddles() {
    var state = BungalowHygiene()
    let outfit = BungalowAppearance()
    for _ in 0..<4790 { XCTAssertFalse(state.advance(0.1,reliefStarted:false,position:[40,10],appearance:outfit)) }
    XCTAssertEqual(state.urge, 479 / 480, accuracy: 0.001)
    var didAccident = false
    for _ in 0..<30 {
      if state.advance(0.1,reliefStarted:false,position:[40,10],appearance:outfit) { didAccident = true; break }
    }
    XCTAssertTrue(didAccident)
    XCTAssertEqual(state.urge,0)
    XCTAssertEqual(state.puddles,[[40,10]])
    XCTAssertEqual(state.wetItemIDs.count,2)
    for index in 0..<20 { state.completeRelief(at:[Float(index),0],toilet:false) }
    XCTAssertEqual(state.puddles.count,BungalowHygiene.maximumPuddles)
    XCTAssertEqual(state.puddles.last,[19,0])
  }

  func testEmergencyThresholdCompletesAtSamePositionWithoutWettingClothes() {
    let location = SIMD2<Float>(45,-3.5)
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.79))
    session.scene.player.position = location
    XCTAssertFalse(session.homeActions.contains { $0.id == .emergencyRelief && $0.enabled })
    var ready = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                               hygiene:BungalowHygiene(urge:0.8))
    ready.scene.player.position = location
    ready.facing = 0.45
    XCTAssertTrue(ready.homeActions.contains { $0.id == .emergencyRelief && $0.enabled })
    ready.performHomeAction(.emergencyRelief)
    tick(&ready,60)
    XCTAssertTrue(ready.hygieneLowerLayersHidden)
    XCTAssertGreaterThanOrEqual(ready.hygiene.urge,0.8)
    tick(&ready,65)
    XCTAssertEqual(ready.hygiene.urge,0)
    XCTAssertEqual(ready.hygiene.puddles,[location])
    XCTAssertTrue(ready.hygiene.wetItemIDs.isEmpty)
    XCTAssertEqual(ready.scene.player.position,location)
    XCTAssertEqual(ready.facing,0.45,accuracy:0.001)
    tick(&ready,70)
    XCTAssertFalse(ready.hygieneLowerLayersHidden)
    XCTAssertNil(ready.activeHomeAction)
  }

  func testEmergencyAcceptedAtCapacityPreventsAccidentButToiletApproachDoesNot() {
    var emergency = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                   hygiene:BungalowHygiene(urge:0.99999))
    emergency.scene.player.position = [45,-3.5]
    emergency.performHomeAction(.emergencyRelief)
    tick(&emergency,1)
    XCTAssertEqual(emergency.activeHomeAction,.emergencyRelief)
    XCTAssertTrue(emergency.hygiene.puddles.isEmpty)
    XCTAssertTrue(emergency.hygiene.wetItemIDs.isEmpty)
    tick(&emergency,125)
    XCTAssertEqual(emergency.hygiene.urge,0)
    XCTAssertEqual(emergency.hygiene.puddles.count,1)
    XCTAssertTrue(emergency.hygiene.wetItemIDs.isEmpty)

    var walking = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.99999))
    let start = SIMD2<Float>(55.9,5.45)
    walking.scene.player.position = start
    walking.performHomeAction(.useToilet)
    XCTAssertEqual(walking.activeHomeAction,.useToilet)
    tick(&walking,1)
    XCTAssertEqual(walking.hygiene.puddles,[start])
    XCTAssertEqual(walking.hygiene.wetItemIDs.count,2)
  }

  func testToiletRestoresExactSelectedAndHiddenLayersAndNeverFlushesAutomatically() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.6))
    session.scene.player.position = HomeAction.useToilet.stance
    XCTAssertTrue(session.homeAppearance.perform(.wear("inner-bottom-rib"),atWardrobe:true,standing:true))
    XCTAssertTrue(session.homeAppearance.perform(.wear("outer-bottom-denim"),atWardrobe:true,standing:true))
    XCTAssertTrue(session.homeAppearance.perform(.toggle(.outerBottom),atWardrobe:true,standing:true))
    let inner = session.homeAppearance.selectedItem(for:.innerBottom).id
    let outer = session.homeAppearance.selectedItem(for:.outerBottom).id
    session.performHomeAction(.useToilet)
    tick(&session,30)
    XCTAssertTrue(session.hygieneLowerLayersHidden)
    XCTAssertTrue(session.homeAppearance.isVisible(.innerBottom))
    XCTAssertFalse(session.homeAppearance.isVisible(.outerBottom))
    tick(&session,95)
    XCTAssertEqual(session.hygiene.urge,0)
    XCTAssertTrue(session.hygiene.puddles.isEmpty)
    XCTAssertEqual(session.bungalowActivities.flushSeconds,0)
    tick(&session,100)
    XCTAssertFalse(session.hygieneLowerLayersHidden)
    XCTAssertEqual(session.homeAppearance.selectedItem(for:.innerBottom).id,inner)
    XCTAssertEqual(session.homeAppearance.selectedItem(for:.outerBottom).id,outer)
    XCTAssertTrue(session.homeAppearance.isVisible(.innerBottom))
    XCTAssertFalse(session.homeAppearance.isVisible(.outerBottom))
  }

  func testCanceledToiletPreservesUrgeAndRestoresLayers() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.4))
    session.scene.player.position = HomeAction.useToilet.stance
    session.performHomeAction(.useToilet)
    tick(&session,35)
    XCTAssertTrue(session.hygieneLowerLayersHidden)
    session.performHomeAction(.exit)
    tick(&session,100)
    XCTAssertFalse(session.hygieneLowerLayersHidden)
    XCTAssertGreaterThanOrEqual(session.hygiene.urge,0.4)
    XCTAssertTrue(session.hygiene.puddles.isEmpty)
  }

  func testAccidentDuringSwimKeepsSwimmingAndRecordsPhysicalPosition() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.999))
    session.scene.player.position = HomeAction.swim.stance
    session.performHomeAction(.swim)
    var atAccident = session.scene.player.position
    for _ in 0..<100 {
      atAccident = session.scene.player.position
      session.advance(StreetSimulation.fixedStep)
      if !session.hygiene.puddles.isEmpty { break }
    }
    XCTAssertEqual(session.activeHomeAction,.swim)
    XCTAssertEqual(session.hygiene.puddles,[atAccident])
    XCTAssertEqual(session.hygiene.wetItemIDs.count,2)
    XCTAssertFalse(session.hygieneLowerLayersHidden)
    XCTAssertEqual(session.homePerformance.clip,.swim)
  }

  func testCleanupAndDryChangeAreIndependent() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.99999))
    session.scene.player.position = [47,4.55]
    tick(&session,1)
    XCTAssertEqual(session.hygiene.puddles.count,1)
    XCTAssertTrue(session.canCleanNearestPuddle)
    XCTAssertTrue(session.cleanNearestPuddle())
    XCTAssertFalse(session.cleanNearestPuddle())
    XCTAssertEqual(session.hygiene.wetItemIDs.count,2)
    session.scene.player.position = KavyaBungalow.wardrobeApproach
    session.yaw = 0
    XCTAssertTrue(session.canRefreshWetClothes)
    XCTAssertTrue(session.refreshWetClothes())
    XCTAssertFalse(session.canRefreshWetClothes)
    XCTAssertTrue(session.hygiene.wetItemIDs.isEmpty)
  }

  func testAccidentFeedbackReflectsWornLowerLayers() {
    for wearsBottoms in [false,true] {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                   hygiene:BungalowHygiene(urge:0.99999))
      session.scene.player.position = [47,4.55]
      if !wearsBottoms {
        session.homeAppearance.perform(.toggle(.innerBottom),atWardrobe:true,standing:true)
        session.homeAppearance.perform(.toggle(.outerBottom),atWardrobe:true,standing:true)
      }
      tick(&session,1)
      XCTAssertEqual(session.event,wearsBottoms ? "Accident · Clothes and floor are wet" : "Accident · Wet spot on floor")
      XCTAssertEqual(session.hygiene.wetItemIDs.count,wearsBottoms ? 2 : 0)
    }
  }

  func testWorldOutsideBungalowDoesNotAdvanceHygiene() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter(),phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.99999))
    tick(&session,60)
    XCTAssertEqual(session.hygiene.urge,0.99999,accuracy:0.000001)
    XCTAssertTrue(session.hygiene.puddles.isEmpty)
    XCTAssertFalse(session.canCleanNearestPuddle)
  }
}
