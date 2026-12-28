import Metal
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class CitySkyTests: XCTestCase {
  private func at(_ sky: CitySky, x: Float, z: Float) -> Float {
    let col = Int(floor(x))+CitySky.edge/2, row = Int(floor(z))+CitySky.edge/2
    return Float(sky.heights[row*CitySky.edge+col])/8
  }

  func testRoofStencilUsesTheDrawnQuarterAndKeepsTrafficSpaceOpen() throws {
    let layout = try DistrictLayout.loadQuarter()
    let map = try XCTUnwrap(CitySky(QuarterStreetscape(layout)))
    let buildings = layout.buildings.dropLast(CityPlan.trees.count)
    XCTAssertEqual(buildings.count,95)
    for b in buildings {
      let p = (b.lower+b.upper)*0.5
      XCTAssertGreaterThan(at(map,x:p.x,z:p.y),2.7)
    }
    XCTAssertEqual(at(map,x:14,z:5),3.56,accuracy:0.063)
    for z in -240...240 {
      for x: Float in [-6,0,6] { XCTAssertEqual(at(map,x:x,z:Float(z)),0) }
    }
    XCTAssertGreaterThan(map.covered,50_000)
    XCTAssertLessThan(map.covered,72_000)
    XCTAssertLessThan(map.visits,CitySky.maximumVisits)
  }

  func testAnInvalidCapOrExcessiveWorkKeepsOrdinaryLight() {
    var kit = QuarterStreetscape()
    XCTAssertNil(CitySky(kit))
    kit.box([0,0.94,0],[10,1.8,10],.plaster,[1,1,1])
    XCTAssertNil(CitySky(kit))
    kit.box([0,3,0],[7,1,7],.cement,[1,1,1])
    XCTAssertNotNil(CitySky(kit))
    var invalid = kit
    invalid.batches[.cement]!.removeLast()
    XCTAssertNil(CitySky(invalid))
    var badPosition = kit
    for i in badPosition.batches[.cement]!.indices {
      badPosition.batches[.cement]![i].p.x = .infinity
    }
    XCTAssertNil(CitySky(badPosition))
    for _ in 0..<5 { kit.box([0,4,0],[512,2,512],.cement,[1,1,1]) }
    XCTAssertNil(CitySky(kit))
  }

  @MainActor func testSkyOcclusionFacesTheRoofAndFallsWithHeight() throws {
    guard let gpu = MTLCreateSystemDefaultDevice(), gpu.hasUnifiedMemory, !RegionalAtlas.landscape else {
      throw XCTSkip("Standard directional street lighting needs unified memory and the standard library")
    }
    let queue = try XCTUnwrap(gpu.makeCommandQueue())
    let library = try QuarterShader.makeLibrary(gpu)
    var kit = QuarterStreetscape()
    kit.box([6,4,0],[8,8,36],.plaster,[1,1,1])
    let sky = try XCTUnwrap(CitySky(kit))
    let tex = try XCTUnwrap(sky.bake(device:gpu,queue:queue,library:library))
    XCTAssertEqual(tex.width,512)
    XCTAssertEqual(tex.height,2048)
    func read(_ layer:Int,_ x:Int = 0) -> SIMD4<UInt8> {
      var p = SIMD4<UInt8>.zero
      tex.getBytes(&p,bytesPerRow:4,from:MTLRegionMake2D(256+x,256+layer*512,1,1),mipmapLevel:0)
      return p
    }
    let ground = read(0)
    XCTAssertLessThan(ground.x,50)
    XCTAssertEqual(ground.z,255)
    XCTAssertGreaterThan(read(1).x,ground.x)
    XCTAssertEqual(read(2).x,255)
    XCTAssertEqual(read(0,60),SIMD4(repeating:255))
    XCTAssertLessThan(read(0,11).z,50)
    XCTAssertEqual(read(0,11).x,255)
  }
}
