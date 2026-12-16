import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class LandscapeTests: XCTestCase {
  func testBackdropUsesTheGameBoundaryAndUpwardTriangles() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE")
    XCTAssertTrue(RegionalAtlas.CoastMarket.surfaceStudy)
    let kit = QuarterStreetscape.landscapeRim()
    let land = try XCTUnwrap(kit.batches[.distantLand])
    XCTAssertLessThan(land.count,160_000)
    let scrub = RegionalGroundCover.scrub.flatMap { $0.map(\.center) }
    let expectedScrub = Set(scrub)
    XCTAssertEqual(expectedScrub.count,scrub.count)
    var scrubVertices = [SIMD2<Float>:Int]()
    var treeVertices = [SIMD2<Float>:Int]()
    var roots = Set<SIMD2<Float>>()
    var edge = Set<SIMD2<Float>>()
    var sloped = 0
    for i in stride(from:0,to:land.count,by:3) {
      func point(_ j:Int) -> SIMD3<Float> {
        let p = land[i+j].p
        return [p.x,p.y,p.z]
      }
      let normal = simd_cross(point(1)-point(0),point(2)-point(0))
      XCTAssertGreaterThan(normal.y,0)
      for v in land[i...i+2] {
        let p = SIMD2(v.p.x,v.p.z)
        XCTAssertEqual(simd_length(SIMD3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.001)
        if v.uv.x > 500 {
          let root = SIMD2(v.uv.x-4000,v.uv.y)
          if expectedScrub.contains(root) {
            scrubVertices[root,default:0] += 1
          } else {
            treeVertices[root,default:0] += 1
            if roots.insert(root).inserted {
              let source = RegionalAtlas.tree(cellX:Int(floor(root.x/32)),cellZ:Int(floor(root.y/32)))
              XCTAssertEqual(source?.center,root)
            }
          }
        } else if RegionalAtlas.bounds.contains(p) {
          if edge.insert(p).inserted {
            XCTAssertEqual(v.p.y,RegionalAtlas.ground(p),accuracy:0.001)
          }
        } else if v.n.y < 0.95 { sloped += 1 }
      }
    }
    XCTAssertEqual(edge.count,1401)
    XCTAssertGreaterThan(sloped,100)
    XCTAssertGreaterThan(roots.count,200)
    var expectedTrees = Set<SIMD2<Float>>()
    for z in -94...31 {
      for x in -94...93 {
        if let tree = RegionalAtlas.tree(cellX:x,cellZ:z), RegionalAtlas.bounds.contains(tree.center) {
          expectedTrees.insert(tree.center)
        }
      }
    }
    XCTAssertTrue(expectedTrees.isDisjoint(with:expectedScrub))
    XCTAssertEqual(roots,expectedTrees)
    XCTAssertTrue(treeVertices.values.allSatisfy { $0 == 15 })
    XCTAssertEqual(Set(scrubVertices.keys),expectedScrub)
    XCTAssertTrue(scrubVertices.values.allSatisfy { $0 == 12 })
    XCTAssertEqual(land.count,1400*8*6+roots.count*15+scrub.count*12)
    print("Regional perimeter vertices",land.count,"canopies",roots.count,"scrub",scrub.count)
  }
}
