import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class MarketStreetDetailTests: XCTestCase {
  func testPromenadeClearanceAndDetailPrefix() throws {
    typealias Market = RegionalAtlas.CoastMarket
    var allBays = 0
    for id in RegionalAtlas.nearby([1184,283]) {
      var kit = QuarterStreetscape()
      kit.marketStreetDetails(id)
      guard id.z == 16, id.x == 20 || id.x == 21 else {
        XCTAssertTrue(kit.batches.isEmpty)
        continue
      }
      let count = id.x == 20 ? 5 : 3
      allBays += count
      let lamps = try XCTUnwrap(kit.batches[.lampDiffuser])
      XCTAssertEqual(lamps.count,count*2*6*6)
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      XCTAssertEqual(leaves.filter { $0.uv.y == 0 }.count, count*13)
      let vertices = kit.batches.values.flatMap { $0 }
      XCTAssertLessThanOrEqual(vertices.count,count*1_140)
      XCTAssertTrue(vertices.allSatisfy { v in
        guard abs(simd_length(v.n)-1) < 0.001, v.p.y.isFinite else { return false }
        let bay = ((v.p.x-Market.bays[0])/11).rounded()*11 + Market.bays[0]
        guard bay >= id.lower.x, bay < id.lower.x + RegionalAtlas.sectorSize else { return false }
        let dx = abs(v.p.x-bay)
        if abs(v.p.z-Market.planter) < 0.7 {
          return dx < 1.96 && abs(v.p.y-RegionalAtlas.surface([bay,Market.planter])-0.45) < 0.08
        }
        let high = v.p.y - RegionalAtlas.surface([bay,Market.front]) > 2.51
        return dx < 4.95 && (high || (dx > 4.5 && v.p.z <= Market.front+0.03))
      })
      var painted = try XCTUnwrap(kit.batches[.painted])
      let prefix = try XCTUnwrap(kit.coarseVertexCount(for:.painted,vertices:&painted))
      XCTAssertEqual(prefix%3,0)
      XCTAssertTrue(painted.prefix(prefix).allSatisfy { $0.p.z > Market.front+0.9 && $0.p.z < Market.front+1.4 })
      XCTAssertEqual(painted.count-prefix,count*(14*18 + 6*36))
      XCTAssertNil(kit.coarseVertexCount(for:.wood,vertices:&painted))
    }
    XCTAssertEqual(allBays,8)
  }

  func testSectorDepartureAndReloadKeepPlacements() throws {
    guard RegionalAtlas.landscape else { throw XCTSkip("Requires MR_LANDSCAPE=1") }
    typealias Window = RegionalGroundWindow<[V4]>
    typealias Sector = RegionalAtlas.Sector
    let west = Sector(20,16), east = Sector(21,16)
    func load(_ id: Sector) throws -> [V4] {
      let kit = QuarterStreetscape(region:id)
      let count = kit.batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThanOrEqual(count*MemoryLayout<QuarterVertex>.stride, Window.sectorBytes)
      var painted = try XCTUnwrap(kit.batches[.painted])
      let prefix = try XCTUnwrap(kit.coarseVertexCount(for:.painted,vertices:&painted))
      return painted.dropFirst(prefix).map { $0.p }
    }
    let first = try Window().loading([west,east], upload:load)
    let next = try first.loading([east], upload:load)
    XCTAssertNil(next.payload(west))
    let back = try next.loading([east,west], upload:load)
    XCTAssertEqual(first.payload(west),back.payload(west))
    XCTAssertEqual(first.payload(east),back.payload(east))
    XCTAssertNotEqual(first.payload(west),first.payload(east))
  }
}
