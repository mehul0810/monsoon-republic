import AegisCore
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class MarketSurfaceTests: XCTestCase {
  func testSnapshotCatchesChangedInput() throws {
    let layout = try DistrictLayout.loadRegion()
    var first = QuarterSession(layout)
    first.scene.player.position = [1167,282]
    var changed = first
    changed.input.key(13,pressed:true)
    for _ in 0..<60 {
      first.advance(StreetSimulation.fixedStep)
      changed.advance(StreetSimulation.fixedStep)
    }
    XCTAssertNotEqual(QuarterMotionQA.marketState(first),QuarterMotionQA.marketState(changed))
  }

  func testReloadKeepsBothLastGoodFinishesAndRecovers() throws {
    try XCTSkipUnless(RegionalAtlas.CoastMarket.surfaceStudy, "Requires MR_SURFACE_STUDY route")
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.quarterArt(),
      appearance:QuarterAppearance(),occluders:.empty)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:folder) }
    let wood = folder.appendingPathComponent("market-wood.json")
    let stone = folder.appendingPathComponent("market-stone.json")
    let woodData = try Data(contentsOf:DistrictDecoration.quarterResource("market-wood",extension:"json"))
    let stoneData = try Data(contentsOf:DistrictDecoration.quarterResource("market-stone",extension:"json"))
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
      width:384,height:216,mipmapped:false)
    desc.storageMode = .shared
    desc.usage = .renderTarget
    let output = try XCTUnwrap(renderer.device.makeTexture(descriptor:desc))
    var session = QuarterSession(layout)
    session.scene.player.position = [1167,278]
    let y = RegionalAtlas.CoastMarket.floorLevels[0]
    let view = QuarterViewpoint(eye:[1167,y+1.6,277.6],target:[1169,y+1,272.2])
    func pixels() throws -> Data {
      let cmd = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:output,command:cmd,observation:view)
      cmd.commit()
      cmd.waitUntilCompleted()
      XCTAssertEqual(cmd.status,.completed)
      var data = Data(count:384*216*4)
      data.withUnsafeMutableBytes {
        output.getBytes($0.baseAddress!,bytesPerRow:384*4,from:MTLRegionMake2D(0,0,384,216),mipmapLevel:0)
      }
      return data
    }
    let initial = try pixels()
    try stoneData.write(to:wood)
    try Data("bad".utf8).write(to:stone)
    XCTAssertThrowsError(try renderer.reloadFinishes(from:folder))
    XCTAssertEqual(try pixels(),initial)
    try stoneData.write(to:stone)
    XCTAssertTrue(try renderer.reloadFinishes(from:folder))
    XCTAssertNotEqual(try pixels(),initial)
    try woodData.write(to:wood)
    XCTAssertTrue(try renderer.reloadFinishes(from:folder))
    XCTAssertEqual(try pixels(),initial)
    XCTAssertFalse(try renderer.reloadFinishes(from:folder))
  }
}
