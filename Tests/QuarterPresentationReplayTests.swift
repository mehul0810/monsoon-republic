import AegisPlatform
@testable import MonsoonApplication
import MonsoonWorld
import XCTest
import simd

final class QuarterPresentationReplayTests: XCTestCase {
  @MainActor
  func testReplayCoversTheFullRouteAndFitsTheCaptureBudget() async throws {
    let layout = try DistrictLayout.loadQuarter()
    let replay = try QuarterPresentationReplay(layout: layout)
    let first = try XCTUnwrap(replay.frames.first)
    let last = try XCTUnwrap(replay.frames.last)
    XCTAssertFalse(replay.frames.contains { $0.session.dev.acknowledged })
    XCTAssertEqual(first.session.scene.player.position, layout.playerStart)
    XCTAssertEqual(first.objective.stage, .visitRoom)
    XCTAssertTrue(replay.frames.contains { $0.objective.stage == .driveToMarker && $0.session.teaFill == 1 })
    XCTAssertTrue(replay.frames.contains { $0.session.scene.driving && $0.objective.stage == .complete })
    XCTAssertEqual(last.session.scene.player.position, layout.playerStart)
    XCTAssertFalse(last.session.scene.driving)
    XCTAssertEqual(last.objective.stage, .visitRoom)
    XCTAssertEqual(replay.totalSubmissions - replay.recordedSubmissions, replay.frames.count)
    XCTAssertLessThanOrEqual(replay.recordedSubmissions, NativePresentationCapture.maximumSubmissions)
  }

  @MainActor
  func testDevVisitShowsEligibleGreetingBeforeEnteringTheShopAndDriving() async throws {
    let layout = try DistrictLayout.loadQuarter()
    let replay = try QuarterPresentationReplay(layout: layout, visitDev: true)
    let frames = replay.frames
    let reply = try XCTUnwrap(frames.firstIndex { $0.session.dev.acknowledged })
    let prior = try XCTUnwrap(frames[..<reply].last)
    guard case .greet(.dev) = prior.session.interaction else {
      return XCTFail("E must target Dev immediately before the greeting")
    }
    XCTAssertEqual(prior.session.interaction.prompt, "E · Greet Dev")
    XCTAssertFalse(prior.session.spokenLine && prior.session.eventTime > 0)
    XCTAssertFalse(prior.session.canServeTea)
    XCTAssertEqual(prior.objective.stage, .visitRoom)
    let towardDev = simd_normalize(prior.session.dev.position - prior.session.scene.player.position)
    XCTAssertGreaterThan(simd_dot(prior.session.scene.player.forward, towardDev), 0.55)
    let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
    XCTAssertLessThan(prior.session.scene.player.position.x, room.bounds.lower.x)
    XCTAssertTrue(frames[..<reply].contains { $0.session.dev.stride > 0.7 })
    let entrance = try XCTUnwrap(frames.firstIndex { $0.objective.stage == .driveToMarker })
    XCTAssertLessThan(reply, entrance)
    guard reply < entrance else { return }
    let greeting = try XCTUnwrap(frames[reply..<entrance].first {
      $0.session.dev.gesture > 0.9 && $0.session.spokenLine && $0.session.event.hasPrefix("Dev:")
    })
    XCTAssertTrue(greeting.session.shoulderView)
    XCTAssertEqual(greeting.session.zoomScale, 1)
    XCTAssertFalse(greeting.session.observingTea)
    XCTAssertEqual(prior.session.scene.player.position, greeting.session.scene.player.position)
    XCTAssertEqual(prior.session.yaw, greeting.session.yaw)
    XCTAssertEqual(prior.session.pitch, greeting.session.pitch)
    XCTAssertFalse(frames[entrance].session.scene.driving)
    let boarding = try XCTUnwrap(frames.firstIndex { $0.session.transfer?.entering == true })
    XCTAssertLessThan(entrance, boarding)
    XCTAssertTrue(frames[boarding...].contains { $0.session.scene.driving && $0.objective.stage == .complete })
    let promptSteps = frames[..<reply].reversed().prefix {
      if case .greet(.dev) = $0.session.interaction { return true }
      return false
    }.count
    XCTAssertGreaterThanOrEqual(promptSteps, 36)
    print("Prepared Dev route · \(frames.count) steps · \(promptSteps) eligible before E · "
      + "greeting \(reply + 1) · threshold \(entrance + 1) · boarding \(boarding + 1)")
    XCTAssertEqual(frames.last?.objective.stage, .visitRoom)
    XCTAssertLessThanOrEqual(replay.recordedSubmissions, NativePresentationCapture.maximumSubmissions)
  }
}
