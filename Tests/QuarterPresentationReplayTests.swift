import AegisPlatform
import AppKit
import MetalKit
@testable import MonsoonApplication
import MonsoonWorld
import XCTest
import simd

final class QuarterPresentationReplayTests: XCTestCase {
  func testRegionalOpeningCanGreetFromPavementThenPourAndDrive() throws {
    let region = try DistrictLayout.loadRegion()
    var visits: [String] = []
    var glances = 0
    var step = 0
    var trace = ""
    do {
      try QuarterMotionQA.replay(layout: region, route: .doorwayGreeting, eachStep: { s, objective in
        step += 1
        if step.isMultiple(of: 12) {
          trace = "step \(step), player \(s.scene.player.position), objective \(objective.stage), Dev \(s.dev.phase)"
        }
      }, glanceSample: { _,_,_ in glances += 1 }) { session, name in
        guard let name else { return }
        visits.append(name)
        if name == "prompt" {
          XCTAssertLessThan(session.scene.player.position.x, try XCTUnwrap(region.interiors[4]).bounds.lower.x)
          XCTAssertEqual(session.interaction.prompt, "E · Greet Dev")
        }
        if name == "reply" { XCTAssertTrue(session.event.hasPrefix("Dev:")) }
        if name == "drive" { XCTAssertTrue(session.scene.driving) }
      }
    } catch {
      XCTFail("\(error) after \(visits.last ?? "spawn"), \(trace)")
      return
    }
    XCTAssertEqual(glances, 100)
    for required in ["prompt", "reply", "chai-ready", "drive", "restart"] {
      XCTAssertTrue(visits.contains(required))
    }
  }

  func testCommandFailurePreventsFocusAndResizeResumingPlay() {
    let health = QuarterFrameHealth()
    XCTAssertFalse(health.recordCompletion(success: true))
    XCTAssertFalse(health.shouldPause(requested: false))
    XCTAssertTrue(health.shouldPause(requested: true))
    XCTAssertTrue(health.recordCompletion(success: false))
    XCTAssertTrue(health.failed)
    XCTAssertFalse(health.recordCompletion(success: true))
    XCTAssertFalse(health.recordCompletion(success: false))
    XCTAssertTrue(health.shouldPause(requested: false))
    XCTAssertFalse(QuarterFrameHealth().failed)
  }

  @MainActor
  func testOverlappingFailuresReportOnlyOnce() async {
    let health = QuarterFrameHealth()
    let reports = await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<3 { group.addTask { health.recordCompletion(success: false) } }
      var count = 0
      for await reported in group where reported { count += 1 }
      return count
    }
    XCTAssertEqual(reports, 1)
    XCTAssertTrue(health.failed)
  }

  @MainActor
  func testFailedViewRejectsMovementRestartAndMapKeys() throws {
    _ = NSApplication.shared
    let view = QuarterPlayView(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()),
                               layout: try DistrictLayout.loadQuarter())
    var maps = 0
    view.openMap = { maps += 1 }
    func press(_ code: UInt16, _ letter: String) throws {
      let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, characters: letter,
        charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code))
      view.keyDown(with: key)
    }
    try press(13, "w")
    try press(46, "m")
    XCTAssertNotEqual(view.session.input.axes, .zero)
    XCTAssertEqual(maps, 1)
    XCTAssertTrue(view.frameHealth.recordCompletion(success: false))
    view.releaseLook()
    try press(13, "w")
    try press(15, "r")
    try press(46, "m")
    XCTAssertEqual(view.session.input.axes, .zero)
    XCTAssertFalse(view.session.input.reset)
    XCTAssertEqual(maps, 1)
  }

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
