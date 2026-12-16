import Foundation
import MonsoonAssets
import XCTest
@testable import MonsoonApplication

final class RegionalFrontageTests: XCTestCase {
  typealias Kit = QuarterStreetscape.FrontageKit

  func testModuleGeometryAndMirror() throws {
    let kit = try XCTUnwrap(Kit.bundled)
    for name in ["balcony","screen","vent"] {
      let rows = try XCTUnwrap(kit.modules[name])
      var front = QuarterStreetscape(), back = QuarterStreetscape()
      front.frontage(name,at:.zero)
      back.frontage(name,at:.zero,facing:-1)
      let z = front.batches.values.flatMap { $0.map { $0.p.z } }.sorted()
      let other = back.batches.values.flatMap { $0.map { -$0.p.z } }.sorted()
      XCTAssertEqual(z.count,36*rows.count)
      XCTAssertEqual(z,other)
      XCTAssertTrue(z.allSatisfy { $0 >= 0 && $0 <= 0.951 })
    }
  }

  func testRejectedKitAndRecovery() throws {
    let data = try Data(contentsOf:DistrictDecoration.quarterResource("frontage",extension:"json"))
    XCTAssertNil(Kit.decode(Data(count:8193)))
    XCTAssertNil(Kit.decode(data.dropLast(5)))
    var root = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
    let modules = try XCTUnwrap(root["modules"] as? [String:[[Int]]])
    for row in [[Int.min,0,0,1,1,1,1],[0,0,0,1,1,1,6],[0,0,0,1,1,0,0],[0,0,10,1,1,40,0],[0,0,950,1,1,1,0],[1]] {
      var changed = modules
      changed["balcony"]?[0] = row
      root["modules"] = changed
      XCTAssertNil(Kit.decode(try JSONSerialization.data(withJSONObject:root)))
    }
    XCTAssertNotNil(Kit.decode(data))
  }
}
