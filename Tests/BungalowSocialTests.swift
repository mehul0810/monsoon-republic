import AegisCore
import AppKit
import MetalKit
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowSocialTests: XCTestCase {
  private func face(_ index: Int, in session: inout QuarterSession) {
    let person = session.bungalowNeighbors.people[index]
    let nearby: SIMD2<Float> = person.visit == .visiting ? [0, 0.9] : [0, -0.9]
    session.scene.player.position = person.position + nearby
    session.yaw = nearby.y > 0 ? 0 : .pi
  }

  private func visit(_ index: Int, in session: inout QuarterSession) {
    face(index, in: &session)
    XCTAssertTrue(session.inviteBungalowNeighbor(index))
    session.scene.player.position = [38, -12]
    for _ in 0..<5_000 where session.bungalowNeighbors.people[index].visit != .visiting {
      session.advance(StreetSimulation.fixedStep)
    }
    XCTAssertEqual(session.bungalowNeighbors.people[index].visit, .visiting)
    face(index, in: &session)
  }

  private func becomeFamiliar(with index: Int, in session: inout QuarterSession) {
    var controls = BungalowKeyControls(clips: [], layers: [], expressions: [])
    for _ in 0..<3 {
      face(index, in: &session)
      XCTAssertTrue(controls.press(14, in: &session))
      for _ in 0..<245 { session.advance(StreetSimulation.fixedStep) }
    }
    XCTAssertEqual(session.bungalowNeighbors.people[index].bond, 3)
  }

  private func newSession() -> QuarterSession {
    QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
  }

  private func temporarySave() throws -> BungalowSocialSave {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return BungalowSocialSave(url: directory.appendingPathComponent("relationships.json"))
  }

  func testPhotoCastPreviewUsesAnIsolatedRelationshipSaveDirectory() {
    let support = FileManager.default.temporaryDirectory.appendingPathComponent("monsoon-save-isolation", isDirectory: true)
    let stable = BungalowSocialSave.playerFile(in: support, isolatedPreview: false)
    let preview = BungalowSocialSave.playerFile(in: support, isolatedPreview: true)

    XCTAssertEqual(stable.deletingLastPathComponent().lastPathComponent, "Monsoon Republic")
    XCTAssertEqual(preview.deletingLastPathComponent().lastPathComponent, "Monsoon Republic Photo Cast Preview")
    XCTAssertNotEqual(stable, preview)
    XCTAssertTrue(PhotoCastPreview.isEnabled(environment: ["MONSOON_PHOTO_CAST":"1"], bundled: false))
    XCTAssertFalse(PhotoCastPreview.isEnabled(environment: ["MONSOON_PHOTO_CAST":"0"], bundled: true))
    XCTAssertTrue(PhotoCastPreview.isEnabled(environment: [:], bundled: true))
    XCTAssertTrue(PhotoCastPreview.isEnabled(environment: [:], bundled: false, regional: true))
    XCTAssertFalse(PhotoCastPreview.isEnabled(environment: [:], bundled: false, regional: false))
    XCTAssertFalse(PhotoCastPreview.isEnabled(environment: ["MONSOON_PHOTO_CAST":"0"], bundled: true, regional: true))
    XCTAssertTrue(PhotoCastPreview.isEnabled(environment: ["MONSOON_PHOTO_CAST":"1"], bundled: false, regional: false))
    XCTAssertFalse(PhotoCastPreview.isolatesPlayerSaves(environment: [:], bundled: false))
    XCTAssertTrue(PhotoCastPreview.isolatesPlayerSaves(environment: ["MONSOON_PHOTO_CAST":"1"], bundled: false))
    XCTAssertTrue(PhotoCastPreview.isolatesPlayerSaves(environment: ["MONSOON_PHOTO_CAST":"0"], bundled: true))
  }

  func testPhotoCastPostureUsesBoundedDedicatedUniformValues() {
    XCTAssertEqual(PhotoCastPosture(turn: 0.4, speed: 2.6, greeting: 0.75).uniform,
                   SIMD4<Float>(0.4, 2.6, 1, 0.75))
    XCTAssertEqual(PhotoCastPosture(turn: .infinity, speed: -3, greeting: 3).uniform,
                   SIMD4<Float>(0, 0, 1, 1))
  }

  @MainActor
  func testNativeConversationKeyTargetsOnlyTheFocusedNeighbor() throws {
    _ = NSApplication.shared
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let view = QuarterPlayView(device: device, layout: KavyaBungalow.layout)
    view.homeKeys = BungalowKeyControls(clips: [], layers: [], expressions: [])
    var opened: [Int] = []
    view.openConversation = { opened.append($0) }
    func pressN(repeatKey: Bool = false) throws {
      let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, characters: "n", charactersIgnoringModifiers: "n",
        isARepeat: repeatKey, keyCode: BungalowKeyControls.conversationKey))
      view.keyDown(with: event)
    }
    try pressN()
    XCTAssertTrue(opened.isEmpty)
    face(1, in: &view.session)
    XCTAssertEqual(view.session.bungalowRelationshipLabel, "Elena · Neighbor")
    try pressN()
    try pressN(repeatKey: true)
    XCTAssertEqual(opened, [1])
    face(2, in: &view.session)
    try pressN()
    XCTAssertEqual(opened, [1, 2])
    view.session.yaw = 0
    XCTAssertNil(view.session.bungalowRelationshipLabel)
    XCTAssertFalse(view.session.bungalowConversation(with: 2, choice: .compliment))
  }

  func testTypedOutfitMemorySurvivesReloadAndOnlyItsRecipientRecallsIt() throws {
    let store = try temporarySave()
    var first = newSession()
    becomeFamiliar(with: 1, in: &first)
    visit(1, in: &first)
    let text = "  I like that green dress on you!  "
    XCTAssertTrue(first.bungalowConversation(with: 1, typed: text))
    XCTAssertTrue(first.event.hasPrefix("Kavya: " + text + "\nElena:"))
    XCTAssertEqual(first.bungalowNeighbors.history[.elena].dressMemory?.outfit, .elenaGreenDress)
    XCTAssertEqual(first.bungalowNeighbors.history[.elena].dressMemory?.occasion, .atHome)
    XCTAssertNil(first.bungalowNeighbors.history[.idris].outfitMemory)
    XCTAssertTrue(first.bungalowConversation(with: 1, choice: .beFriends))
    let saved = first.bungalowNeighbors.history
    try store.write(saved, replacing: BungalowSocialHistory())

    var next = newSession()
    next.bungalowNeighbors.history = try store.load()
    visit(1, in: &next)
    for _ in 0..<300 { next.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(next.event.contains("green dress on my last visit"), next.event)
    XCTAssertEqual(next.bungalowRelationshipLabel, "Elena · Friend")
    XCTAssertEqual(next.bungalowNeighbors.history[.elena].dressMemory?.recalled, true)
    XCTAssertNil(next.bungalowNeighbors.history[.idris].outfitMemory)
    try store.write(next.bungalowNeighbors.history, replacing: saved)
    var restored = try store.load()
    XCTAssertNil(restored.recallOutfit(for: .elena, wearing: .elenaGreenDress))
    XCTAssertNil(restored.recallOutfit(for: .mahesh))
  }

  func testUnsupportedTextDoesNotAssumeAnOutfitOrChangeTheRelationship() {
    var session = newSession()
    face(1, in: &session)
    XCTAssertTrue(session.bungalowConversation(with: 1, typed: "I like that green dress in the photo."))
    XCTAssertTrue(session.event.contains("Which dress?"))
    XCTAssertTrue(session.bungalowConversation(with: 1, typed: "I don't like your outfit."))
    XCTAssertFalse(session.bungalowConversation(with: 1, typed: String(repeating: "A", count: 181)))
    XCTAssertNil(session.bungalowNeighbors.history[.elena].dressMemory)
    XCTAssertEqual(session.bungalowRelationshipLabel, "Elena · Neighbor")
  }

  func testBreakupReleasesTheTeaGuestAndAllowsReconciliation() {
    var session = newSession()
    becomeFamiliar(with: 0, in: &session)
    visit(0, in: &session)
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .beFriends))
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .date))
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .commit))
    XCTAssertEqual(session.bungalowRelationshipLabel, "Idris · Partner")
    XCTAssertTrue(session.performVisitTeaInteraction())
    XCTAssertEqual(session.visitTea.guestID, 0)
    session.skipVisitShot()
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .breakUp))
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit, .leaving)
    XCTAssertEqual(session.bungalowRelationshipLabel, "Idris · Ex-partner")
    XCTAssertNil(session.bungalowNeighbors.teaGuestID)
    XCTAssertEqual(session.visitTea.stage, .idle)
    session.scene.player.position = [38, -12]
    for _ in 0..<5_000 where session.bungalowNeighbors.people[0].visit != .walking {
      session.advance(StreetSimulation.fixedStep)
    }
    visit(0, in: &session)
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .beFriends))
    XCTAssertEqual(session.bungalowRelationshipLabel, "Idris · Friend")
    XCTAssertEqual(session.bungalowNeighbors.history[.idris].formerRelationship, .partner)
    XCTAssertTrue(session.bungalowConversation(with: 0, choice: .reconnect))
    XCTAssertEqual(session.bungalowRelationshipLabel, "Idris · Dating")
  }

  func testPrivacyAndIndependentRelationshipChoices() {
    var history = BungalowSocialHistory()
    for id in BungalowNeighborID.allCases { _ = history.respond(to: .beFriends, from: id, visiting: true) }
    _ = history.respond(to: .date, from: .mahesh, visiting: true)
    XCTAssertEqual(history[.mahesh].relationship, .friend)
    for choice in [BungalowSocialHistory.Choice.date, .commit, .beExclusive] {
      _ = history.respond(to: choice, from: .idris, visiting: true)
    }
    XCTAssertTrue(history[.idris].exclusive)
    let response = history.respond(to: .date, from: .elena, visiting: true)
    XCTAssertFalse(response.contains("Idris"))
    XCTAssertEqual(history[.elena].relationship, .friend)
    _ = history.respond(to: .breakUp, from: .idris, visiting: true)
    _ = history.respond(to: .date, from: .elena, visiting: true)
    XCTAssertEqual(history[.elena].relationship, .dating)
    XCTAssertTrue(history.isValid)
  }

  func testFriendCanAskToVisitAndWaitsForThePlayersInvitation() {
    var session = newSession()
    _ = session.bungalowNeighbors.history.respond(to: .beFriends, from: .elena, visiting: true)
    face(1, in: &session)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(session.event.contains(BungalowNeighborID.elena.visitRequest))
    XCTAssertEqual(session.bungalowNeighbors.people[1].visit, .walking)
    XCTAssertTrue(session.inviteBungalowNeighbor(1))
    XCTAssertEqual(session.bungalowNeighbors.people[1].visit, .waiting)
  }

  func testCorruptFutureAndNewerSavesRemainIntact() throws {
    let store = try temporarySave()
    let empty = try store.load()
    var history = empty
    _ = history.respond(to: .compliment, from: .elena, visiting: false)
    try store.write(history, replacing: empty)
    XCTAssertThrowsError(try store.write(empty, replacing: empty))
    XCTAssertEqual(try store.load(), history)

    let future = try JSONEncoder().encode(BungalowSocialSave.Snapshot(version: 2, history: history))
    for invalid in [future, Data("{".utf8), Data(repeating: 0, count: BungalowSocialSave.byteLimit + 1)] {
      try invalid.write(to: store.url, options: .atomic)
      XCTAssertThrowsError(try store.load())
      XCTAssertThrowsError(try store.write(history, replacing: empty))
      XCTAssertEqual(try Data(contentsOf: store.url), invalid)
    }
  }
}
