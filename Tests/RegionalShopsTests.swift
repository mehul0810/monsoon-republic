import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalShopsTests: XCTestCase {
  func testShopIsWalkableAndConnected() throws {
    let shop = RegionalShops.sangam
    let layout = try DistrictLayout.loadRegion()
    let site = RegionalAtlas.sites[shop.siteIndex]
    XCTAssertEqual(layout.interiors[try DistrictLayout.loadQuarter().buildings.count + shop.siteIndex], shop.interior)
    XCTAssertTrue(layout.buildings.contains(site.bounds))
    for x in [site.bounds.lower.x,site.bounds.upper.x] {
      for z in [site.bounds.lower.y,site.bounds.upper.y] {
        XCTAssertGreaterThan(RegionalAtlas.carriageway([x,z]).distance,7.5,"Keep the frontage off the highway shoulder")
      }
    }
    XCTAssertEqual(shop.approachPath.last, shop.outside)
    XCTAssertEqual(shop.sellerPath.first, shop.entry)
    XCTAssertEqual(shop.sellerPath.last, shop.seller)
    XCTAssertEqual(QuarterSession.floor(at: shop.entry), shop.floorY, accuracy: 0.001)
    XCTAssertLessThan(abs(QuarterSession.floor(at: shop.outside) - shop.floorY), 0.5)
    for path in [shop.approachPath, [shop.outside] + shop.sellerPath, [shop.aisle, shop.shopper]] {
      for (a,b) in zip(path,path.dropFirst()) {
        let samples = max(1, Int(ceil(simd_distance(a,b) * 4)))
        for i in 0...samples {
          let point = simd_mix(a,b,SIMD2<Float>(repeating: Float(i)/Float(samples)))
          XCTAssertTrue(RegionalAtlas.passable(point, radius: 0.28), "\(point)")
          XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(point, margin:0.28) }, "\(point)")
          XCTAssertFalse(shop.furniture.contains { $0.contains(point, margin:0.28) }, "\(point)")
        }
      }
    }
    var visitor = QuarterSession(layout)
    visitor.scene.player.position = shop.outside
    visitor.input.key(13, pressed:true)
    for _ in 0..<240 where shop.entry.x - visitor.scene.player.position.x > 0.08 {
      visitor.advance(StreetSimulation.fixedStep)
    }
    XCTAssertLessThan(abs(visitor.scene.player.position.x - shop.entry.x), 0.14)
    XCTAssertEqual(InhabitedRooms.at(shop.shopper)?.name, shop.name)
    XCTAssertEqual(TravelDestination.region.filter { $0.point == shop.outside }.map(\.id), [shop.id])
  }

  func testShopShellAndRampAreRendered() {
    let shop = RegionalShops.sangam
    var mesh = QuarterStreetscape()
    mesh.regionalShop(shop, site: RegionalAtlas.sites[shop.siteIndex])
    XCTAssertGreaterThan(mesh.batches[.limeRender, default:[]].count, 5 * 36)
    XCTAssertFalse(mesh.batches[.wood, default:[]].isEmpty)
    let floor = mesh.batches[.cement, default:[]].filter { $0.n.y > 0.99 }
    let tiles = mesh.batches[.sangamTerrazzo,default:[]]
    XCTAssertEqual(tiles.count,6)
    XCTAssertTrue(tiles.allSatisfy { $0.n.y > 0.99 && abs($0.p.y-shop.floorY) < 0.001 })
    XCTAssertEqual(Set(tiles.map { SIMD2($0.p.x,$0.p.z) }).count,4)
    let dado = mesh.batches[.sangamWallTile,default:[]]
    XCTAssertEqual(dado.count,shop.interior.walls.count*6)
    let doorway = shop.interior.doorway
    for v in dado where abs(v.p.x-doorway.upper.x) < 0.02 {
      XCTAssertFalse(v.p.z > doorway.lower.y+0.001 && v.p.z < doorway.upper.y-0.001)
    }
    for vertex in floor where shop.ramp.contains([vertex.p.x,vertex.p.z], margin:-0.001) {
      XCTAssertEqual(vertex.p.y, (RegionalShops.floor(at:[vertex.p.x,vertex.p.z]) ?? 0) + 0.004, accuracy:0.002)
    }
  }
}
