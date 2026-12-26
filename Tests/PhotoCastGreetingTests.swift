import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class PhotoCastGreetingTests: XCTestCase {
  private func step(_ state: inout QuarterSession, _ frames: Int = 1) {
    for _ in 0..<frames { state.advance(StreetSimulation.fixedStep) }
  }

  private func regionalGreeting() throws -> QuarterSession {
    try IdrisPlaytestStart.session(DistrictLayout.loadRegion())
  }

  private func greet(_ state: inout QuarterSession) {
    state.input.key(14,pressed:true)
    step(&state)
    state.input.key(14,pressed:false)
  }

  func testGreetingEyesLeadThenReleaseAndReset() throws {
    var state = try regionalGreeting()
    state.facing += 0.48
    greet(&state)
    step(&state,3)
    let look = state.greetingEyes.angles
    XCTAssertGreaterThan(look.x,0.04)
    XCTAssertLessThanOrEqual(look.x,0.16)
    XCTAssertLessThanOrEqual(abs(look.y),0.09)
    var interrupted = state
    interrupted.focusLost()
    XCTAssertEqual(interrupted.greetingEyes.angles,.zero)
    step(&state,90)
    XCTAssertEqual(state.greetingEyes.angles,.zero)
  }

  @MainActor func testReciprocalFixationUsesOnePointAndExpires() throws {
    var state = try regionalGreeting()
    greet(&state)
    step(&state,12)
    XCTAssertEqual(state.replyingResident,0)
    let target = try XCTUnwrap(state.replyEyes.fixation)
    XCTAssertLessThan(target.y,0)
    XCTAssertGreaterThan(try XCTUnwrap(state.greetingEyes.fixation).y,0)
    XCTAssertEqual(simd_length(target),1.4,accuracy:0.02)
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Requires fitted cast") }
    for name in ["kavya"] + RegionalResident.roster.map({ $0.name.lowercased() }) {
      let eyes = QuarterPlayRenderer.fittedEyes(try XCTUnwrap(cast.actors[name]))
      XCTAssertEqual(eyes.count,2,name)
      guard eyes.count == 2 else { continue }
      let gaze = name == "kavya" ? state.greetingEyes : state.replyEyes
      let center = (eyes[0].pivot + eyes[1].pivot) * 0.5
      let point = try XCTUnwrap(gaze.fixation)
      for eye in eyes {
        let offset = eye.pivot - center
        let direction = gaze.rotation(offset:offset,axis:eye.axis).act(eye.axis)
        XCTAssertLessThan(simd_distance(direction,simd_normalize(point-offset)),0.0001,name)
      }
    }
    var lost = state
    lost.focusLost()
    XCTAssertNil(lost.replyEyes.fixation)
    XCTAssertNil(lost.replyingResident)
    state.input.key(13,pressed:true)
    step(&state,12)
    XCTAssertNil(state.replyEyes.fixation)
    XCTAssertNil(state.replyingResident)
  }

  func testPlaytestStartsAtIdrisWithLiveControlsAndPreservesDefaultStart() throws {
    let layout = try DistrictLayout.loadRegion()
    var state = try IdrisPlaytestStart.session(layout)
    let actor = try XCTUnwrap(state.regionalLife.local.first(where: { $0.index == 0 }))
    guard case .greetRegional(0) = state.interaction else {
      return XCTFail("Idris must be immediately available")
    }
    XCTAssertFalse(state.scene.driving)
    let toward = simd_normalize(actor.pose.position-state.scene.player.position)
    let camera = Pose(position:.zero,heading:state.yaw).forward
    XCTAssertGreaterThan(simd_dot(camera,toward),0.99)
    XCTAssertGreaterThan(simd_distance(state.scene.player.position,QuarterSession(layout).scene.player.position),1000)
    greet(&state)
    XCTAssertTrue(state.event.hasPrefix("Idris:"))
    step(&state,30)
    XCTAssertGreaterThan(state.kavyaGreetingWeight,0.3)
    XCTAssertGreaterThan(state.idrisGreetingWeight,0.3)
    XCTAssertThrowsError(try IdrisPlaytestStart.session(DistrictLayout.loadQuarter()))
  }

  func testActualIdrisGreetingRisesAndReturnsBeforeHeResumesWalking() throws {
    var state = try regionalGreeting()
    XCTAssertEqual(state.kavyaGreetingWeight,0)
    XCTAssertEqual(state.idrisGreetingWeight,0)
    greet(&state)
    XCTAssertTrue(state.event.hasPrefix("Idris:"))
    var kavyaPeak: Float = 0
    var idrisPeak: Float = 0
    var previousKavya: Float = 0
    var previousIdris: Float = 0
    for _ in 0..<180 {
      step(&state)
      let a = state.kavyaGreetingWeight, b = state.idrisGreetingWeight
      XCTAssertTrue((0...1).contains(a))
      XCTAssertTrue((0...1).contains(b))
      XCTAssertLessThan(abs(a-previousKavya),0.2)
      XCTAssertLessThan(abs(b-previousIdris),0.2)
      if let idris = state.regionalLife.local.first(where: { $0.index == 0 }),
         idris.pose.pace > 0 {
        XCTAssertLessThan(b,0.02,"Gesture should finish before Idris walks")
      }
      kavyaPeak = max(kavyaPeak,a)
      idrisPeak = max(idrisPeak,b)
      previousKavya = a
      previousIdris = b
    }
    XCTAssertGreaterThan(kavyaPeak,0.8)
    XCTAssertGreaterThan(idrisPeak,0.7)
    XCTAssertLessThan(state.kavyaGreetingWeight,0.01)
    XCTAssertLessThan(state.idrisGreetingWeight,0.01)
  }

  func testMovementAndVehicleCancelTheGesture() throws {
    var state = try regionalGreeting()
    greet(&state)
    step(&state,35)
    XCTAssertGreaterThan(state.kavyaGreetingWeight,0.5)
    state.input.key(13,pressed:true)
    step(&state,30)
    XCTAssertLessThan(state.kavyaGreetingWeight,0.01)
    XCTAssertLessThan(state.idrisGreetingWeight,0.01)
    state.input.key(13,pressed:false)
    state.scene.driving = true
    step(&state)
    XCTAssertEqual(state.kavyaGreetingWeight,0)
    XCTAssertEqual(state.idrisGreetingWeight,0)
  }

  func testHouseholdGreetingUsesKavyaGestureWithoutIdrisResponse() throws {
    var state = QuarterSession(try DistrictLayout.loadRegion())
    let shop = RegionalShops.sangam
    state.scene.player.position = shop.shopper
    state.daylightSeconds = 0
    step(&state)
    guard case .greetHousehold(let id,_) = state.interaction,
          id == "regional.sangam.courtyard-07.meera" else {
      return XCTFail("Meera should be available across her counter")
    }
    greet(&state)
    step(&state,35)
    XCTAssertTrue(state.event.contains("Meera"))
    XCTAssertGreaterThan(state.kavyaGreetingWeight,0.5)
    XCTAssertEqual(state.idrisGreetingWeight,0)
    state.focusLost()
    XCTAssertEqual(state.kavyaGreetingWeight,0)
  }
  func testNativeSurveyRecordsGreetingAndCoveredWorkstationTurn() throws {
    var frames = [String]()
    var headings = [Float]()
    var uncoveredWind: Float?
    var shelteredWind: Float?
    let layout = try DistrictLayout.loadRegion()
    try PhotoCastSurvey.run(layout) { state, name, _ in
      frames.append(name)
      if name == "idris-rain-wet-cloth" {
        let actor = try XCTUnwrap(state.regionalLife.local.first(where: { $0.index == 0 }))
        XCTAssertFalse(PhotoCastPreview.sheltered(actor.pose.position,layout:state.layout))
        uncoveredWind = simd_length(state.idrisClimate.wind)
      }
      if name.hasPrefix("idris-shelter-") {
        let actor = try XCTUnwrap(state.regionalLife.local.first(where: { $0.index == 0 }))
        XCTAssertTrue(SagarWorkShelter.roof.contains(actor.pose.position))
        XCTAssertTrue(PhotoCastPreview.sheltered(actor.pose.position,layout:state.layout))
        if name == "idris-shelter-drying" { shelteredWind = simd_length(state.idrisClimate.wind) }
        if name.hasPrefix("idris-shelter-turn-") { headings.append(actor.pose.heading) }
      }
    }
    XCTAssertTrue(frames.contains("greeting-before"))
    XCTAssertTrue(frames.contains("greeting-012"))
    XCTAssertTrue(frames.contains("greeting-after"))
    XCTAssertEqual(headings.count,3)
    XCTAssertGreaterThan(abs(try XCTUnwrap(headings.last)-headings[0]),1.0)
    if PhotoCastPreview.isEnabled(in: layout) {
      XCTAssertLessThan(try XCTUnwrap(shelteredWind),try XCTUnwrap(uncoveredWind)*0.25)
    }
  }

}
