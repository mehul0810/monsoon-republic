import AegisCore
import AppKit
import MetalKit
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowKeyControlTests: XCTestCase {
  @MainActor
  func testNativeKeyEventsUseContextAndPreviewWithoutTakingFocus() throws {
    _ = NSApplication.shared
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let player = QuarterPlayView(device:device,layout:KavyaBungalow.layout)
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:660,height:418),
                          styleMask:[.titled],backing:.buffered,defer:false)
    window.contentView = player
    XCTAssertTrue(window.makeFirstResponder(player))
    player.homeKeys = BungalowKeyControls(clips:["sitBed","sleepBed","swim"],
      layers:BungalowAppearance.Layer.allCases,expressions:Set(BungalowAppearance.Expression.allCases))
    func key(_ code:UInt16,_ char:String,type:NSEvent.EventType = .keyDown,repeatKey:Bool = false, modifierFlags:NSEvent.ModifierFlags = []) throws {
      let event = try XCTUnwrap(NSEvent.keyEvent(with:type,location:.zero,modifierFlags:modifierFlags,timestamp:0,
        windowNumber:window.windowNumber,context:nil,characters:char,charactersIgnoringModifiers:char,
        isARepeat:repeatKey,keyCode:code))
      if type == .keyDown { player.keyDown(with:event) } else { player.keyUp(with:event) }
    }

    try key(14,"e")
    XCTAssertNil(player.homeKeys?.preview)
    XCTAssertNil(player.session.activeHomeAction)

    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&player.session)
    XCTAssertEqual(player.homeKeys?.prompts(in:player.session).first?.label,"Change clothes")
    try key(14,"e")
    XCTAssertEqual(player.homeKeys?.preview,.wardrobe)
    XCTAssertTrue(window.firstResponder === player)
    try key(18,"1")
    XCTAssertFalse(player.session.homeAppearance.isVisible(.innerTop))
    try key(18,"1",repeatKey:true)
    XCTAssertFalse(player.session.homeAppearance.isVisible(.innerTop))
    try key(124,"\u{f703}")
    XCTAssertTrue(player.session.homeAppearance.isVisible(.innerTop))
    XCTAssertEqual(player.session.homeAppearance.selectedItem(for:.innerTop).id,"inner-top-lace")
    XCTAssertEqual(player.session.input.axes,.zero)
    try key(13,"w")
    XCTAssertNil(player.homeKeys?.preview)
    XCTAssertEqual(player.session.input.axes,[0,1])
    try key(13,"w",type:.keyUp)

    try key(3,"f")
    try key(19,"2")
    XCTAssertEqual(player.session.homeAppearance.expression,.smile)
    try key(53,"\u{1b}")
    XCTAssertNil(player.homeKeys?.preview)
    XCTAssertTrue(window.firstResponder === player)

    player.session.scene.player.position = HomeAction.sleepBed.stance
    XCTAssertEqual(player.homeKeys?.prompts(in:player.session).prefix(2).map(\.keycap),["E","Q"])
    try key(12,"q",modifierFlags:.option)
    XCTAssertEqual(player.session.activeHomeAction,.sleepBed)
    try key(14,"e")
    XCTAssertNil(player.session.activeHomeAction)
    try key(14,"e")
    XCTAssertEqual(player.session.activeHomeAction,.sitBed)

    // Key events follow the same responder path as the running app.
    try key(14,"e")
    BungalowQA.face(.kitchenTap,from:[53.7,-5.70],in:&player.session)
    try key(11,"b")
    XCTAssertEqual(player.session.visitTea.stage,.filled)
    try key(11,"b",repeatKey:true)
    try key(11,"b",type:.keyUp)
    try key(11,"b")
    XCTAssertEqual(player.session.visitTea.stage,.filled)
    try key(32,"u")
    XCTAssertEqual(player.session.visitTea.stage,.idle)
    XCTAssertTrue(window.firstResponder === player)
  }

  func testToiletThresholdAndCleanupUseGameKeys() {
    func player(_ urge: Float) -> QuarterSession {
      QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                     hygiene:BungalowHygiene(urge:urge))
    }
    var keys = BungalowKeyControls(clips:["useToilet","squat"],layers:BungalowAppearance.Layer.allCases,expressions:[])
    var below = player(0.199)
    XCTAssertFalse(keys.prompts(in:below).contains { $0.keycap == "T" })
    keys.press(BungalowKeyControls.emergencyKey,in:&below)
    XCTAssertNil(below.activeHomeAction)

    var urgent = player(0.8)
    XCTAssertTrue(keys.prompts(in:urgent).contains { $0.keycap == "T" && $0.command == .routine(.emergencyRelief) })
    var fallback = BungalowKeyControls(clips:[],layers:[],expressions:[])
    XCTAssertTrue(fallback.prompts(in:urgent).contains { $0.command == .routine(.emergencyRelief) })
    var byToilet = player(0.4)
    byToilet.scene.player.position = HomeAction.useToilet.stance
    XCTAssertTrue(fallback.prompts(in:byToilet).contains { $0.keycap == "E" && $0.command == .routine(.useToilet) })
    keys.press(BungalowKeyControls.emergencyKey,in:&urgent)
    XCTAssertEqual(urgent.activeHomeAction,.emergencyRelief)
    for _ in 0..<430 { urgent.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(urgent.hygiene.puddles.count,1)
    XCTAssertFalse(urgent.hygiene.isWornWet(urgent.homeAppearance))
    XCTAssertTrue(keys.prompts(in:urgent).contains { $0.keycap == "K" })
    keys.press(BungalowKeyControls.cleanupKey,in:&urgent)
    XCTAssertTrue(urgent.hygiene.puddles.isEmpty)

    var wet = player(0.99999)
    wet.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(wet.hygiene.isWornWet(wet.homeAppearance))
    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&wet)
    var bundledAvatar = wet
    XCTAssertTrue(fallback.prompts(in:bundledAvatar).contains { $0.keycap == "Y" })
    fallback.press(BungalowKeyControls.dryClothesKey,in:&bundledAvatar)
    XCTAssertFalse(bundledAvatar.hygiene.isWornWet(bundledAvatar.homeAppearance))
    keys.press(14,in:&wet)
    XCTAssertEqual(keys.preview,.wardrobe)
    keys.press(BungalowKeyControls.dryClothesKey,in:&wet)
    XCTAssertFalse(wet.hygiene.isWornWet(wet.homeAppearance))
    XCTAssertEqual(wet.hygiene.puddles.count,1)
  }

  func testGameHUDAdvertisesOnlyPlayableControls() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:["swim"],layers:[],expressions:[])
    XCTAssertTrue(keys.prompts(in:session).isEmpty)
    session.scene.player.position = HomeAction.swim.stance
    XCTAssertEqual(keys.prompts(in:session).first?.keycap,"E")
    XCTAssertEqual(keys.prompts(in:session).first?.command,.routine(.swim))
    keys.press(14,in:&session)
    XCTAssertEqual(session.activeHomeAction,.swim)
  }
}
