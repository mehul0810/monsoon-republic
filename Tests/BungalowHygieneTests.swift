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

  func testFillRateAndBoundedPuddles() {
    var state = BungalowHygiene()
    let outfit = BungalowAppearance()
    for _ in 0..<4990 { XCTAssertFalse(state.advance(0.1,reliefStarted:false,position:[40,10],appearance:outfit)) }
    XCTAssertEqual(state.urge, 499 / 500, accuracy: 0.001)
    var didAccident = false
    for _ in 0..<30 {
      if state.advance(0.1,reliefStarted:false,position:[40,10],appearance:outfit) { didAccident = true; break }
    }
    XCTAssertTrue(didAccident)
    XCTAssertEqual(state.urge,0)
    XCTAssertEqual(state.puddles,[.init(position:[40,10],volume:1)])
    XCTAssertEqual(state.wetItemIDs.count,2)
    for index in 0..<20 {
      state = BungalowHygiene(urge:0.8, puddles:state.puddles)
      state.completeRelief(at:[Float(index),0],toilet:false)
    }
    XCTAssertEqual(state.puddles.count,BungalowHygiene.maximumPuddles)
    XCTAssertEqual(state.puddles.last?.position,[19,0])
  }

  func testDischargedVolumeScalesTheStainAndInterruptedRelief() throws {
    var low = BungalowHygiene(urge:0.60)
    low.completeRelief(at:[43,8],toilet:false)
    var high = BungalowHygiene(urge:0.90)
    high.completeRelief(at:[43,8],toilet:false)
    let small = try XCTUnwrap(low.puddles.first), large = try XCTUnwrap(high.puddles.first)
    XCTAssertEqual(large.radiusScale / small.radiusScale,2,accuracy:0.001)

    var interrupted = BungalowHygiene(urge:0.90)
    interrupted.completeRelief(at:[43,8],toilet:false,fraction:0.25)
    XCTAssertEqual(interrupted.urge,0.675,accuracy:0.0001)
    XCTAssertEqual(try XCTUnwrap(interrupted.puddles.first).radiusScale,large.radiusScale/2,accuracy:0.001)
  }

  func testEmergencyThresholdCompletesAtSamePositionWithoutWettingClothes() {
    let location = SIMD2<Float>(45,-3.5)
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.19))
    session.scene.player.position = location
    XCTAssertFalse(session.homeActions.contains { $0.id == .emergencyRelief && $0.enabled })
    var ready = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                               hygiene:BungalowHygiene(urge:0.2))
    ready.scene.player.position = location
    ready.facing = 0.45
    XCTAssertTrue(ready.homeActions.contains { $0.id == .emergencyRelief && $0.enabled })
    ready.performHomeAction(.emergencyRelief)
    tick(&ready,150)
    XCTAssertTrue(ready.reliefLayersAtKnees)
    XCTAssertGreaterThanOrEqual(ready.hygiene.urge,0.2)
    tick(&ready,125)
    XCTAssertEqual(ready.hygiene.urge,0)
    XCTAssertTrue(ready.hygiene.puddles.isEmpty)
    XCTAssertTrue(ready.hygiene.wetItemIDs.isEmpty)
    XCTAssertEqual(ready.scene.player.position,location)
    XCTAssertEqual(ready.facing,0.45,accuracy:0.001)
    tick(&ready,150)
    XCTAssertFalse(ready.reliefLayersAtKnees)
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
    tick(&emergency,270)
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
    XCTAssertEqual(walking.hygiene.puddles.map(\.position),[start])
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
    tick(&session,150)
    XCTAssertTrue(session.reliefLayersAtKnees)
    XCTAssertEqual(session.hygieneReliefPlayback?.name,"reliefSeat")
    XCTAssertEqual(session.hygieneReliefPlayback?.time,2.4)
    XCTAssertTrue(session.hygienePlacedGarments.isEmpty)
    XCTAssertTrue(session.homeAppearance.isVisible(.innerBottom))
    XCTAssertFalse(session.homeAppearance.isVisible(.outerBottom))
    tick(&session,125)
    XCTAssertEqual(session.hygiene.urge,0)
    XCTAssertTrue(session.hygiene.puddles.isEmpty)
    XCTAssertEqual(session.bungalowActivities.flushSeconds,0)
    tick(&session,150)
    XCTAssertFalse(session.reliefLayersAtKnees)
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
    XCTAssertGreaterThan(session.hygieneGarmentProgress(.outerBottom),0)
    session.performHomeAction(.exit)
    tick(&session,150)
    XCTAssertFalse(session.reliefLayersAtKnees)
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
    XCTAssertEqual(session.hygiene.puddles.map(\.position),[atAccident])
    XCTAssertEqual(session.hygiene.wetItemIDs.count,2)
    XCTAssertFalse(session.reliefLayersAtKnees)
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


  func testEmergencyKeyQueuesAirborneAndLowStanceAndInterruptsHeldSprint() {
    func player() -> QuarterSession {
      var s = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                             hygiene:BungalowHygiene(urge:0.4))
      s.scene.player.position = [45,-3.5]
      return s
    }
    var keys = BungalowKeyControls(clips:[],layers:[],expressions:[])
    var airborne = player()
    airborne.input.key(49,pressed:true)
    tick(&airborne,8)
    XCTAssertGreaterThan(airborne.jumpHeight,0)
    XCTAssertTrue(keys.prompts(in:airborne).contains { $0.keycap == "T" })
    XCTAssertTrue(keys.press(BungalowKeyControls.emergencyKey,in:&airborne))
    XCTAssertNil(airborne.activeHomeAction)
    XCTAssertTrue(airborne.event.contains("queued"))
    tick(&airborne,90)
    XCTAssertEqual(airborne.activeHomeAction,.emergencyRelief)

    var crouching = player()
    crouching.input.key(8,pressed:true)
    tick(&crouching,20)
    XCTAssertGreaterThan(crouching.crouch,0.5)
    XCTAssertTrue(keys.press(BungalowKeyControls.emergencyKey,in:&crouching))
    tick(&crouching,30)
    XCTAssertEqual(crouching.activeHomeAction,.emergencyRelief)

    var sprinting = player()
    sprinting.input.shift = true
    sprinting.input.key(13,pressed:true)
    tick(&sprinting,40)
    XCTAssertTrue(keys.press(BungalowKeyControls.emergencyKey,in:&sprinting))
    tick(&sprinting,40)
    XCTAssertEqual(sprinting.activeHomeAction,.emergencyRelief)
    XCTAssertEqual(sprinting.input.axes,.zero)
  }

  func testEmergencyKeyClosesPreviewAndCancelsSinkApproach() {
    var keys = BungalowKeyControls(clips:[],layers:[],expressions:[.smile])
    var preview = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.4))
    preview.scene.player.position = [45,-3.5]
    XCTAssertTrue(keys.press(3,in:&preview))
    XCTAssertNotNil(keys.preview)
    XCTAssertTrue(keys.press(BungalowKeyControls.emergencyKey,in:&preview))
    XCTAssertNil(keys.preview)
    XCTAssertEqual(preview.activeHomeAction,.emergencyRelief)

    var sink = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                              hygiene:BungalowHygiene(urge:0.4))
    BungalowQA.face(.basin,from:[54.60,6.75],in:&sink)
    sink.input.key(14,pressed:true)
    tick(&sink,1)
    sink.input.key(14,pressed:false)
    XCTAssertTrue(keys.press(BungalowKeyControls.emergencyKey,in:&sink))
    tick(&sink,20)
    XCTAssertEqual(sink.activeHomeAction,.emergencyRelief)
    XCTAssertEqual(sink.bungalowActivities.washSeconds,0)
  }

  func testEmergencyInterruptsSeatedRoutineAndStartsAfterStanding() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.4))
    session.scene.player.position = HomeAction.sitSofa.stance
    session.performHomeAction(.sitSofa)
    tick(&session,100)
    XCTAssertEqual(session.activeHomeAction,.sitSofa)
    var keys = BungalowKeyControls(clips:["sitSofa","squat"],layers:[],expressions:[])
    XCTAssertTrue(keys.prompts(in:session).contains { $0.keycap == "T" })
    keys.press(BungalowKeyControls.emergencyKey,in:&session)
    tick(&session,100)
    XCTAssertEqual(session.activeHomeAction,.emergencyRelief)
  }

  func testEmergencyLeavesPoolBeforeStartingRelief() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.4))
    session.scene.player.position = HomeAction.swim.stance
    session.performHomeAction(.swim)
    tick(&session,100)
    XCTAssertEqual(session.activeHomeAction,.swim)
    var keys = BungalowKeyControls(clips:["swim","squat"],layers:[],expressions:[])
    XCTAssertTrue(keys.prompts(in:session).contains { $0.keycap == "T" })
    keys.press(BungalowKeyControls.emergencyKey,in:&session)
    keys.press(BungalowKeyControls.emergencyKey,repeated:true,in:&session)
    tick(&session,120)
    XCTAssertEqual(session.activeHomeAction,.emergencyRelief)
    XCTAssertFalse(HomeRoutine.poolBounds.contains(session.scene.player.position))
    XCTAssertEqual(session.hygiene.puddles.count,0)
  }

  func testBladderRoutineLowersOnlyWornBottomsAndRestoresThemOnCancel() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                 hygiene:BungalowHygiene(urge:0.8))
    session.scene.player.position = [45,-3.5]
    session.homeAppearance.perform(.toggle(.innerBottom),atWardrobe:true,standing:true)
    let original = session.homeAppearance.selectedItem(for:.outerBottom).id
    session.performHomeAction(.emergencyRelief)
    tick(&session,150)
    XCTAssertTrue(session.hygienePlacedGarments.isEmpty)
    XCTAssertEqual(session.hygieneGarmentProgress(.outerBottom),1)
    XCTAssertEqual(session.hygieneGarmentProgress(.innerBottom),0)
    XCTAssertEqual(session.hygieneGarmentProgress(.outerTop),0)
    XCTAssertEqual(session.hygieneReliefPlayback?.name,"reliefSquat")
    XCTAssertEqual(session.hygieneReliefPlayback?.time,2.4)
    session.performHomeAction(.exit)
    tick(&session,60)
    XCTAssertGreaterThan(session.hygieneGarmentProgress(.outerBottom),0)
    XCTAssertLessThan(session.hygieneReliefPlayback?.time ?? 2.4,2.4)
    tick(&session,90)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertNil(session.hygieneReliefPlayback)
    XCTAssertTrue(session.hygienePlacedGarments.isEmpty)
    XCTAssertEqual(session.homeAppearance.selectedItem(for:.outerBottom).id,original)
    XCTAssertTrue(session.homeAppearance.isVisible(.outerBottom))
    XCTAssertFalse(session.homeAppearance.isVisible(.innerBottom))
  }

  func testShowerStagesRemovedLayersOnNearbyFloor() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.scene.player.position = HomeAction.shower.stance
    session.performHomeAction(.shower)
    tick(&session,230)
    XCTAssertEqual(session.hygienePlacedGarments.count, BungalowAppearance.Layer.allCases.count)
  }

  func testGarmentRigGravityAndFloorAreBoundedAndRestore() {
    var rig = BungalowGarmentDynamics()
    for _ in 0..<300 { rig.advance(1/60,targets:[.outerBottom:1]) }
    let removed = rig.sample(.outerBottom)
    XCTAssertGreaterThan(removed.waist,0.65)
    XCTAssertGreaterThan(removed.hem,0.65)
    XCTAssertLessThanOrEqual(removed.hem,0.72)
    for _ in 0..<300 { rig.advance(1/60,targets:[:]) }
    XCTAssertLessThan(rig.sample(.outerBottom).hem,0.001)
    XCTAssertEqual(rig.sample(.innerTop).hem,0)
  }

  func testRunningRateAndOutputBoundaries() {
    let outfit = BungalowAppearance()
    var walk = BungalowHygiene(), run = BungalowHygiene()
    for _ in 0..<50 {
      _ = walk.advance(0.1,reliefStarted:false,position:[45,0],appearance:outfit)
      _ = run.advance(0.1,reliefStarted:false,position:[45,0],appearance:outfit,running:true)
    }
    XCTAssertEqual(walk.urge,0.01,accuracy:0.00001)
    XCTAssertEqual(run.urge,0.05,accuracy:0.00001)
    XCTAssertEqual(BungalowHygiene.output(for:0.5),0)
    XCTAssertEqual(BungalowHygiene.output(for:0.75),0.5,accuracy:0.00001)
    XCTAssertEqual(BungalowHygiene.output(for:1),1)
  }


  func testRunModifierNeedsActualMovementToAccelerateUrge() {
    func player() -> QuarterSession {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = [50,-12]
      session.yaw = 0
      session.input.option = true
      return session
    }
    var standing = player()
    tick(&standing,60)
    var running = player()
    running.input.key(13,pressed:true)
    tick(&running,60)
    XCTAssertGreaterThan(simd_distance(running.scene.player.position,[50,-12]),0.5)
    XCTAssertEqual(standing.hygiene.urge,0.002,accuracy:0.0001)
    XCTAssertGreaterThan(running.hygiene.urge,0.006)
  }

  func testUndressedHygieneUsesPostureWithoutDressingClip() {
    for action: HomeAction in [.emergencyRelief,.useToilet,.shower] {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                   hygiene:BungalowHygiene(urge:0.8))
      for layer in BungalowAppearance.Layer.allCases {
        session.homeAppearance.perform(.toggle(layer),atWardrobe:true,standing:true)
      }
      session.scene.player.position = action == .emergencyRelief ? [45,-3.5] : action.stance
      session.performHomeAction(action)
      tick(&session,12)
      XCTAssertEqual(session.activeHomeAction,action)
      XCTAssertNil(session.hygieneDressingPlayback)
      XCTAssertEqual(session.homePerformance.clip,action.clip)
      XCTAssertTrue(session.hygienePlacedGarments.isEmpty)
      tick(&session,100)
      if action == .shower {
        XCTAssertTrue(session.bungalowActivities.showerOn)
        session.performHomeAction(.exit)
      }
      tick(&session,180)
      XCTAssertNil(session.activeHomeAction)
      XCTAssertNil(session.hygieneDressingPlayback)
      XCTAssertTrue(BungalowAppearance.Layer.allCases.allSatisfy { !session.homeAppearance.isVisible($0) })
      if action != .shower { XCTAssertLessThan(session.hygiene.urge,0.01) }
      else { XCTAssertFalse(session.bungalowActivities.showerOn) }
    }
  }

  func testShowerOnlyPlaysWornGarmentGroupAndReversesOnCancel() throws {
    for (worn, expectedClip, limit): (BungalowAppearance.Layer,String,Float) in [(.outerTop,"dressAll",1.4),(.outerBottom,"dressLower",2.4)] {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      for layer in BungalowAppearance.Layer.allCases where layer != worn {
        session.homeAppearance.perform(.toggle(layer),atWardrobe:true,standing:true)
      }
      let selected = session.homeAppearance.selectedItem(for:worn).id
      session.scene.player.position = HomeAction.shower.stance
      session.performHomeAction(.shower)
      tick(&session,35)
      let entry = try XCTUnwrap(session.hygieneDressingPlayback)
      XCTAssertEqual(entry.name,expectedClip)
      XCTAssertLessThan(entry.time,limit)
      session.performHomeAction(.exit)
      tick(&session,10)
      let returning = try XCTUnwrap(session.hygieneDressingPlayback)
      XCTAssertEqual(returning.name,expectedClip)
      XCTAssertLessThan(returning.time,entry.time)
      tick(&session,180)
      XCTAssertNil(session.activeHomeAction)
      XCTAssertTrue(session.homeAppearance.isVisible(worn))
      XCTAssertEqual(session.homeAppearance.selectedItem(for:worn).id,selected)
      XCTAssertTrue(BungalowAppearance.Layer.allCases.filter { $0 != worn }.allSatisfy { !session.homeAppearance.isVisible($0) })
    }
  }

  func testShowerStagesVisibleWornLayersAndCancellationRestoresSelections() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.scene.player.position = HomeAction.shower.stance
    let before = BungalowAppearance.Layer.allCases.map { session.homeAppearance.selectedItem(for:$0).id }
    session.performHomeAction(.shower)
    tick(&session,20)
    XCTAssertGreaterThan(session.hygieneGarmentProgress(.outerTop),0)
    XCTAssertEqual(session.hygieneGarmentProgress(.innerBottom),0)
    XCTAssertFalse(session.bungalowActivities.showerOn)
    session.performHomeAction(.exit)
    tick(&session,150)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertEqual(BungalowAppearance.Layer.allCases.map { session.homeAppearance.selectedItem(for:$0).id },before)
    for layer in BungalowAppearance.Layer.allCases { XCTAssertEqual(session.hygieneGarmentProgress(layer),0) }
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
