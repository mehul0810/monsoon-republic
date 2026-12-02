import AegisCore
import AppKit
import MetalKit
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowEveningIntegrationTests: XCTestCase {
  @MainActor
  func testNativeActivityKeyUsesCurrentLocation() throws {
    _ = NSApplication.shared
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let view = QuarterPlayView(device: device, layout: KavyaBungalow.layout)
    view.homeKeys = BungalowKeyControls(clips: [], layers: [], expressions: [])
    var opens = 0
    view.openEvening = { opens += 1 }
    view.session.scene.player.position = [50, -9.15]
    let press = try XCTUnwrap(NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[],
      timestamp:0, windowNumber:0, context:nil, characters:"o", charactersIgnoringModifiers:"o",
      isARepeat:false, keyCode:BungalowKeyControls.eveningKey))
    view.keyDown(with: press)
    XCTAssertEqual(opens, 1)
    let choices = view.session.bungalowEveningChoices()
    XCTAssertTrue(choices.contains { $0.id == "solo.photo" })
    view.session.scene.player.position = [45.8, -9.30]
    XCTAssertTrue(view.session.bungalowEveningChoices().contains { $0.id == "solo.lamp" })
    XCTAssertFalse(view.session.performBungalowEvening("couple.photo"))
  }

  func testBungalowProfileMigratesAndRoundTripsPrivateProgress() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
    try FileManager.default.createDirectory(at:root, withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:root) }
    let store = BungalowSocialSave(url:root.appendingPathComponent("home.json"))
    let history = BungalowSocialHistory()
    let legacy = try JSONEncoder().encode(BungalowSocialSave.Snapshot(version:1, history:history))
    try legacy.write(to:store.url)
    let old = try store.loadProfile()
    XCTAssertEqual(old.evening, BungalowEveningProgress())
    var next = old
    next.evening.solo.journal = "Quiet at home"
    _ = next.history.respond(to:.compliment, from:.elena, visiting:true, wearing:.elenaGreenDress)
    try store.writeProfile(next, replacing:old)
    let loaded = try store.loadProfile()
    XCTAssertEqual(loaded, next)
    XCTAssertNil(loaded.history[.idris].dressMemory)
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
    session.bungalowEveningProgress = loaded.evening
    session.input.key(15, pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.bungalowEveningProgress.solo.journal, "Quiet at home")
  }

  func testActualBungalowCaptureAndDressAsset() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Requires Metal")
    let dress = try DistrictDecoration.authoredMesh("elena-green-dress")
    XCTAssertTrue(dress.materials.contains { $0.linearColor.y > 2 * $0.linearColor.x })
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout:layout, art:DistrictDecoration.roomAwning(),
                                           appearance:QuarterAppearance(), occluders:.empty)
    var session = QuarterSession(layout, phoneAvailable:false, experimentalPhysics:false)
    session.scene.player.position = [50,-9.15]
    session.yaw = .pi
    XCTAssertEqual(session.bungalowNeighbors.people[1].outfit, .elenaGreenDress)
    XCTAssertTrue(session.performBungalowEvening("solo.photo"))
    let request = try XCTUnwrap(session.bungalowPhotoRequest)
    let photo = try renderer.takeBungalowPhoto(session, subject:request)
    XCTAssertEqual(photo.count, BungalowPhotography.bytes)
    XCTAssertGreaterThan(Set(photo).count, 20)
    try renderer.displayBungalowPhoto(photo)
  }
}
