import Foundation
import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowCoupleEveningTests: XCTestCase {
  func testCarromConsumesCoinsAndCompletesWithoutAnExtraShot() throws {
    var evening = BungalowCoupleEvening()
    evening.startGame(index: 0, rule: .standard)
    XCTAssertEqual(evening.game?.remaining, [2, 2, 2])
    let first = try XCTUnwrap(evening.shoot(lane: 2, guestID: .idris))
    XCTAssertTrue(first.contains("Kavya pockets"))
    XCTAssertTrue(first.contains("Idris pockets"))
    XCTAssertEqual(evening.game?.remaining, [1, 2, 1])
    XCTAssertEqual(evening.game?.playerScore, 1)
    XCTAssertEqual(evening.game?.guestScore, 1)
    _ = evening.shoot(lane: 2, guestID: .idris)
    _ = evening.shoot(lane: 1, guestID: .idris)
    XCTAssertEqual(evening.game?.remaining, [0, 0, 0])
    XCTAssertEqual(evening.progress[.idris].lastGame, "draw")
    XCTAssertNil(evening.progress[.elena].lastGame)
    let choices = evening.choices(guest: 0, person: BungalowNeighbors().people[0])
    // An outdoor neighbor cannot be used as a substitute for the guest.
    XCTAssertTrue(choices.isEmpty)
  }

  func testEmptyLaneMissesAndPauseCannotAdvance() throws {
    var evening = BungalowCoupleEvening()
    evening.startGame(index: 1, rule: .standard)
    evening.pauseGame(true)
    XCTAssertNil(evening.shoot(lane: 0, guestID: .elena))
    XCTAssertEqual(evening.game?.remaining, [2, 2, 2])
    evening.pauseGame(false)
    _ = evening.shoot(lane: 0, guestID: .elena)
    _ = evening.shoot(lane: 0, guestID: .elena)
    let missed = try XCTUnwrap(evening.shoot(lane: 0, guestID: .elena))
    XCTAssertTrue(missed.contains("misses"))
    XCTAssertEqual(evening.game?.playerScore, 2)
  }

  func testExtraTurnEndsOnlyAfterAllPiecesArePocketed() {
    var evening = BungalowCoupleEvening()
    evening.startGame(index: 0, rule: .extraTurn)
    for lane in [0, 0, 1, 1, 2, 2] {
      XCTAssertNotNil(evening.shoot(lane: lane, guestID: .idris))
    }
    XCTAssertEqual(evening.game?.playerScore, 6)
    XCTAssertEqual(evening.game?.guestScore, 0)
    XCTAssertEqual(evening.progress[.idris].lastGame, "Kavya")
  }

  func testVisualsTrackTheSameCoinsAsTheGame() {
    var evening = BungalowCoupleEvening()
    XCTAssertFalse(BungalowCoupleVisual.board.isVisible(in: evening))
    evening.startGame(index: 2, rule: .standard)
    XCTAssertTrue(BungalowCoupleVisual.allCases.filter { $0 != .lampNearDoor && $0 != .lampNearWindow }
      .allSatisfy { $0.isVisible(in: evening) })
    _ = evening.shoot(lane: 0, guestID: .mahesh)
    XCTAssertTrue(BungalowCoupleVisual.leftNear.isVisible(in: evening))
    XCTAssertFalse(BungalowCoupleVisual.leftFar.isVisible(in: evening))
    XCTAssertTrue(BungalowCoupleVisual.rightNear.isVisible(in: evening))
    XCTAssertFalse(BungalowCoupleVisual.rightFar.isVisible(in: evening))
    evening.stopGame()
    XCTAssertFalse(BungalowCoupleVisual.board.isVisible(in: evening))
  }

  func testPlayableVisitCanPlanShootPauseAndPutAwayTheBoard() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    let person = session.bungalowNeighbors.people[0]
    for _ in 0..<3 {
      XCTAssertNotNil(session.bungalowNeighbors.talk(0, player: person.position + [0, -1]))
      for _ in 0..<41 {
        session.bungalowNeighbors.advance(0.1, player: [38, -12],
          blockers: KavyaBungalow.layout.pedestrianObstacles + session.bungalowDoors.blockers)
      }
    }
    XCTAssertNotNil(session.bungalowNeighbors.invite(0))
    for _ in 0..<1200 where session.bungalowNeighbors.people[0].visit != .visiting {
      session.bungalowNeighbors.advance(0.1, player: [38, -12],
        blockers: KavyaBungalow.layout.pedestrianObstacles + session.bungalowDoors.blockers)
    }
    let guest = session.bungalowNeighbors.people[0]
    XCTAssertEqual(guest.visit, .visiting)
    session.scene.player.position = guest.position + [0, 0.9]
    session.yaw = 0
    XCTAssertEqual(session.focusedBungalowNeighbor, 0)
    XCTAssertTrue(session.bungalowCoupleChoices().contains { $0.id == "couple.carrom.plan" })
    XCTAssertTrue(session.performBungalowCouple("couple.carrom.plan", text: nil))
    XCTAssertTrue(session.performBungalowCouple("couple.carrom.rule.standard", text: nil))
    XCTAssertTrue(BungalowCoupleVisual.board.isVisible(in: session.bungalowCouple))
    for _ in 0..<360 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .visiting)
    XCTAssertTrue(session.performBungalowCouple("couple.carrom.shot.0", text: nil))
    XCTAssertEqual(session.bungalowCouple.game?.playerScore, 1)
    XCTAssertTrue(session.performBungalowCouple("couple.carrom.pause", text: nil))
    XCTAssertFalse(session.performBungalowCouple("couple.carrom.shot.0", text: nil))
    XCTAssertTrue(session.performBungalowCouple("couple.carrom.stop", text: nil))
    XCTAssertFalse(BungalowCoupleVisual.board.isVisible(in: session.bungalowCouple))
    XCTAssertTrue(session.performBungalowCouple("couple.lamp.plan", text: nil))
    XCTAssertTrue(session.performBungalowCouple("couple.lamp.window", text: nil))
    XCTAssertTrue(BungalowCoupleVisual.lampNearWindow.isVisible(in: session.bungalowCouple))
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .beFriends))
    XCTAssertTrue(session.performBungalowCouple("couple.key.knock", text: nil))
    XCTAssertNotNil(session.bungalowCouple.invitationLine(for: .idris))
    XCTAssertTrue(session.performBungalowCouple("couple.howareyou", text: nil))
    XCTAssertTrue(session.performBungalowCouple("couple.care.interrupt", text: nil))
    XCTAssertTrue(session.performBungalowCouple("couple.apologize", text: nil))
    XCTAssertNotNil(session.bungalowCouple.visitCallback(for: .idris))
    XCTAssertNil(session.bungalowCouple.visitCallback(for: .elena))
    XCTAssertTrue(session.performBungalowCouple("couple.key.return", text: nil))
    XCTAssertNil(session.bungalowCouple.invitationLine(for: .idris))
  }

  func testGatheringRoutesASecondGuestAndReleasesBoth() {
    var neighbors = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for index in [0, 1] {
      for _ in 0..<3 {
        XCTAssertNotNil(neighbors.talk(index, player: [35, -10]))
        for _ in 0..<41 { neighbors.advance(0.1, player: [38, -12], blockers: blockers) }
      }
    }
    XCTAssertNotNil(neighbors.invite(0))
    for _ in 0..<1200 where neighbors.people[0].visit != .visiting {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertEqual(neighbors.people[0].visit, .visiting)
    XCTAssertNotNil(neighbors.inviteForGathering(host: 0, guest: 1, player: [38, -12]))
    for _ in 0..<800 where neighbors.people[1].visit != .visiting {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertEqual(neighbors.people[0].visit, .visiting)
    XCTAssertEqual(neighbors.people[1].visit, .visiting)
    XCTAssertGreaterThan(simd_distance(neighbors.people[0].position, neighbors.people[1].position), 0.65)
    let evening = BungalowCoupleEvening()
    XCTAssertTrue(evening.choices(guest: 1, person: neighbors.people[1], neighbors: neighbors).isEmpty)
    XCTAssertTrue(evening.choices(guest: 0, person: neighbors.people[0], neighbors: neighbors)
      .contains { $0.id == "couple.group.talk" })
    neighbors.endGathering()
    for _ in 0..<1200 where neighbors.people[1].visit != .walking {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertEqual(neighbors.people[1].visit, .walking)
    XCTAssertNil(neighbors.groupHostID)
    XCTAssertNil(neighbors.groupGuestID)
  }

  func testGuestWalksThroughKitchenDoorAndReturns() {
    var neighbors = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      XCTAssertNotNil(neighbors.talk(0, player: [35, -10]))
      for _ in 0..<41 { neighbors.advance(0.1, player: [38, -12], blockers: blockers) }
    }
    XCTAssertNotNil(neighbors.invite(0))
    for _ in 0..<1200 where neighbors.people[0].visit != .visiting {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertTrue(neighbors.startSharedKitchen(0, player: [38, -12]))
    for _ in 0..<600 where neighbors.kitchenRoute?.phase != .atCounter {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertEqual(neighbors.kitchenRoute?.phase, .atCounter)
    XCTAssertGreaterThan(neighbors.people[0].position.x, 52.7)
    neighbors.finishSharedKitchen(0)
    for _ in 0..<600 where neighbors.kitchenRoute != nil {
      neighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    XCTAssertNil(neighbors.kitchenRoute)
    XCTAssertEqual(neighbors.people[0].visit, .visiting)
    XCTAssertLessThan(simd_distance(neighbors.people[0].position, [50, -6.9]), 0.06)
  }

  func testSharedKitchenRecordsOnlyACompletedCooktopRoutine() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    let blockers = KavyaBungalow.layout.pedestrianObstacles + session.bungalowDoors.blockers
    for _ in 0..<3 {
      XCTAssertNotNil(session.bungalowNeighbors.talk(0, player: [35, -10]))
      for _ in 0..<41 { session.bungalowNeighbors.advance(0.1, player: [38, -12], blockers: blockers) }
    }
    XCTAssertNotNil(session.bungalowNeighbors.invite(0))
    for _ in 0..<1200 where session.bungalowNeighbors.people[0].visit != .visiting {
      session.bungalowNeighbors.advance(0.1, player: [38, -12], blockers: blockers)
    }
    let guest = session.bungalowNeighbors.people[0]
    session.scene.player.position = guest.position + [0, 0.9]
    session.yaw = 0
    XCTAssertTrue(session.performBungalowCouple("couple.kitchen.start", text: nil))
    session.scene.player.position = [38, -12]
    for _ in 0..<3000 where session.bungalowNeighbors.kitchenRoute?.phase != .atCounter {
      session.advance(StreetSimulation.fixedStep)
    }
    XCTAssertEqual(session.bungalowNeighbors.kitchenRoute?.phase, .atCounter)
    XCTAssertNil(session.bungalowCouple.progress[.idris].sharedMeal)
    session.scene.player.position = HomeAction.cookFood.stance
    session.performHomeAction(.cookFood)
    XCTAssertEqual(session.activeHomeAction, .cookFood)
    for _ in 0..<600 where session.bungalowCouple.progress[.idris].sharedMeal != true {
      session.advance(StreetSimulation.fixedStep)
    }
    XCTAssertEqual(session.bungalowActivities.cooking, .cooked)
    XCTAssertEqual(session.bungalowCouple.progress[.idris].sharedMeal, true)
    XCTAssertNil(session.bungalowCouple.progress[.elena].sharedMeal)
  }

  func testLampKeyAndCareAreScopedAndPersisted() throws {
    var evening = BungalowCoupleEvening()
    evening.progress.readingLamp = .nearWindow
    var memory = evening.progress[.elena]
    memory.spareKey = .knockFirst
    memory.callback = .listened
    evening.progress[.elena] = memory
    XCTAssertTrue(BungalowCoupleVisual.lampNearWindow.isVisible(in: evening))
    XCTAssertFalse(BungalowCoupleVisual.lampNearDoor.isVisible(in: evening))
    XCTAssertTrue(try XCTUnwrap(evening.invitationLine(for: .elena)).contains("knock"))
    XCTAssertNil(evening.invitationLine(for: .idris))
    let roundTrip = try JSONDecoder().decode(BungalowCoupleEvening.Progress.self,
      from: JSONEncoder().encode(evening.progress))
    evening.progress = roundTrip
    XCTAssertNotNil(evening.visitCallback(for: .elena))
    XCTAssertNil(evening.visitCallback(for: .elena))
    XCTAssertNil(evening.visitCallback(for: .idris))
    XCTAssertTrue(evening.progress.isValid)
    evening.progress.readingLamp = .nearDoor
    XCTAssertTrue(BungalowCoupleVisual.lampNearDoor.isVisible(in: evening))
    XCTAssertFalse(BungalowCoupleVisual.lampNearWindow.isVisible(in: evening))
  }

  func testMemoriesRoundTripWithBoundedTextAndRemainPerPerson() throws {
    var progress = BungalowCoupleEvening.Progress()
    var elena = progress[.elena]
    elena.phrase = "First rain"
    elena.carromRule = .extraTurn
    elena.bookLent = true
    progress[.elena] = elena
    let decoded = try JSONDecoder().decode(BungalowCoupleEvening.Progress.self,
                                           from: JSONEncoder().encode(progress))
    XCTAssertEqual(decoded, progress)
    XCTAssertTrue(decoded.isValid)
    XCTAssertNil(decoded[.idris].phrase)
    XCTAssertFalse(BungalowCoupleEvening.validPhrase(String(repeating: "x", count: 49)))
    XCTAssertFalse(BungalowCoupleEvening.validPhrase("a\nb"))
    XCTAssertFalse(BungalowCoupleEvening.validPhrase("  "))
  }
}
