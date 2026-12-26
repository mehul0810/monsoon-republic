import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class WorldVisualQATests: XCTestCase {
  /// Bounded, explicitly requested on hardware: three actual in-game views,
  /// no retained movies, no changes to player saves or the installed app.
  @MainActor func testOrdinaryWorldVisualWitness() throws {
    guard let path = ProcessInfo.processInfo.environment["MONSOON_WORLD_EVIDENCE"] else {
      throw XCTSkip("Explicit local world visual run")
    }
    XCTAssertFalse(RegionalAtlas.landscape)
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.quarterArt(),
      appearance:QuarterAppearance(),occluders:DistrictDecoration.roomAwningCameraOccluders(for:DistrictDecoration.roomAwning()))
    let export = try SmokeFrameExport(path:path)
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:960,height:540,mipmapped:false)
    d.usage = .renderTarget; d.storageMode = .shared
    let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:d))
    func sample(point:SIMD2<Float>, eye:SIMD3<Float>, aim:SIMD3<Float>, wet:Bool, name:String) throws {
      var state = QuarterSession(layout)
      state.scene.player.position = point
      state.daylightSeconds = 0
      if wet { state.weather.advance(62) }
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(state,into:target,command:command,observation:QuarterViewpoint(eye:eye,target:aim))
      command.commit();command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      var pixels=[UInt32](repeating:0,count:d.width*d.height)
      pixels.withUnsafeMutableBytes { bytes in
        target.getBytes(bytes.baseAddress!,bytesPerRow:d.width*4,
                        from:MTLRegionMake2D(0,0,d.width,d.height),mipmapLevel:0)
      }
      XCTAssertGreaterThan(Set(pixels).count,128)
      try export.write(pixels,width:d.width,height:d.height,name:name+".png")
    }
    // A side-lane observer looks towards the upper-storey return façade,
    // from outside the ground-floor doorway and the lot collision hull.
    let lot = try XCTUnwrap(CityPlan.lots.first { $0.name == "Tamarind court" })
    let b = lot.bounds, z = (b.lower.y+b.upper.y)/2
    let p = SIMD2<Float>(b.lower.x-5,z-3)
    XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p) })
    let eye = SIMD3<Float>(p.x,2.05,p.y), aim = SIMD3<Float>(b.lower.x,5.15,z+0.9)
    try sample(point:p,eye:eye,aim:aim,wet:false,name:"01-return-dry")
    try sample(point:p,eye:eye,aim:aim,wet:true,name:"02-return-monsoon")
    // Look along a paved regional approach beyond the city, not a hand-built
    // marketing shot. The same surface coordinates back the road grade.
    let a = SIMD2<Float>(1990,324), bRoad = SIMD2<Float>(1950,313.84)
    let y = RegionalAtlas.carriageway(a).height
    let ty = RegionalAtlas.carriageway(bRoad).height
    try sample(point:a,eye:[a.x,y+2.6,a.y],aim:[bRoad.x,ty+0.8,bRoad.y],wet:true,name:"03-road-monsoon")
  }
}
