import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SangamShopFittingsTests: XCTestCase {
  func testFittingsStayInsideTheSameCollisionFootprints() {
    let shop = RegionalShops.sangam
    var mesh = QuarterStreetscape()
    mesh.sangamShopFittings(shop)
    let vertices = mesh.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(vertices.count, 1000)
    XCTAssertLessThan(vertices.count, 14000)
    for vertex in vertices {
      let point = SIMD2<Float>(vertex.p.x,vertex.p.z)
      XCTAssertTrue(shop.furniture.contains { $0.contains(point,margin:0.001) }, "Fitting outside collision footprint at \(point)")
      XCTAssertTrue(vertex.p.x.isFinite && vertex.p.y.isFinite && vertex.p.z.isFinite)
      XCTAssertTrue(vertex.n.x.isFinite && vertex.n.y.isFinite && vertex.n.z.isFinite)
      XCTAssertGreaterThanOrEqual(vertex.p.y, shop.floorY-0.001)
      XCTAssertLessThan(vertex.p.y, shop.floorY+RegionalShops.ceilingHeight)
    }
  }
}
