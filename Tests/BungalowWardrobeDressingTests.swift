import AegisCore
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowWardrobeDressingTests: XCTestCase {
  func testNormalWardrobeKeysTakeOffAndPutOnWithIndependentClips() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&session)
    var keys = BungalowKeyControls(clips:BungalowWardrobeDressing.clipIDs,
                                   layers:BungalowAppearance.Layer.allCases,expressions:[])
    XCTAssertTrue(keys.press(14,in:&session))
    XCTAssertTrue(keys.press(20,in:&session)) // outer top
    XCTAssertFalse(session.homeAppearance.isVisible(.outerTop))
    XCTAssertEqual(session.wardrobeDressing?.playback.name,"takeOuterTop")
    for _ in 0..<100 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(session.wardrobeGarmentProgress(.outerTop),0.2)
    XCTAssertLessThan(session.wardrobeGarmentProgress(.outerTop),0.8)
    for _ in 0..<200 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.wardrobeDressing)
    XCTAssertFalse(session.homeAppearance.isVisible(.outerTop))
    XCTAssertTrue(keys.press(20,in:&session))
    XCTAssertTrue(session.homeAppearance.isVisible(.outerTop))
    XCTAssertEqual(session.wardrobeDressing?.playback.name,"putOuterTop")
    for _ in 0..<100 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(session.wardrobeGarmentProgress(.outerTop),0.8)
    for _ in 0..<200 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.wardrobeDressing)
    XCTAssertTrue(session.homeAppearance.isVisible(.outerTop))
  }

  func testReplacementAndMissingPackFallback() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&session)
    XCTAssertTrue(session.changeWardrobe(.wear("outer-top-rib"),supportedClips:BungalowWardrobeDressing.clipIDs))
    XCTAssertEqual(session.wardrobeDressing?.playback.name,"takeOuterTop")
    for _ in 0..<300 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(session.wardrobeDressing?.playback.name,"putOuterTop")
    for _ in 0..<300 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.wardrobeDressing)
    XCTAssertEqual(session.homeAppearance.selectedItem(for:.outerTop).id,"outer-top-rib")
    XCTAssertTrue(session.changeWardrobe(.toggle(.outerTop),supportedClips:[]))
    XCTAssertNil(session.wardrobeDressing)
    XCTAssertFalse(session.homeAppearance.isVisible(.outerTop))
  }
  func testLowerLayerAndMovementInterruptionPreserveTheSelection() {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&session)
    XCTAssertTrue(session.changeWardrobe(.toggle(.innerBottom),supportedClips:BungalowWardrobeDressing.clipIDs))
    XCTAssertEqual(session.wardrobeDressing?.playback.name,"takeInnerBottom")
    for _ in 0..<50 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(session.wardrobeGarmentProgress(.innerBottom),0)
    session.input.key(13,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertNil(session.wardrobeDressing)
    XCTAssertFalse(session.homeAppearance.isVisible(.innerBottom))
    session.input.key(13,pressed:false)
  }

}
