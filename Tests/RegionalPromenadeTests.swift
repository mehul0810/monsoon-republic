import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalPromenadeTests: XCTestCase {
  func testCollarsKeepTheTurningApronsAndExistingGrovesClear() throws {
    let roots = RegionalAtlas.promenadePalms
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(roots.isEmpty)
      return
    }
    XCTAssertEqual(roots.count,12)
    let layout = try DistrictLayout.loadRegion()
    for (i,foot) in roots.enumerated() {
      let p = (foot.lower+foot.upper)/2
      XCTAssertTrue(layout.buildings.contains(foot))
      XCTAssertTrue(layout.pedestrianObstacles.contains(foot))
      XCTAssertFalse(RegionalAtlas.passable(p,radius:0.29))
      XCTAssertTrue(RegionalAtlas.passable(p+[1.2,0],radius:0.29))
      XCTAssertFalse(RegionalFlyover.overlapsDeck(p,radius:6))
      for other in roots.dropFirst(i+1) {
        XCTAssertGreaterThan(simd_distance(p,(other.lower+other.upper)/2),11)
      }
      for z in 8...11 {
        for x in 32...41 {
          if let grove = RegionalAtlas.tree(cellX:x,cellZ:z) {
            XCTAssertGreaterThan(simd_distance(grove.center,p),19)
          }
        }
      }
    }
    for x in 1130...1238 {
      XCTAssertTrue(RegionalAtlas.passable([Float(x),297],radius:0.29))
    }
  }

  func testRootedWindGeometryAndSectorBudgets() throws {
    var count = 0
    for sector in RegionalAtlas.nearby([1184,297]) {
      var kit = QuarterStreetscape()
      kit.regionalPromenade(sector)
      guard RegionalAtlas.landscape && sector.z == 16 && (20...21).contains(sector.x) else {
        XCTAssertTrue(kit.batches.isEmpty)
        continue
      }
      let additions = kit.batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThanOrEqual(additions,5000)
      let total = QuarterStreetscape(region:sector).batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThanOrEqual(total*MemoryLayout<QuarterVertex>.stride,8 << 20)
      let bark = try XCTUnwrap(kit.batches[.wood])
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      XCTAssertEqual(bark.count,6*216)
      XCTAssertEqual(leaves.count,6*540)
      for j in 0..<6 {
        let foot = RegionalAtlas.promenadePalms[count]
        let root = (foot.lower+foot.upper)/2
        let v = bark[j*216]
        XCTAssertTrue(foot.contains([v.p.x,v.p.z]))
        XCTAssertLessThan(v.p.y,RegionalAtlas.meshGround(root))
        let blades = leaves[j*540..<(j+1)*540]
        XCTAssertTrue(blades.contains { $0.uv.y == 0 })
        XCTAssertTrue(blades.contains { $0.uv.y == 1 })
        XCTAssertTrue(blades.allSatisfy { leaf in
          let p = SIMD2(leaf.p.x,leaf.p.z)
          return leaf.p.y-RegionalAtlas.meshGround(p) > 4.5 &&
            simd_distance(p,root) < 5.45 && abs(simd_length(leaf.n)-1) < 0.001 &&
            (0...1).contains(leaf.uv.x) && (0...1).contains(leaf.uv.y) &&
            simd_distance(p,[1130,297]) > 10.2 && simd_distance(p,[1238,297]) > 10.2
        })
        count += 1
      }
    }
    XCTAssertEqual(count,RegionalAtlas.promenadePalms.count)
  }
}
