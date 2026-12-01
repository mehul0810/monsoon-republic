import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class SangamTerrazzoTests: XCTestCase {
  func testFloorUsesBoundedTexturedMaterial() throws {
    let color = try DistrictDecoration.quarterRaster("sangam-terrazzo-color-ao", size:512)
    let normal = try DistrictDecoration.quarterRaster("sangam-terrazzo-normal-roughness", size:512)
    XCTAssertEqual(color.count,512 * 512 * 4)
    XCTAssertEqual(normal.count,512 * 512 * 4)
    XCTAssertGreaterThan(Set(color).count,32)
    XCTAssertGreaterThan(Set(normal).count,32)
    XCTAssertThrowsError(try DistrictDecoration.quarterRaster("sangam-terrazzo-color-ao", size:513))

    var mesh = QuarterStreetscape()
    let shop = RegionalShops.sangam
    mesh.regionalShop(shop, site:RegionalAtlas.sites[shop.siteIndex])
    let floor = mesh.batches[.sangamTerrazzo, default:[]]
    XCTAssertFalse(floor.isEmpty)
    XCTAssertTrue(floor.contains { $0.n.y > 0.9 && abs($0.p.y-shop.floorY) < 0.02 })
  }
}
