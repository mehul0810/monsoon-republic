import AegisCore
import Foundation
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowIntimateEveningTests: XCTestCase {
  private func visit(_ id: BungalowNeighborID, relationship: BungalowSocialHistory.Relationship) -> QuarterSession {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    let index = session.bungalowNeighbors.people.firstIndex { $0.id == id }!
    if relationship != .neighbor {
      _ = session.bungalowNeighbors.history.respond(to: .beFriends, from: id, visiting: true)
    }
    if relationship == .dating || relationship == .partner {
      _ = session.bungalowNeighbors.history.respond(to: .date, from: id, visiting: true)
    }
    if relationship == .partner {
      _ = session.bungalowNeighbors.history.respond(to: .commit, from: id, visiting: true)
    }
    let guest = session.bungalowNeighbors.people[index]
    session.scene.player.position = guest.position + [0, -0.9]
    session.yaw = .pi
    if session.inviteBungalowNeighbor(index) {
      session.scene.player.position = [38, -12]
      for _ in 0..<5000 where session.bungalowNeighbors.people[index].visit != .visiting {
        session.advance(StreetSimulation.fixedStep)
      }
    }
    let visitor = session.bungalowNeighbors.people[index]
    XCTAssertEqual(visitor.visit, .visiting, "position=\(visitor.position) people=\(session.bungalowNeighbors.people.map { ($0.name, $0.visit, $0.position) })")
    session.scene.player.position = visitor.position + [0, 0.9]
    session.yaw = 0
    return session
  }

  func testPullBackAndSkipHaveDifferentOutcomesAndReleaseGuest() {
    var session = visit(.idris, relationship: .partner)
    XCTAssertTrue(session.performBungalowIntimate("intimate.goodnight", text: nil))
    XCTAssertNotNil(session.bungalowIntimate.scene)
    XCTAssertTrue(session.pullBackBungalowIntimate())
    XCTAssertEqual(session.bungalowIntimate.progress[.idris].goodnights, 0)
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .visiting)
    XCTAssertTrue(session.performBungalowIntimate("intimate.goodnight", text: nil))
    XCTAssertTrue(session.skipBungalowIntimate())
    XCTAssertEqual(session.bungalowIntimate.progress[.idris].goodnights, 1)
    XCTAssertNil(session.bungalowIntimate.scene)
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .visiting)
    XCTAssertTrue(session.performBungalowIntimate("intimate.goodnight", text: nil))
    XCTAssertTrue(session.event.contains("last time"))
  }

  func testAcceptanceOfDanceDoesNotAuthorizeLiftOrBedroom() {
    var session = visit(.idris, relationship: .partner)
    XCTAssertTrue(session.performBungalowIntimate("intimate.danceLift", text: nil))
    XCTAssertFalse(session.skipBungalowIntimate())
    XCTAssertFalse(session.performBungalowIntimate("intimate.bedroom", text: nil))
    XCTAssertTrue(session.performBungalowIntimate("intimate.lift", text: nil))
    XCTAssertTrue(session.skipBungalowIntimate())
    XCTAssertEqual(session.bungalowIntimate.scene?.phase, .choice)
    XCTAssertFalse(session.performBungalowIntimate("intimate.lift", text: nil))
    XCTAssertTrue(session.performBungalowIntimate("intimate.bedroom", text: nil))
    XCTAssertTrue(session.event.contains("Would you like to go to the bedroom"))
    XCTAssertTrue(session.pullBackBungalowIntimate())
    XCTAssertNil(session.bungalowIntimate.scene)
  }

  func testStayingOverRequiresRoomChoiceAndFriendCannotShareBed() {
    var session = visit(.mahesh, relationship: .friend)
    XCTAssertTrue(session.performBungalowIntimate("intimate.stay", text: nil))
    XCTAssertFalse(session.performBungalowIntimate("intimate.share", text: nil))
    XCTAssertFalse(session.skipBungalowIntimate())
    XCTAssertTrue(session.performBungalowIntimate("intimate.spare", text: nil))
    XCTAssertTrue(session.skipBungalowIntimate())
    XCTAssertEqual(session.cityClock.display, "08:00")
    XCTAssertTrue(session.event.contains("Morning"))
    XCTAssertEqual(session.bungalowIntimate.progress[.mahesh].nightsTogether, 1)
    XCTAssertEqual(session.bungalowIntimate.progress[.idris].nightsTogether, 0)
  }

  func testNpcCanDeclineAndDatingIsNotAnAgreementToKiss() {
    var session = visit(.elena, relationship: .dating)
    XCTAssertTrue(session.performBungalowIntimate("intimate.lapKiss", text: nil))
    XCTAssertTrue(session.event.contains("take that slowly"))
    XCTAssertNil(session.bungalowIntimate.scene)
    XCTAssertFalse(session.performBungalowIntimate("intimate.reunionKiss", text: nil))
  }

  func testProgressRoundTripsWithBoundedCounters() throws {
    var progress = BungalowIntimateEvening.Progress()
    for _ in 0..<5 { progress.complete(.goodnight, with: .elena) }
    progress.complete(.stay, with: .idris)
    let copy = try JSONDecoder().decode(BungalowIntimateEvening.Progress.self,
                                        from: JSONEncoder().encode(progress))
    XCTAssertEqual(copy[.elena].goodnights, 3)
    XCTAssertEqual(copy[.elena].nightsTogether, 0)
    XCTAssertEqual(copy[.idris].nightsTogether, 1)
    XCTAssertTrue(copy.isValid)
  }

  func testUnknownActionAndUnavailablePersonLeaveStateAlone() {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    XCTAssertFalse(session.performBungalowIntimate("intimate.hand", text: nil))
    XCTAssertFalse(session.performBungalowIntimate("intimate.unknown", text: nil))
    XCTAssertNil(session.bungalowIntimate.scene)
  }
}
