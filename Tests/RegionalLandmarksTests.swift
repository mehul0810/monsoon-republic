import AegisCore
import MonsoonWorld
import simd
import XCTest

@testable import MonsoonApplication

final class RegionalLandmarksTests: XCTestCase {
  func testLandmarkBudgetTerrainAndApproachClearance() throws {
    var kit = QuarterStreetscape()
    kit.regionalLandmarks()
    let count = kit.batches.values.reduce(0) { $0+$1.count }
    XCTAssertLessThanOrEqual(count,55_000)
    let samples = [RegionalAtlas.Point(-2400,-1480),[-493,-1512],[-395,-1598],[-296,-1492]]
    var lowest = [Float](repeating:.infinity,count:samples.count)
    var highest = [Float](repeating:-.infinity,count:samples.count)
    var unique = Set<V3>()
    for batch in kit.batches.values {
      XCTAssertTrue(batch.count.isMultiple(of:3))
      for v in batch {
        XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
        let p = V3(v.p.x,v.p.y,v.p.z)
        guard unique.insert(p).inserted else { continue }
        let xz = RegionalAtlas.Point(p.x,p.z)
        XCTAssertTrue(RegionalAtlas.bounds.contains(xz,margin:0))
        XCTAssertGreaterThan(RegionalAtlas.carriageway(xz).distance,100)
        XCTAssertGreaterThan(RegionalAtlas.bank(xz),30)
        XCTAssertFalse(RegionalAtlas.sites.contains { $0.bounds.contains(xz,margin:20) })
        let index = try XCTUnwrap(samples.indices.first { i in
          simd_distance(samples[i],xz) < (i == 0 ? 220 : 50)
        })
        let offset = p.y-RegionalAtlas.meshGround(xz)
        lowest[index] = min(lowest[index],offset)
        highest[index] = max(highest[index],offset)
      }
    }
    for i in samples.indices {
      XCTAssertLessThan(lowest[i],0)
      XCTAssertGreaterThan(highest[i],i == 0 ? 50 : 9)
    }
  }
}
