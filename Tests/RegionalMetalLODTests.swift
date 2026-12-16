import XCTest
@testable import MonsoonApplication

final class RegionalMetalLODTests: XCTestCase {
  func testOnlyWholeThinFittingsMoveBehindStructuralTriangles() throws {
    var kit = QuarterStreetscape()
    kit.box([0,2,0],[2.6,0.084,0.09],.metal,[1,1,1])
    kit.box([0,0,0],[3,1.54,3.6],.metal,[1,1,1])
    let original = try XCTUnwrap(kit.batches[.metal])
    var vertices = original
    XCTAssertEqual(RegionalMetalLOD.partition(&vertices),36)
    XCTAssertEqual(vertices.prefix(36).map(\.p),original.suffix(36).map(\.p))
    XCTAssertEqual(vertices.suffix(36).map(\.p),original.prefix(36).map(\.p))
    var broken = original
    broken[35].p.x += 0.01
    XCTAssertNil(RegionalMetalLOD.partition(&broken))
    var onlyDetail = Array(original.prefix(36))
    XCTAssertNil(RegionalMetalLOD.partition(&onlyDetail))
  }
}
