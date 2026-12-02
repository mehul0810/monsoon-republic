import AegisCore
import Foundation
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowSoloEveningTests: XCTestCase {
  private func newSession() -> QuarterSession {
    QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
  }

  func testSketchAndPrivateTextRoundTripWithBoundedInput() throws {
    var session = newSession()
    session.scene.player.position = [44.7, -3.5]
    XCTAssertTrue(session.bungalowSoloChoices().contains { $0.id == "solo.sketch" })
    for _ in 0..<3 { XCTAssertTrue(session.performBungalowSolo("solo.sketch", text:nil)) }
    XCTAssertEqual(session.bungalowSolo.progress.sketchSteps, 3)
    XCTAssertFalse(session.performBungalowSolo("solo.sketch", text:nil))
    XCTAssertTrue(session.performBungalowSolo("solo.journal", text:"A quiet evening."))
    XCTAssertTrue(session.performBungalowSolo("solo.draft", text:"Maybe another day."))
    XCTAssertFalse(session.performBungalowSolo("solo.journal", text:String(repeating:"a", count:181)))
    let data = try JSONEncoder().encode(session.bungalowSolo.progress)
    let restored = try JSONDecoder().decode(BungalowSoloEvening.Progress.self, from:data)
    XCTAssertTrue(restored.isValid)
    XCTAssertEqual(restored.journal, "A quiet evening.")
    XCTAssertEqual(restored.messageDraft, "Maybe another day.")
    XCTAssertEqual(restored.sketchSteps, 3)
    XCTAssertTrue(session.performBungalowSolo("solo.journal-read", text:nil))
    XCTAssertTrue(session.event.contains("A quiet evening."))
    session.scene.player.position = [50, -14]
    XCTAssertFalse(session.performBungalowSolo("solo.journal-read", text:nil))
  }

  func testPlantGrowsOnlyAfterCareAndHarvestIsBounded() {
    var session = newSession()
    session.scene.player.position = [47.55, -10.0]
    XCTAssertTrue(session.performBungalowSolo("solo.plant.mint", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.plant, .mint)
    for stage in 1...3 {
      XCTAssertTrue(session.performBungalowSolo("solo.water", text:nil))
      XCTAssertFalse(session.performBungalowSolo("solo.water", text:nil))
      for _ in 0..<149 { session.advanceBungalowSolo(0.1) }
      XCTAssertEqual(session.bungalowSolo.progress.plantCare, stage - 1)
      for _ in 0..<3 { session.advanceBungalowSolo(0.1) }
      XCTAssertEqual(session.bungalowSolo.progress.plantCare, stage)
    }
    XCTAssertTrue(session.performBungalowSolo("solo.harvest", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.plantCare, 1)
    XCTAssertTrue(session.visitTea.mintCollected)
    XCTAssertFalse(session.performBungalowSolo("solo.harvest", text:nil))
    XCTAssertTrue(session.bungalowSolo.progress.isValid)
  }

  func testJasmineCanBeDisplayedAndChilliUsedAtCookedMeal() {
    var flowers = newSession()
    flowers.scene.player.position = [47.55,-10]
    XCTAssertTrue(flowers.performBungalowSolo("solo.plant.jasmine", text:nil))
    flowers.bungalowSolo.progress.plantCare = 3
    XCTAssertTrue(flowers.performBungalowSolo("solo.harvest", text:nil))
    XCTAssertEqual(flowers.bungalowSolo.progress.harvested, .jasmine)
    flowers.scene.player.position = [44.7,-3.5]
    XCTAssertTrue(flowers.performBungalowSolo("solo.jasmine", text:nil))
    XCTAssertTrue(flowers.bungalowSolo.progress.displayJasmine)
    XCTAssertNil(flowers.bungalowSolo.progress.harvested)

    var cooking = newSession()
    cooking.scene.player.position = [47.55,-10]
    XCTAssertTrue(cooking.performBungalowSolo("solo.plant.chilli", text:nil))
    cooking.bungalowSolo.progress.plantCare = 3
    XCTAssertTrue(cooking.performBungalowSolo("solo.harvest", text:nil))
    cooking.scene.player.position = [54.7,-3.32]
    cooking.yaw = 0
    XCTAssertFalse(cooking.performBungalowSolo("solo.chilli", text:nil))
    cooking.input.key(14, pressed:true)
    cooking.advance(StreetSimulation.fixedStep)
    cooking.input.key(14, pressed:false)
    for _ in 0..<310 { cooking.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(cooking.bungalowActivities.cooking, .cooked)
    XCTAssertTrue(cooking.performBungalowSolo("solo.chilli", text:nil))
    XCTAssertNil(cooking.bungalowSolo.progress.harvested)
  }

  func testDraftRequiresConfirmationAndOnlyRecipientRepliesAfterReload() throws {
    var session = newSession()
    XCTAssertNotNil(session.bungalowNeighbors.talk(1, player:[35,-10]))
    session.scene.player.position = [44.7,-3.5]
    XCTAssertTrue(session.performBungalowSolo("solo.draft", text:"Tea tomorrow?"))
    XCTAssertTrue(session.performBungalowSolo("solo.contact.message.Elena", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.messageDraft, "Tea tomorrow?")
    XCTAssertFalse(session.bungalowSolo.progress.awaitingReply)
    XCTAssertTrue(session.performBungalowSolo("solo.contact.cancel", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.messageDraft, "Tea tomorrow?")
    XCTAssertTrue(session.performBungalowSolo("solo.contact.message.Elena", text:nil))
    XCTAssertTrue(session.performBungalowSolo("solo.contact.send", text:nil))
    XCTAssertTrue(session.bungalowSolo.progress.awaitingReply)
    XCTAssertEqual(session.bungalowSolo.progress.sentMessage, "Tea tomorrow?")
    XCTAssertEqual(session.bungalowSolo.progress.sentTo, .elena)

    let restored = try JSONDecoder().decode(BungalowSoloEvening.Progress.self,
                                             from:JSONEncoder().encode(session.bungalowSolo.progress))
    var next = newSession()
    next.bungalowSolo.progress = restored
    var person = next.bungalowNeighbors.people[0]
    next.scene.player.position = person.position + [0,-0.9]
    next.yaw = .pi
    next.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(next.bungalowSolo.progress.awaitingReply)
    person = next.bungalowNeighbors.people[1]
    next.scene.player.position = person.position + [0,-0.9]
    next.yaw = .pi
    next.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(next.bungalowSolo.progress.awaitingReply)
    XCTAssertTrue(next.event.contains("Elena: I read your message"))
  }

  func testPhoneInvitationRequiresSecondActionAndStartsNormalVisit() {
    var session = newSession()
    _ = session.bungalowNeighbors.history.respond(to:.beFriends, from:.idris, visiting:true)
    session.scene.player.position = [44.7,-3.5]
    XCTAssertTrue(session.performBungalowSolo("solo.contact.prepareCall.Idris", text:nil))
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .walking)
    XCTAssertTrue(session.performBungalowSolo("solo.contact.cancel", text:nil))
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .walking)
    XCTAssertTrue(session.performBungalowSolo("solo.contact.prepareCall.Idris", text:nil))
    XCTAssertTrue(session.performBungalowSolo("solo.contact.call", text:nil))
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .waiting)
  }

  func testKeepsakeCanBeFoundDisplayedAndPutAway() throws {
    var session = newSession()
    session.scene.player.position = [46.3,6.3]
    XCTAssertTrue(session.performBungalowSolo("solo.box.letter", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.foundKeepsake, .letter)
    XCTAssertFalse(session.performBungalowSolo("solo.keep.display", text:nil))
    session.scene.player.position = [44.7,-3.5]
    XCTAssertTrue(session.performBungalowSolo("solo.keep.display", text:nil))
    let restored = try JSONDecoder().decode(BungalowSoloEvening.Progress.self,
                                             from:JSONEncoder().encode(session.bungalowSolo.progress))
    XCTAssertEqual(restored.displayKeepsake, .letter)
    XCTAssertTrue(session.performBungalowSolo("solo.keep.putaway", text:nil))
    XCTAssertNil(session.bungalowSolo.progress.displayKeepsake)
  }

  func testRadioCanMoveBetweenRooms() throws {
    var session = newSession()
    session.scene.player.position = [44.7,-3.5]
    XCTAssertTrue(session.performBungalowSolo("solo.radio.take", text:nil))
    XCTAssertTrue(session.bungalowSolo.carryingRadio)
    XCTAssertFalse(session.performBungalowSolo("solo.radio.place.bedroom", text:nil))
    session.scene.player.position = [46.3,6.3]
    XCTAssertTrue(session.performBungalowSolo("solo.radio.place.bedroom", text:nil))
    XCTAssertFalse(session.bungalowSolo.carryingRadio)
    let restored = try JSONDecoder().decode(BungalowSoloEvening.Progress.self,
                                             from:JSONEncoder().encode(session.bungalowSolo.progress))
    XCTAssertEqual(restored.radioRoom, .bedroom)
  }

  func testNapAdvancesTheClockAndCanBeInterrupted() {
    var session = newSession()
    session.scene.player.position = [46,5.5]
    XCTAssertTrue(session.performBungalowSolo("solo.nap", text:nil))
    XCTAssertEqual(session.activeHomeAction, .sleepBed)
    for _ in 0..<735 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(session.daylightSeconds, 70)
    XCTAssertEqual(session.bungalowSolo.napSeconds, 0)

    var interrupted = newSession()
    interrupted.scene.player.position = [46,5.5]
    XCTAssertTrue(interrupted.performBungalowSolo("solo.nap", text:nil))
    for _ in 0..<120 { interrupted.advance(StreetSimulation.fixedStep) }
    interrupted.performHomeAction(.exit)
    for _ in 0..<740 { interrupted.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(interrupted.daylightSeconds, 20)
    XCTAssertEqual(interrupted.bungalowSolo.napSeconds, 0)
  }

  func testPaperBoatRequiresRainAndHasFiniteLifetime() {
    var session = newSession()
    session.scene.player.position = [47.55,-10]
    XCTAssertFalse(session.performBungalowSolo("solo.boat", text:nil))
    session.weather.advance(35)
    XCTAssertTrue(session.performBungalowSolo("solo.boat", text:nil))
    XCTAssertGreaterThan(session.bungalowSolo.boatSeconds, 0)
    XCTAssertFalse(session.performBungalowSolo("solo.boat", text:nil))
    for _ in 0..<205 { session.advanceBungalowSolo(0.1) }
    XCTAssertEqual(session.bungalowSolo.boatSeconds, 0)
    XCTAssertTrue(session.performBungalowSolo("solo.boat", text:nil))
  }

  func testLampRepairIsAvailableOnlyAtVerandaAndPersists() throws {
    var session = newSession()
    XCTAssertFalse(session.performBungalowSolo("solo.lamp", text:nil))
    session.scene.player.position = [45.5,-9.5]
    XCTAssertTrue(session.performBungalowSolo("solo.lamp", text:nil))
    XCTAssertFalse(session.performBungalowSolo("solo.lamp", text:nil))
    let data = try JSONEncoder().encode(session.bungalowSolo.progress)
    let restored = try JSONDecoder().decode(BungalowSoloEvening.Progress.self, from:data)
    XCTAssertTrue(restored.isValid)
    XCTAssertTrue(restored.lampRepaired)
  }

  func testInvalidPersistedValuesAreRejected() {
    var progress = BungalowSoloEvening.Progress()
    progress.sketchSteps = -1
    XCTAssertFalse(progress.isValid)
    progress.sketchSteps = 0
    progress.plantCare = 2
    XCTAssertFalse(progress.isValid)
    progress.plant = .jasmine
    progress.journal = "before\n after"
    XCTAssertFalse(progress.isValid)
  }

  @MainActor
  func testRecordVolumeAndFictionalRadioAdvanceWithoutOverflow() {
    var session = newSession()
    session.scene.player.position = [44.7, -3.5]
    XCTAssertTrue(session.performBungalowSolo("solo.audio.record", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.audio, .record)
    XCTAssertTrue(session.performBungalowSolo("solo.volume.up", text:nil))
    XCTAssertFalse(session.performBungalowSolo("solo.volume.up", text:nil))
    XCTAssertTrue(session.performBungalowSolo("solo.audio.cricket", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.audio, .cricket)
    for _ in 0..<925 { session.advanceBungalowSolo(0.1) }
    XCTAssertEqual(session.bungalowSolo.progress.cricketBall, 5)
    XCTAssertTrue(session.bungalowSolo.progress.isValid)
    XCTAssertTrue(session.performBungalowSolo("solo.cricket.score", text:nil))
    XCTAssertTrue(session.event.contains("Ninety for three"))
    XCTAssertTrue(session.performBungalowSolo("solo.audio.off", text:nil))
    XCTAssertEqual(session.bungalowSolo.progress.audio, .off)
    let record = BungalowSoloAudio.wave(for:.record)
    let radio = BungalowSoloAudio.wave(for:.cricket)
    XCTAssertEqual(record.prefix(4), Data("RIFF".utf8))
    XCTAssertEqual(record.count, 44 + 22_050 * 8 * 2)
    XCTAssertEqual(radio.count, record.count)
    XCTAssertNotEqual(record, radio)
  }

  func testPropMeshesAreBoundedAndNonempty() {
    for prop in BungalowSoloProp.allCases {
      let mesh = prop.mesh()
      XCTAssertFalse(mesh.batches.isEmpty)
      let vertices = mesh.batches.values.flatMap { $0 }
      XCTAssertFalse(vertices.isEmpty)
      XCTAssertTrue(vertices.allSatisfy {
        $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite
          && abs($0.p.x) < 1 && abs($0.p.y) < 1 && abs($0.p.z) < 1
      })
    }
  }
}
