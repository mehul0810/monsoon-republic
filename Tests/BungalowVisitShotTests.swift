import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowVisitShotTests: XCTestCase {
  private func arriving(_ index: Int) -> BungalowNeighbors {
    var neighbors = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      _ = neighbors.talk(index,player:[35,-10])
      for _ in 0..<41 { neighbors.advance(0.1,player:[38,-12],blockers:blockers) }
    }
    _ = neighbors.invite(index)
    for _ in 0..<1200 where neighbors.people[index].visit != .visiting {
      neighbors.advance(0.1,player:[38,-12],blockers:blockers)
    }
    return neighbors
  }

  func testShotsRequireAnInPersonGuestAndCanBeSkippedWithoutChangingTea() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.beginVisitShot(.welcome(0))
    XCTAssertNil(session.visitShot)
    for index in 0..<3 {
      session.bungalowNeighbors = arriving(index)
      let guest = session.bungalowNeighbors.people[index]
      XCTAssertEqual(guest.visit,.visiting)
      session.scene.player.position = guest.position + [0,0.9]
      let previousStage = session.visitTea.stage
      session.event = "\(guest.name): Tea sounds lovely."
      session.beginVisitShot(.welcome(index))
      XCTAssertEqual(session.visitShot?.kind,.welcome(index))
      XCTAssertTrue(session.visitShot?.caption.contains(guest.name) == true)
      let view = try XCTUnwrap(session.visitShotViewpoint(),"No unobstructed view for guest \(index)")
      let eye = SIMD2<Float>(view.eye.x,view.eye.z)
      for actor in [session.scene.player.position,guest.position] {
        let distance = simd_distance(actor,eye)
        XCTAssertGreaterThanOrEqual(FollowCamera.clearDistance(from:actor,toward:eye,
          blockers:session.layout.pedestrianObstacles + session.bungalowDoors.blockers,padding:0.06),distance-0.01)
      }
      session.skipVisitShot()
      XCTAssertNil(session.visitShot)
      XCTAssertEqual(session.visitTea.stage,previousStage)
      session.beginVisitShot(.serve(index))
      XCTAssertEqual(session.visitShot?.kind,.serve(index))
      XCTAssertTrue(session.visitShot?.caption.contains(guest.name) == true)
      for _ in 0..<200 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertNil(session.visitShot)
    }
  }
  func testLiveKeysSkipWithoutLeakingAndAllowMovementAndRelief() {
    func player() -> QuarterSession {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                   hygiene:BungalowHygiene(urge:0.4))
      session.bungalowNeighbors = arriving(0)
      let guest = session.bungalowNeighbors.people[0]
      session.scene.player.position = guest.position + [0,0.9]
      session.beginVisitShot(.welcome(0))
      return session
    }
    for key: UInt16 in [49,53] {
      var session = player()
      var controls = BungalowKeyControls(clips:[],layers:[],expressions:[])
      XCTAssertNotNil(session.visitShot)
      XCTAssertTrue(controls.press(key,in:&session))
      XCTAssertNil(session.visitShot)
      XCTAssertTrue(controls.press(key,repeated:true,in:&session))
      XCTAssertFalse(session.input.jump)
      controls.release(key)
    }
    var moving = player()
    var controls = BungalowKeyControls(clips:[],layers:[],expressions:[])
    XCTAssertFalse(controls.press(13,in:&moving))
    XCTAssertNil(moving.visitShot)
    moving.input.key(13,pressed:true)
    XCTAssertNotEqual(moving.input.axes,.zero)
    var urgent = player()
    XCTAssertTrue(controls.press(BungalowKeyControls.emergencyKey,in:&urgent))
    XCTAssertNil(urgent.visitShot)
    XCTAssertEqual(urgent.activeHomeAction,.emergencyRelief)
  }

}
