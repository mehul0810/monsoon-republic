import AegisPlatform
@testable import MonsoonApplication
import MonsoonWorld
import XCTest

final class QuarterPresentationReplayTests: XCTestCase {
  @MainActor
  func testReplayCoversTheFullRouteAndFitsTheCaptureBudget() async throws {
    let layout = try DistrictLayout.loadQuarter()
    let replay = try QuarterPresentationReplay(layout: layout)
    let first = try XCTUnwrap(replay.frames.first)
    let last = try XCTUnwrap(replay.frames.last)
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
}
