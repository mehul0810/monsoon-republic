import AegisCore
import MonsoonAssets
import XCTest

final class TeaRefinementTests: XCTestCase {
  func testPortraitMapIsBoundedAndHasDistinctSurfaceRegions() throws {
    let atlas = try DistrictDecoration.quarterRaster("kavya-portrait", size: 512)
    XCTAssertEqual(atlas.count, 1_048_576)
    XCTAssertThrowsError(try DistrictDecoration.quarterRaster("kavya-portrait", size: 128))
    func roughness(_ x: Double, _ y: Double) -> Double {
      let col = Int((x+0.089)*512/0.178)
      let row = Int((y-1.423)*512/0.186)
      var sum = 0
      for r in row-3...row+3 {
        for c in col-3...col+3 { sum += Int(atlas[4*(r*512+c)+3]) }
      }
      return Double(sum)/(49*255)
    }
    let upper = roughness(0.022,1.58)
    XCTAssertLessThan(roughness(0.005,1.479), upper-0.10)
    XCTAssertLessThan(roughness(0.002,1.518), upper-0.08)
  }

  func testDefaultCastTopologyUsesOnlyOriginalPoseSamples() throws {
    for name in ["kavya","kavya-outfit","dev","dev-apron"] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      let source = mesh.vertices.count
      let plan = try XCTUnwrap(TriangleRefinement(vertexCount: source, indices: mesh.indices))
      let total = source + plan.edges.count
      print("Cast refinement", name, source, total, plan.indices.count / 3)
      XCTAssertLessThanOrEqual(total,16384)
      XCTAssertLessThanOrEqual(plan.indices.count,49152)
      XCTAssertTrue(plan.edges.contains(where: { $0.smooth }))
      XCTAssertTrue(plan.edges.allSatisfy { Int($0.first) < source && Int($0.second) < source })
      XCTAssertTrue(plan.indices.allSatisfy { Int($0) < total })
      for sub in mesh.submeshes {
        let old = Set(mesh.indices[sub.indexRange])
        let start = sub.indexRange.lowerBound * 4
        let end = sub.indexRange.upperBound * 4
        for id in Set(plan.indices[start..<end]) {
          if Int(id) < source {
            XCTAssertTrue(old.contains(id))
          } else {
            let edge = plan.edges[Int(id)-source]
            XCTAssertTrue(old.contains(edge.first) && old.contains(edge.second))
          }
        }
      }
    }
  }
}
