import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowHygieneVisualTests: XCTestCase {
  func testToiletVisibilityDoesNotChangeWardrobeSelection() {
    var appearance = BungalowAppearance()
    XCTAssertTrue(appearance.perform(.toggle(.innerBottom),atWardrobe:true,standing:true))
    let selected = appearance.selectedItem(for:.outerBottom).id
    XCTAssertFalse(BungalowHygieneVisuals.shows(.innerBottom,selectedVisible:appearance.isVisible(.innerBottom),lowerLayersHidden:true))
    XCTAssertFalse(BungalowHygieneVisuals.shows(.outerBottom,selectedVisible:appearance.isVisible(.outerBottom),lowerLayersHidden:true))
    XCTAssertTrue(BungalowHygieneVisuals.shows(.outerTop,selectedVisible:appearance.isVisible(.outerTop),lowerLayersHidden:true))
    XCTAssertFalse(BungalowHygieneVisuals.shows(.innerBottom,selectedVisible:appearance.isVisible(.innerBottom),lowerLayersHidden:false))
    XCTAssertTrue(BungalowHygieneVisuals.shows(.outerBottom,selectedVisible:appearance.isVisible(.outerBottom),lowerLayersHidden:false))
    XCTAssertEqual(appearance.selectedItem(for:.outerBottom).id,selected)
  }

  func testWetnessFollowsTheSpecificLowerGarment() {
    let stained = "outer-bottom-cotton"
    let wet: Set<String> = [stained]
    XCTAssertTrue(BungalowHygieneVisuals.isWet(.outerBottom,itemID:stained,wetItemIDs:wet))
    XCTAssertFalse(BungalowHygieneVisuals.isWet(.outerBottom,itemID:"outer-bottom-denim",wetItemIDs:wet))
    XCTAssertFalse(BungalowHygieneVisuals.isWet(.outerTop,itemID:stained,wetItemIDs:wet))
    XCTAssertFalse(BungalowHygieneVisuals.isWet(.outerBottom,itemID:stained,wetItemIDs:[]))
  }

  func testPuddleGeometryAndSurfaceHeightsStayBounded() throws {
    let vertices = try XCTUnwrap(BungalowHygieneVisuals.puddleMesh().batches[.bungalowDamp])
    XCTAssertEqual(vertices.count,6)
    XCTAssertTrue(vertices.allSatisfy { abs($0.p.x) <= 0.48 && abs($0.p.z) <= 0.38 && $0.p.y == 0 })
    XCTAssertEqual(BungalowHygieneVisuals.puddleHeight(at:[55,4]),0.069,accuracy:0.0001)
    XCTAssertEqual(BungalowHygieneVisuals.puddleHeight(at:[50,12]),0.076,accuracy:0.0001)
    XCTAssertEqual(BungalowHygieneVisuals.puddleHeight(at:[50,-12]),0.09,accuracy:0.0001)
  }

  func testRendererSkipsMissingDressingGroups() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil,"Requires Metal")
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.roomAwning(),
                                           appearance:QuarterAppearance(),occluders:.empty)
    try XCTSkipUnless(renderer.supportsHomeClip("dressAll") && renderer.supportsHomeClip("dressLower"),
                      "Requires authored dressing clips")
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:320,height:180,mipmapped:false)
    descriptor.usage = .renderTarget
    for (worn, expected): (BungalowAppearance.Layer?,String) in [(nil,"shower"),(.outerTop,"dressAll"),(.outerBottom,"dressLower")] {
      var session = QuarterSession(layout,phoneAvailable:false,experimentalPhysics:false)
      for layer in BungalowAppearance.Layer.allCases where layer != worn {
        session.homeAppearance.perform(.toggle(layer),atWardrobe:true,standing:true)
      }
      session.scene.player.position = HomeAction.shower.stance
      session.performHomeAction(.shower)
      for _ in 0..<12 { session.advance(StreetSimulation.fixedStep) }
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:target,command:command)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      XCTAssertEqual(renderer.sampledHomeClip,expected)
    }
  }

  func testPuddleRendersAtTheAccidentPosition() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil,"Requires a Metal GPU")
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.roomAwning(),
                                           appearance:QuarterAppearance(),occluders:.empty)
    let position = SIMD2<Float>(46,-4)
    var hygiene = BungalowHygiene(urge:1)
    XCTAssertTrue(hygiene.advance(1/60,reliefStarted:false,position:position,appearance:BungalowAppearance()))
    var dry = QuarterSession(layout,phoneAvailable:false,experimentalPhysics:false)
    var wet = QuarterSession(layout,phoneAvailable:false,experimentalPhysics:false,hygiene:hygiene)
    var cleanedHygiene = hygiene
    cleanedHygiene.removePuddle(at:0)
    var cleaned = QuarterSession(layout,phoneAvailable:false,experimentalPhysics:false,hygiene:cleanedHygiene)
    dry.scene.player.position = [47,-1.8]
    wet.scene.player.position = dry.scene.player.position
    cleaned.scene.player.position = dry.scene.player.position
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:320,height:180,mipmapped:false)
    descriptor.storageMode = .shared
    descriptor.usage = .renderTarget
    let view = QuarterViewpoint(eye:[46,2.2,-2],target:[46,0,-4])
    func pixels(_ session: QuarterSession) throws -> [UInt32] {
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:target,command:command,observation:view)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      var pixels = [UInt32](repeating:0,count:320*180)
      pixels.withUnsafeMutableBytes {
        target.getBytes($0.baseAddress!,bytesPerRow:320*4,
                        from:MTLRegionMake2D(0,0,320,180),mipmapLevel:0)
      }
      return pixels
    }
    let before = try pixels(dry), after = try pixels(wet), noPuddle = try pixels(cleaned)
    XCTAssertGreaterThan(zip(before,after).filter { $0 != $1 }.count,100)
    XCTAssertGreaterThan(zip(after,noPuddle).filter { $0 != $1 }.count,100)
  }
}
