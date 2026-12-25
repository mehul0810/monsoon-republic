import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class SharedCanopyUpgradeTests: XCTestCase {
  func testCityShadedLeavesAndGroundedSupportsFitStandingTreeBudget() throws {
    for source in CityPlan.trees.prefix(12) {
      var tree = QuarterStreetscape(), repeatTree = QuarterStreetscape()
      tree.shadeTree(source)
      repeatTree.shadeTree(source)
      let leaves = try XCTUnwrap(tree.batches[.districtLeaf])
      let wood = try XCTUnwrap(tree.batches[.wood])
      let again = try XCTUnwrap(repeatTree.batches[.districtLeaf])
      XCTAssertEqual(leaves.count,6*28*(3*12+5*6))
      // Former leaf budget is reused for the twigs, plus one short base collar.
      XCTAssertLessThanOrEqual(leaves.count+wood.count,6*52*7*6+42*8+36)
      XCTAssertEqual(leaves.count,again.count)
      XCTAssertTrue(zip(leaves,again).allSatisfy {
        $0.p == $1.p && $0.tint == $1.tint && $0.uv == $1.uv && $0.n == $1.n
      })
      XCTAssertTrue(leaves.allSatisfy {
        $0.p.y > 2.1 && $0.p.y < 7.5 &&
        (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y) &&
        abs(simd_length($0.n)-1) < 0.001 && $0.n.y > 0 &&
        $0.tint.y > $0.tint.x && $0.tint.y > $0.tint.z
      })
      XCTAssertTrue(leaves.contains { $0.uv.y == 0 })
      XCTAssertTrue(leaves.contains { $0.uv.y == 1 })
      XCTAssertGreaterThan(Set(leaves.map(\.tint)).count,80)
      // A circular, orthogonal collar on a leaning trunk deliberately
      // intersects the ground plane rather than floating above it.
      XCTAssertTrue(wood.allSatisfy { $0.p.y >= -0.06 && abs(simd_length($0.n)-1)<0.001 })
      let rootRing = wood.filter {
        abs($0.p.y) <= 0.06 && simd_length(SIMD2($0.p.x,$0.p.z)-source.center) < 0.25
      }
      XCTAssertTrue(rootRing.contains { $0.p.y <= 0 })
      XCTAssertTrue(rootRing.contains { $0.p.y >= 0 })
    }
  }
}
