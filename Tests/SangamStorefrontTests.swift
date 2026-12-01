import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SangamStorefrontTests: XCTestCase {
  func testCanopyCoversDoorApproachAtWalkingClearance() {
    let shop = RegionalShops.sangam
    let bounds = SangamStorefront.canopyBounds(shop)
    XCTAssertTrue(bounds.contains(shop.outside))
    XCTAssertTrue(bounds.contains(shop.ramp.lower))
    XCTAssertGreaterThan(SangamStorefront.outerCanopyHeight - 0.13, 2.1)

    var mesh = QuarterStreetscape()
    mesh.sangamStorefront(shop)
    let fabric = mesh.batches[.painted, default: []]
    let top = fabric.filter { vertex in
      vertex.n.y > 0.9 && bounds.contains([vertex.p.x, vertex.p.z], margin: 0.001)
        && vertex.p.y >= shop.floorY + SangamStorefront.outerCanopyHeight - 0.001
        && vertex.p.y <= shop.floorY + SangamStorefront.innerCanopyHeight + 0.001
    }
    XCTAssertGreaterThanOrEqual(top.count, 60)
    XCTAssertTrue(top.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
  }
}
