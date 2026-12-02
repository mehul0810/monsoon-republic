import AegisCore
import Foundation
import MonsoonAssets
import XCTest
@testable import MonsoonApplication

final class BungalowNeighborOuterwearTests: XCTestCase {
  func testEachNeighborHasBoundedPoseMatchedOuterLayer() throws {
    for name in ["idris","elena","mahesh"] {
      let body=try DistrictDecoration.authoredMesh(name)
      let url=try DistrictDecoration.quarterResource(name,extension:"poses")
      let source=try XCTUnwrap(readExactDistrictBytes(from:url,expected:16+body.vertices.count*6*12*12))
      let layer=try XCTUnwrap(BungalowNeighborOuterwear.build(mesh:body,source:source))
      XCTAssertGreaterThan(layer.indices.count,0)
      XCTAssertLessThanOrEqual(layer.indices.count,3_000)
      XCTAssertEqual(layer.poses.count,body.vertices.count*6*12*12)
      XCTAssertTrue(layer.indices.allSatisfy { Int($0) < body.vertices.count })
      XCTAssertNotEqual(layer.poses,Data(source.dropFirst(16)))
      XCTAssertNil(BungalowNeighborOuterwear.build(mesh:body,source:Data(source.dropLast())))
      XCTAssertNil(BungalowNeighborOuterwear.build(mesh:body,source:source,clearance:.nan))
      var bad=source
      bad[0]=0
      XCTAssertNil(BungalowNeighborOuterwear.build(mesh:body,source:bad))
    }
  }
}
