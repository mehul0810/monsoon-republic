import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class RegionalArcadeSurfaceTests: XCTestCase {
  func testBookshopEnamelAcrossLightingCutoff() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Requires Metal") }
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.quarterArt(),
      appearance:QuarterAppearance(),occluders:.empty)
    var session = QuarterSession(layout)
    session.scene.player.position = [1178,282]
    let floor = RegionalAtlas.CoastMarket.floorLevels[1]
    // Keep the same panel centred as the local lighting permutation switches.
    // This portrait target gives us ~5 pixels per metre at the sign.
    let target = V3(1178,floor+3.64,279.052)
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
      width:384,height:1440,mipmapped:false)
    desc.storageMode = .shared
    desc.usage = .renderTarget
    let output = try XCTUnwrap(renderer.device.makeTexture(descriptor:desc))
    func band(_ distance: Float) throws -> [Int] {
      let view = QuarterViewpoint(eye:[1184,floor+45,286+distance],target:target)
      let cmd = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:output,command:cmd,observation:view,hidePlayer:true)
      cmd.commit()
      cmd.waitUntilCompleted()
      guard cmd.status == .completed else { throw QuarterDrawError.command }
      var strip = [UInt8](repeating:0,count:24*2*4)
      strip.withUnsafeMutableBytes { bytes in
        output.getBytes(bytes.baseAddress!,bytesPerRow:24*4,
                        from:MTLRegionMake2D(180,719,24,2),mipmapLevel:0)
      }
      return stride(from:0,to:strip.count,by:4).map { i in
        (Int(strip[i])+Int(strip[i+1])+Int(strip[i+2]))/3
      }
    }
    let near = try band(239.99)
    let far = try band(240.01)
    // Dark paint and pale lettering must both be visible. A uniform patch
    // of sky, pavement or an occluding roof cannot prove continuity.
    let contrast = (near.max() ?? 0) - (near.min() ?? 0)
    let meanDelta = zip(near,far).reduce(0) { $0+abs($1.0-$1.1) } / near.count
    print("Arcade enamel contrast",contrast,"cutoff mean delta",meanDelta)
    XCTAssertGreaterThan(contrast,25)
    XCTAssertLessThan(meanDelta,20)
  }

  func testUpperFloorAddressesAndRecesses() throws {
    var styles = Set<Float>()
    var count = 0
    for cell in [20,21] {
      var kit = QuarterStreetscape()
      kit.coastMarket(.init(cell,16))
      let glass = kit.batches[.apartmentWindow,default:[]]
      XCTAssertTrue(glass.count.isMultiple(of:6))
      for vertex in glass {
        XCTAssertEqual(vertex.p.z,RegionalAtlas.CoastMarket.front-0.083,accuracy:0.0001)
        XCTAssertEqual(vertex.n.z,1)
        XCTAssertLessThan(abs(vertex.uv.x),vertex.tint.x/2)
        XCTAssertTrue((0...vertex.tint.y).contains(vertex.uv.y))
        styles.insert(vertex.tint.w)
      }
      count += glass.count
    }
    XCTAssertEqual(count, RegionalAtlas.landscape ? 24*6 : 0)
    if RegionalAtlas.landscape { XCTAssertGreaterThan(styles.count,16) }
  }

  func testFasciaBoardsStayInTheirOwnBays() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    let bytes = try DistrictDecoration.quarterRaster("arcade-signs",size:1024)
    var paints = Set<Data>()
    var found = Set<Int>()
    for cell in [20,21] {
      var kit = QuarterStreetscape()
      kit.coastMarket(.init(cell,16))
      let vertices = try XCTUnwrap(kit.batches[.silkFascia])
      XCTAssertTrue(vertices.count.isMultiple(of:6))
      for j in stride(from:0,to:vertices.count,by:6) {
        let face = vertices[j..<j+6]
        let index = Int(((vertices[j].p.x-1145)/11).rounded())
        XCTAssertTrue((0..<8).contains(index))
        guard (0..<8).contains(index) else { continue }
        XCTAssertTrue(found.insert(index).inserted)
        let x = RegionalAtlas.CoastMarket.bays[index]
        XCTAssertTrue(face.allSatisfy { abs($0.p.x-x) < 2.8 && $0.n.z > 0.99 &&
          (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y) })
        let start = index * 128 * 1024 * 4
        paints.insert(bytes.subdata(in:start..<start+4))
      }
    }
    XCTAssertEqual(found.count,8)
    XCTAssertEqual(paints.count,8)
  }

  func testWorkingSetAdmission() {
    let bytes = UInt64(RegionalArcadeSurfaces.bytes)
    XCTAssertEqual(bytes, 13_981_008)
    XCTAssertFalse(RegionalArcadeSurfaces.fits(0))
    XCTAssertFalse(RegionalArcadeSurfaces.fits(bytes*256-1))
    XCTAssertTrue(RegionalArcadeSurfaces.fits(bytes*256))
  }

  func testRejectsShortReliefAndReloadsBothPairs() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
      else { throw XCTSkip("Requires Metal") }
    var reads = 0
    XCTAssertThrowsError(try RegionalArcadeSurfaces(device:device, queue:queue) { name, edge in
      reads += 1
      if name == "arcade-limewash-relief" { return Data([1,2,3]) }
      return try DistrictDecoration.quarterRaster(name, size:edge)
    })
    XCTAssertEqual(reads,4)
    let set = try RegionalArcadeSurfaces(device:device, queue:queue)
    for pigment in [set.paving,set.plaster] {
      XCTAssertEqual(pigment.pixelFormat, .rgba8Unorm_srgb)
      XCTAssertEqual(pigment.width,1024)
      XCTAssertEqual(pigment.mipmapLevelCount,11)
    }
    for map in [set.pavingRelief,set.plasterRelief] {
      XCTAssertEqual(map.pixelFormat,.rgba8Unorm)
      XCTAssertEqual(map.width,512)
      XCTAssertEqual(map.mipmapLevelCount,10)
      var last = [UInt8](repeating:0,count:4)
      last.withUnsafeMutableBytes { bytes in
        map.getBytes(bytes.baseAddress!,bytesPerRow:4,from:MTLRegionMake2D(0,0,1,1),mipmapLevel:9)
      }
      XCTAssertLessThanOrEqual(abs(Int(last[0])-128),4)
      XCTAssertLessThanOrEqual(abs(Int(last[1])-128),4)
      XCTAssertGreaterThan(last[2],170)
      XCTAssertGreaterThan(last[3],150)
    }
  }
}
