import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SangamCrossingTests: XCTestCase {
  func testRailCapsMeetRenderedDeckAndWalkingHeight() throws {
    var mesh = QuarterStreetscape()
    mesh.appendSangamCrossing()
    let deck = mesh.batches[.cement, default:[]]
    let metal = mesh.batches[.metal, default:[]]
    XCTAssertFalse(deck.isEmpty)
    for offset in RegionalAtlas.sangamRailOffsets {
      let point = SIMD2<Float>(766.8,RegionalAtlas.sangamRailZ+offset)
      func height(_ vertices: [QuarterVertex]) -> Float? {
        for i in stride(from:0,to:vertices.count,by:3) {
          let a = vertices[i].p, b = vertices[i+1].p, c = vertices[i+2].p
          let pa = SIMD2(a.x,a.z), pb = SIMD2(b.x,b.z), pc = SIMD2(c.x,c.z)
          let v0 = pb-pa, v1 = pc-pa, v2 = point-pa
          let determinant = v0.x*v1.y-v1.x*v0.y
          guard abs(determinant) > 0.000001 else { continue }
          let u = (v2.x*v1.y-v1.x*v2.y)/determinant
          let v = (v0.x*v2.y-v2.x*v0.y)/determinant
          if u >= -0.001 && v >= -0.001 && u+v <= 1.001 {
            return a.y+u*(b.y-a.y)+v*(c.y-a.y)
          }
        }
        return nil
      }
      let rendered = try XCTUnwrap(height(deck))
      let railTop = try XCTUnwrap(height(metal))
      XCTAssertEqual(rendered,QuarterSession.floor(at:point),accuracy:0.003)
      XCTAssertEqual(rendered,railTop,accuracy:0.006)
    }
  }

  func testWalkingSurfaceAndEdgesKeepOriginalHeights() throws {
    let bounds = RegionalAtlas.sangamCrossing
    let layout = try DistrictLayout.loadRegion()
    for coordinate in stride(from:Float(0),through:1,by:0.1) {
      let x = bounds.lower.x+(bounds.upper.x-bounds.lower.x)*coordinate
      let z = bounds.lower.y+(bounds.upper.y-bounds.lower.y)*coordinate
      for (a,b) in [
        (SIMD2<Float>(x,bounds.lower.y-0.01),SIMD2<Float>(x,bounds.lower.y+0.01)),
        (SIMD2<Float>(x,bounds.upper.y-0.01),SIMD2<Float>(x,bounds.upper.y+0.01)),
        (SIMD2<Float>(bounds.lower.x-0.01,z),SIMD2<Float>(bounds.lower.x+0.01,z)),
        (SIMD2<Float>(bounds.upper.x-0.01,z),SIMD2<Float>(bounds.upper.x+0.01,z))
      ] {
        XCTAssertEqual(RegionalAtlas.surface(a),RegionalAtlas.meshGround(a),accuracy:0.001)
        XCTAssertEqual(RegionalAtlas.surface(b),RegionalAtlas.meshGround(b),accuracy:0.001)
        XCTAssertLessThan(abs(RegionalAtlas.surface(a)-RegionalAtlas.surface(b)),0.02)
        if !layout.pedestrianObstacles.contains(where: { $0.contains(a,margin:0.28) || $0.contains(b,margin:0.28) }) {
          XCTAssertLessThan(abs(QuarterSession.floor(at:a)-QuarterSession.floor(at:b)),0.02)
        }
      }
    }
    for x in stride(from:bounds.lower.x,through:bounds.upper.x,by:0.5) {
      for z in stride(from:bounds.lower.y,through:bounds.upper.y,by:0.5) {
        let point = SIMD2<Float>(x,z)
        XCTAssertEqual(RegionalAtlas.surface(point),RegionalAtlas.meshGround(point),accuracy:0.001)
        if RegionalHomes.floor(at:point) == nil && RegionalShops.floor(at:point) == nil {
          XCTAssertEqual(QuarterSession.floor(at:point),RegionalAtlas.meshGround(point),accuracy:0.001)
        }
      }
    }
  }

  func testFootwayPavingDoesNotCoverRails() {
    let point = SIMD2<Float>(767,RegionalAtlas.sangamRailZ)
    let cell = (point-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
    var mesh = QuarterStreetscape()
    mesh.appendFootways(RegionalAtlas.Sector(Int(floor(cell.x)),Int(floor(cell.y))))
    let paving = mesh.batches[.cement, default:[]]
    for i in stride(from:0,to:paving.count,by:3) {
      let triangle = (i..<(i+3)).map { paving[$0].p }
      let minX = triangle.map(\.x).min()!, maxX = triangle.map(\.x).max()!
      let minZ = triangle.map(\.z).min()!, maxZ = triangle.map(\.z).max()!
      for rail in RegionalAtlas.sangamRailOffsets {
        let z = RegionalAtlas.sangamRailZ + rail
        let overlapsRail = maxX > 765 && minX < 769 && maxZ > z-0.043 && minZ < z+0.043
        XCTAssertFalse(overlapsRail, "Footway paving overlaps the crossing rail")
      }
    }
  }
}
