import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowPickupTests: XCTestCase {
  func testApproachWalksToContactAndCanBeInterrupted() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:["bookReach"], layers:[], expressions:[])
    let start = BungalowPickup.stance + SIMD2<Float>(0.18, 0)
    session.scene.player.position = start
    session.yaw = -.pi / 2
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    XCTAssertTrue(session.bungalowPickup.approaching)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertLessThan(simd_distance(session.scene.player.position, start), 0.02)
    XCTAssertFalse(session.bungalowPickup.held)
    session.input.key(13,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(session.bungalowPickup.changing)
    XCTAssertFalse(session.bungalowPickup.held)
    session.input.key(13,pressed:false)
    session.scene.player.position = start
    for _ in 0..<40 { session.advance(StreetSimulation.fixedStep) }
    session.scene.player.position = start
    session.yaw = -.pi / 2
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    for _ in 0..<30 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertFalse(session.bungalowPickup.approaching)
    XCTAssertTrue(session.bungalowPickup.changing)
    XCTAssertLessThan(simd_distance(session.scene.player.position, BungalowPickup.stance), 0.001)
    XCTAssertFalse(session.bungalowPickup.held)
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.bungalowPickup.held)
  }
  func testKeyboardPickupCarryAndReturn() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:["bookReach"], layers:[], expressions:[])
    session.scene.player.position = BungalowPickup.stance
    session.yaw = -.pi/2
    XCTAssertNotEqual(BungalowKeyControls.bookKey,BungalowKeyControls.conversationKey)
    XCTAssertTrue(keys.prompts(in:session).contains {
      $0.key == BungalowKeyControls.bookKey && $0.keycap == "M" && $0.label == "Pick up book"
    })
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.bungalowPickup.held)
    XCTAssertFalse(session.bungalowPickup.changing)
    XCTAssertNil(session.visitTeaCommand)
    XCTAssertTrue(session.bungalowEveningChoices().isEmpty)
    XCTAssertFalse(session.homeActions.contains { $0.id == .sitSofa && $0.enabled })
    session.input.key(13,pressed:true)
    for _ in 0..<20 { session.advance(StreetSimulation.fixedStep) }
    session.input.key(13,pressed:false)
    for _ in 0..<20 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.bungalowPickup.held)
    session.scene.player.position = BungalowPickup.stance
    session.yaw = -.pi/2
    XCTAssertTrue(keys.prompts(in:session).contains { $0.label == "Put book down" })
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertFalse(session.bungalowPickup.held)
    XCTAssertFalse(session.bungalowPickup.changing)
  }

  func testInterruptedPickupPreservesOwnershipAndMissingClipHasNoPrompt() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
    session.scene.player.position = BungalowPickup.stance
    session.yaw = -.pi/2
    let unavailable = BungalowKeyControls(clips:[], layers:[], expressions:[])
    XCTAssertFalse(unavailable.prompts(in:session).contains { $0.key == BungalowKeyControls.bookKey })
    var keys = BungalowKeyControls(clips:["bookReach"], layers:[], expressions:[])
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    for _ in 0..<20 { session.advance(StreetSimulation.fixedStep) }
    session.input.key(13,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(session.bungalowPickup.changing)
    XCTAssertFalse(session.bungalowPickup.held)
    session.input.key(13,pressed:false)
    session.scene.player.position = BungalowPickup.stance
    session.yaw = -.pi/2
    for _ in 0..<30 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(keys.press(BungalowKeyControls.bookKey,in:&session))
    for _ in 0..<65 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.bungalowPickup.held)
    session.input.key(13,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(session.bungalowPickup.changing)
    XCTAssertTrue(session.bungalowPickup.held)
    session.input.key(15,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(session.bungalowPickup.held)
  }
}
