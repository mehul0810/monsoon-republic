import Foundation
import XCTest
@testable import MonsoonApplication

final class EngineRevisionTests: XCTestCase {
  func testRuntimeRevisionMatchesTheResolvedDependency() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let lock = try Data(contentsOf: root.appendingPathComponent("Package.resolved"))
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with:lock) as? [String:Any])
    let pins = try XCTUnwrap(object["pins"] as? [[String:Any]])
    let engine = try XCTUnwrap(pins.first { ($0["location"] as? String) == "https://github.com/mehul0810/aegis-engine.git" })
    let state = try XCTUnwrap(engine["state"] as? [String:Any])
    let revision = try XCTUnwrap(state["revision"] as? String)
    XCTAssertEqual(revision,RegionalResolution.engineRevision)
  }
}
