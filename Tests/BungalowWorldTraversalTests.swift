import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowWorldTraversalTests: XCTestCase {
  private func controls(layers: [BungalowAppearance.Layer] = []) -> BungalowKeyControls {
    BungalowKeyControls(clips:Set(HomeAction.allCases.compactMap { $0.clip?.rawValue }),
                        layers:layers,expressions:[])
  }

  private func walk(_ target: SIMD2<Float>, session: inout QuarterSession,
                    file: StaticString = #filePath, line: UInt = #line) {
    session.input.key(13, pressed: true)
    for _ in 0..<1200 {
      let delta = target - session.scene.player.position
      if simd_length(delta) < 0.20 { break }
      session.yaw = atan2(delta.x, -delta.y)
      session.advance(StreetSimulation.fixedStep)
    }
    session.input.key(13, pressed: false)
    for _ in 0..<15 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(simd_distance(session.scene.player.position, target), 0.30,
                      "blocked at \(session.scene.player.position), target \(target)", file: file, line: line)
  }

  func testWalkFromFrontGardenToPublicPoolEntryAndSwim() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    walk([50,-5],session:&session)
    walk([50,-4.4],session:&session)
    walk([46,-4.4],session:&session)
    walk([42.9,-2],session:&session)
    walk([40,-2],session:&session)
    walk([40,9],session:&session)
    walk([50,10],session:&session)
    walk([55,10.55],session:&session)
    var input = controls()
    XCTAssertTrue(input.prompts(in:session).contains { $0.key == 14 && $0.command == .routine(.swim) })
    XCTAssertTrue(input.press(14,in:&session))
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.activeHomeAction, .swim)
    XCTAssertTrue(HomeRoutine.poolBounds.contains(session.scene.player.position))
    XCTAssertTrue(input.press(14,in:&session))
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.activeHomeAction)
    XCTAssertFalse(KavyaBungalow.pool.contains(session.scene.player.position))
    XCTAssertEqual(session.scene.player.position.x, 55, accuracy: 0.30)
    XCTAssertEqual(session.scene.player.position.y, 10.58, accuracy: 0.02)
  }

  func testReachPoolFromWestEastAndSouthPaths() {
    for (start, target): (SIMD2<Float>,SIMD2<Float>) in [([40,9],[51.3,14]),([60,10.5],[59.6,14]),([60,18.3],[55,17.7])] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      session.scene.player.position = start
      walk(target,session:&session)
      XCTAssertTrue(session.homeActions.contains { $0.id == .swim && $0.enabled })
      session.performHomeAction(.swim)
      for _ in 0..<190 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(session.activeHomeAction,.swim)
      XCTAssertTrue(HomeRoutine.poolBounds.contains(session.scene.player.position))
      session.performHomeAction(.exit)
      for _ in 0..<190 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertNil(session.activeHomeAction)
      XCTAssertFalse(KavyaBungalow.pool.contains(session.scene.player.position))
      if target.x > 59 { XCTAssertEqual(session.scene.player.position.x,59.42,accuracy:0.02) }
      else if target.x < 52 { XCTAssertEqual(session.scene.player.position.x,51.58,accuracy:0.02) }
      else { XCTAssertEqual(session.scene.player.position.y,17.42,accuracy:0.02) }
    }
  }

  func testBedActionsAreUnavailableAcrossSuiteAndHallWalls() {
    for position: SIMD2<Float> in [[50,3],[50,6.35],[52,6.35]] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
      session.scene.player.position = position
      for action: HomeAction in [.sitBed,.sleepBed] {
        XCTAssertFalse(session.homeActions.contains { $0.id == action && $0.enabled }, "\(action) from \(position)")
      }
    }
  }

  func testHeldMovementDoesNotCancelNewlyAcceptedAction() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
    session.scene.player.position = [43.4,-5.1]
    session.input.shift = true
    session.input.option = true
    session.input.key(13,pressed:true)
    session.performHomeAction(.sitSofa)
    XCTAssertTrue(session.input.shift)
    XCTAssertTrue(session.input.option)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.activeHomeAction,.sitSofa)
    session.input.key(13,pressed:false)
    session.input.key(13,pressed:true)
    for _ in 0..<100 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.activeHomeAction)
  }

  func testCrouchedAndSquattingPlayersDoNotStartFurnitureActions() {
    for key: UInt16 in [8,6] {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = HomeAction.sitSofa.stance
      session.input.key(key,pressed:true)
      XCTAssertFalse(session.homeActions.contains { $0.id == .sitSofa && $0.enabled })
      session.performHomeAction(.sitSofa)
      XCTAssertNil(session.activeHomeAction)
    }
  }

  func testWalkFromHallToBothBedActivitiesAndWardrobeAisle() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = [50,3]
    walk([47,3],session:&session)
    walk([47,5.25],session:&session)
    var input = controls()
    for (action,key): (HomeAction,UInt16) in [(.sitBed,14),(.sleepBed,12)] {
      XCTAssertTrue(input.prompts(in:session).contains { $0.key == key && $0.command == .routine(action) }, "\(action)")
      XCTAssertTrue(input.press(key,in:&session))
      for _ in 0..<240 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(session.activeHomeAction, action)
      XCTAssertTrue(input.press(14,in:&session))
      for _ in 0..<140 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertNil(session.activeHomeAction)
    }
    walk([46.4,4.55],session:&session)
    walk(KavyaBungalow.wardrobeApproach,session:&session)
    session.yaw = 0
    XCTAssertEqual(BungalowActivities.candidate(player:session.scene.player.position,yaw:session.yaw,doors:session.bungalowDoors), .wardrobe)
    XCTAssertFalse(session.layout.pedestrianObstacles.contains { $0.contains(session.scene.player.position, margin: 0.28) })
    input = controls(layers:BungalowAppearance.Layer.allCases)
    XCTAssertTrue(input.prompts(in:session).contains { $0.key == 14 && $0.command == .wardrobe })
    XCTAssertTrue(input.press(14,in:&session))
    XCTAssertEqual(input.preview,.wardrobe)
    XCTAssertTrue(input.press(14,in:&session))
    XCTAssertNil(input.preview)
  }
}
