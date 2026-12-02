import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowVisitTeaTests: XCTestCase {
  private func tick(_ session: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { session.advance(StreetSimulation.fixedStep) }
  }
  private func face(_ fixture: BungalowActivities.Fixture, from point: SIMD2<Float>, session: inout QuarterSession) {
    session.scene.player.position = point
    let delta = fixture.point - point
    session.yaw = atan2(delta.x,-delta.y)
    session.facing = session.yaw
  }
  private func visitingGuest(_ index: Int = 0) throws -> BungalowNeighbors {
    var neighbors = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      XCTAssertNotNil(neighbors.talk(index,player:[35,-10]))
      for _ in 0..<41 { neighbors.advance(0.1,player:[35,-10],blockers:blockers) }
    }
    XCTAssertNotNil(neighbors.invite(index))
    for _ in 0..<1200 where neighbors.people[index].visit != .visiting {
      neighbors.advance(0.1,player:[38,-12],blockers:blockers)
    }
    XCTAssertEqual(neighbors.people[index].visit,.visiting)
    return neighbors
  }
  private func prepare(_ session: inout QuarterSession) {
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertEqual(session.visitTeaPrompt,"Fill the kettle")
    XCTAssertTrue(session.performVisitTeaInteraction())
    face(.cooktop,from:[54.7,-3.32],session:&session)
    XCTAssertEqual(session.visitTeaPrompt,"Brew tea")
    XCTAssertTrue(session.performVisitTeaInteraction())
    tick(&session,425)
    XCTAssertEqual(session.visitTea.stage,.ready)
    XCTAssertEqual(session.event,"Kettle ready · collect the tea")
    XCTAssertEqual(session.visitTeaPrompt,"Collect brewed tea")
    XCTAssertTrue(session.performVisitTeaInteraction())
  }

  func testSoloMintTeaCanBePreparedDrunkAndCleanedUpRepeatedly() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    for _ in 0..<2 {
      session.scene.player.position = [48,-11]
      session.yaw = 0
      XCTAssertEqual(session.visitTeaPrompt,"Pick garden mint")
      XCTAssertTrue(session.performVisitTeaInteraction())
      XCTAssertTrue(session.visitTea.mintCollected)
      prepare(&session)
      XCTAssertEqual(session.visitTeaPrompt,"Drink tea")
      XCTAssertTrue(session.performVisitTeaInteraction())
      XCTAssertEqual(session.visitTea.stage,.drunk)
      face(.kitchenTap,from:[53.7,-5.70],session:&session)
      XCTAssertEqual(session.visitTeaPrompt,"Clean up tea")
      XCTAssertTrue(session.performVisitTeaInteraction())
      XCTAssertEqual(session.visitTea.stage,.idle)
      XCTAssertFalse(session.visitTea.mintCollected)
    }
  }

  func testGuestTeaIsHeldForTheSameGuestAndReleasedAfterServing() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = try visitingGuest(1)
    session.scene.player.position = [48,-11]
    session.yaw = 0
    XCTAssertTrue(session.performVisitTeaInteraction())
    let guest = session.bungalowNeighbors.people[1]
    session.scene.player.position = guest.position + [0,0.9]
    session.yaw = 0
    XCTAssertEqual(session.visitTeaPrompt,"Offer tea")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.guestID,1)
    XCTAssertEqual(session.bungalowNeighbors.teaGuestID,1)
    XCTAssertEqual(cos(session.bungalowNeighbors.people[1].heading),-1,accuracy:0.001)
    XCTAssertEqual(session.visitShot?.kind,.welcome(1))
    XCTAssertNil(session.visitTeaPrompt)
    session.skipVisitShot()
    prepare(&session)
    session.scene.player.position = guest.position + [0,0.9]
    session.yaw = 0
    XCTAssertEqual(session.visitTeaPrompt,"Serve tea")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.served)
    XCTAssertEqual(cos(session.bungalowNeighbors.people[1].heading),-1,accuracy:0.001)
    XCTAssertEqual(session.visitShot?.kind,.serve(1))
    XCTAssertTrue(session.event.contains("mint"))
    XCTAssertTrue(session.event.contains("Elena"))
    XCTAssertTrue(session.isApproachingTeaGuest)
    for _ in 0..<110 where session.isApproachingTeaGuest {
      let previous = session.scene.player.position
      tick(&session,1)
      XCTAssertLessThanOrEqual(simd_distance(previous,session.scene.player.position),0.019)
    }
    XCTAssertEqual(session.homePerformance.clip,.giveCup)
    tick(&session,48)
    let recipient = BungalowNeighborMotion.receivingHand(neighbor:session.bungalowNeighbors.people[1]).position
    // Horizontal position of Kavya’s fully extended right palm in the give clip.
    let angle = Float.pi-session.facing
    let contact = session.scene.player.position + SIMD2<Float>(
      cos(angle) * -0.299 + sin(angle) * 0.341, -sin(angle) * -0.299 + cos(angle) * 0.341)
    XCTAssertLessThan(simd_distance(contact,[recipient.x,recipient.z]),0.035)
    XCTAssertGreaterThan(session.cupReachTime,0.70)
    XCTAssertLessThan(session.cupReachTime,0.98)
    tick(&session,322)
    XCTAssertNil(session.bungalowNeighbors.teaGuestID)
    XCTAssertNotEqual(session.bungalowNeighbors.people[1].visit,.visiting)
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.idle)
  }

  func testCancelAndTimeoutReleaseGuestAndResetTea() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = try visitingGuest()
    let guest = session.bungalowNeighbors.people[0]
    session.scene.player.position = guest.position + [0,0.9]
    session.yaw = 0
    XCTAssertTrue(session.performVisitTeaInteraction())
    session.skipVisitShot()
    session.scene.player.position = [47,-4]
    XCTAssertNil(session.visitTeaPrompt)
    XCTAssertTrue(session.canPutTeaAway)
    XCTAssertFalse(session.performVisitTeaInteraction())
    XCTAssertTrue(session.putTeaAway())
    XCTAssertNil(session.bungalowNeighbors.teaGuestID)
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit,.leaving)
    XCTAssertEqual(session.visitTea.stage,.idle)

    var state = BungalowVisitTea()
    state.offer(to:2)
    for _ in 0..<1199 { if case .expired = state.advance(0.1) { XCTFail("expired early") } }
    var expired = false
    for _ in 0..<3 { if case .expired(2) = state.advance(0.1) { expired = true; break } }
    XCTAssertTrue(expired)
    XCTAssertEqual(state.stage,.idle)
  }

  func testQueuedGuestCanVisitAfterTeaCancellation() {
    var neighbors = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for index in 0..<2 {
      for _ in 0..<3 {
        XCTAssertNotNil(neighbors.talk(index,player:[35,-10]))
        for _ in 0..<41 { neighbors.advance(0.1,player:[35,-10],blockers:blockers) }
      }
    }
    XCTAssertNotNil(neighbors.invite(0))
    XCTAssertNotNil(neighbors.invite(1))
    for _ in 0..<1200 where neighbors.people[0].visit != .visiting {
      neighbors.advance(0.1,player:[38,-12],blockers:blockers)
    }
    XCTAssertTrue(neighbors.holdForTea(0))
    for _ in 0..<400 { neighbors.advance(0.1,player:[38,-12],blockers:blockers) }
    XCTAssertEqual(neighbors.people[0].visit,.visiting)
    XCTAssertEqual(neighbors.people[1].visit,.waiting)
    neighbors.releaseTeaGuest(0)
    for _ in 0..<1200 where neighbors.people[1].visit != .visiting {
      neighbors.advance(0.1,player:[38,-12],blockers:blockers)
    }
    XCTAssertEqual(neighbors.people[1].visit,.visiting)
  }

  func testTimeoutReleasesGuestInSession() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = try visitingGuest()
    let guest = session.bungalowNeighbors.people[0]
    session.scene.player.position = guest.position + [0,0.9]
    session.yaw = 0
    XCTAssertTrue(session.performVisitTeaInteraction())
    session.scene.player.position = [38,-12]
    tick(&session,7250)
    XCTAssertEqual(session.visitTea.stage,.idle)
    XCTAssertNil(session.bungalowNeighbors.teaGuestID)
    XCTAssertNotEqual(session.bungalowNeighbors.people[0].visit,.visiting)
  }

  func testGuestResponseDistinguishesPlainAndMint() throws {
    var plain = try visitingGuest()
    XCTAssertTrue(plain.holdForTea(0))
    let plainReply = try XCTUnwrap(plain.receiveTea(0,mint:false))
    var mint = try visitingGuest()
    XCTAssertTrue(mint.holdForTea(0))
    let mintReply = try XCTUnwrap(mint.receiveTea(0,mint:true))
    XCTAssertNotEqual(plainReply,mintReply)
    XCTAssertTrue(mintReply.contains("mint"))
  }

  func testMintCanBePickedAfterOfferingTea() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = try visitingGuest()
    let guest = session.bungalowNeighbors.people[0]
    session.scene.player.position = guest.position + [0,0.9]
    session.yaw = 0
    XCTAssertTrue(session.performVisitTeaInteraction())
    session.skipVisitShot()
    session.scene.player.position = [48,-11]
    session.yaw = 0
    XCTAssertEqual(session.visitTeaPrompt,"Pick garden mint")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertTrue(session.visitTea.mintCollected)
    XCTAssertEqual(session.visitTea.guestID,0)
    XCTAssertEqual(session.visitTea.stage,.offered)
    XCTAssertEqual(session.bungalowNeighbors.teaGuestID,0)
  }

  func testFillFeedbackIsBoundedAndDoesNotBlockBrewing() {
    var tea = BungalowVisitTea()
    tea.fill()
    XCTAssertEqual(tea.fillSeconds,BungalowVisitTea.fillDuration)
    tea.brew()
    XCTAssertEqual(tea.stage,.brewing)
    for _ in 0..<15 { _ = tea.advance(0.1) }
    XCTAssertEqual(tea.fillSeconds,0)
    XCTAssertEqual(tea.stage,.brewing)
  }

  func testBusyCooktopCannotAccidentallyDiscardFilledKettle() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    face(.cooktop,from:[54.7,-3.32],session:&session)
    session.input.key(14,pressed:true)
    tick(&session,1)
    session.input.key(14,pressed:false)
    XCTAssertEqual(session.bungalowActivities.cooking,.heating)
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertTrue(session.performVisitTeaInteraction())
    face(.cooktop,from:[54.7,-3.32],session:&session)
    XCTAssertNil(session.visitTeaPrompt)
    XCTAssertFalse(session.canPutTeaAway)
    XCTAssertFalse(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.filled)
  }

  func testTeaOnCooktopBlocksBothMealPathsUntilCollected() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:["cookFood"],layers:[],expressions:[])
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertTrue(session.performVisitTeaInteraction())
    face(.cooktop,from:[54.7,-3.32],session:&session)
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.brewing)
    func assertMealBlocked(_ session: inout QuarterSession, _ keys: inout BungalowKeyControls) {
      XCTAssertFalse(session.homeActions.contains { $0.id == .cookFood && $0.enabled })
      XCTAssertFalse(keys.prompts(in:session).contains { $0.command == .routine(.cookFood) })
      if case .bungalowFixture(.cooktop,_) = session.interaction { XCTFail("Cooktop fixture is occupied") }
      XCTAssertFalse(keys.prompts(in:session).contains { $0.command == .fixture && $0.label.contains("egg") })
      session.performHomeAction(.cookFood)
      XCTAssertNil(session.activeHomeAction)
      session.input.key(14,pressed:true)
      tick(&session,1)
      session.input.key(14,pressed:false)
      XCTAssertEqual(session.bungalowActivities.cooking,.ready)
    }
    assertMealBlocked(&session,&keys)
    tick(&session,425)
    XCTAssertEqual(session.visitTea.stage,.ready)
    assertMealBlocked(&session,&keys)
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.carrying)
    XCTAssertTrue(session.homeActions.contains { $0.id == .cookFood && $0.enabled })
    guard case .bungalowFixture(.cooktop,_) = session.interaction else { return XCTFail("Cooktop should be available after collecting tea") }
  }

  func testMealRoutineMustFinishAndPanMustBeClearedBeforeTeaBrews() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertTrue(session.performVisitTeaInteraction())
    face(.cooktop,from:[54.7,-3.32],session:&session)
    session.performHomeAction(.cookFood)
    XCTAssertEqual(session.activeHomeAction,.cookFood)
    XCTAssertNil(session.visitTeaPrompt)
    tick(&session,400)
    XCTAssertNil(session.activeHomeAction)
    XCTAssertEqual(session.bungalowActivities.cooking,.cooked)
    XCTAssertNil(session.visitTeaPrompt)
    XCTAssertEqual(session.visitTea.stage,.filled)
    session.input.key(14,pressed:true)
    tick(&session,1)
    session.input.key(14,pressed:false)
    XCTAssertEqual(session.bungalowActivities.cooking,.ready)
    XCTAssertEqual(session.visitTeaPrompt,"Brew tea")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.stage,.brewing)
    XCTAssertTrue(session.canPutTeaAway)
    XCTAssertTrue(session.putTeaAway())
    XCTAssertEqual(session.visitTea.stage,.idle)
    XCTAssertTrue(session.homeActions.contains { $0.id == .cookFood && $0.enabled })
  }

  func testMintAndSoloFillingRemainAvailableWhileGuestVisits() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = try visitingGuest()
    session.scene.player.position = [48,-11]
    session.yaw = 0
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertTrue(session.visitTea.mintCollected)
    face(.kitchenTap,from:[53.7,-5.70],session:&session)
    XCTAssertEqual(session.visitTeaPrompt,"Fill the kettle")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertNil(session.visitTea.guestID)
    XCTAssertEqual(session.visitTea.stage,.filled)
    XCTAssertNil(session.bungalowNeighbors.teaGuestID)
  }

  func testReachGatesRejectWrongSideAndBusyPlayer() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.scene.player.position = [53.7,-5.70]
    session.yaw = .pi
    XCTAssertNil(session.visitTeaPrompt)
    XCTAssertFalse(session.performVisitTeaInteraction())
    session.yaw = 0
    XCTAssertEqual(session.visitTeaPrompt,"Fill the kettle")
    session.input.key(13,pressed:true)
    XCTAssertNil(session.visitTeaPrompt)
    XCTAssertFalse(session.performVisitTeaInteraction())
  }
}
