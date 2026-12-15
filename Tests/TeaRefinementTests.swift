import AegisCore
import MonsoonAssets
import XCTest

final class TeaRefinementTests: XCTestCase {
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
