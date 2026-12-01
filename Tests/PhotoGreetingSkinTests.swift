import Foundation
import MonsoonAssets
@testable import MonsoonApplication
import XCTest

final class PhotoGreetingSkinTests: XCTestCase {
  func testSkinMatchesBothPhotoMeshesAndOnlyMovesTheRightArm() throws {
    for name in ["kavya-photo", "idris-photo"] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      let url = try DistrictDecoration.quarterResource(name,extension:"greet")
      let data = try XCTUnwrap(PhotoGreetingSkin.read(from:url,vertexCount:mesh.vertices.count))
      XCTAssertNil(try PhotoGreetingSkin.read(from:url,vertexCount:mesh.vertices.count+1))
      var arm = 0, hand = 0
      for (index,vertex) in mesh.vertices.enumerated() {
        let shoulder = data[40+index*2]
        let elbow = data[41+index*2]
        XCTAssertLessThanOrEqual(elbow,shoulder)
        if shoulder > 12 { arm += 1 }
        if elbow > 128 { hand += 1 }
        if vertex.position.x > 0.08 || vertex.position.y < 0.60 {
          XCTAssertEqual(shoulder,0,"\(name) unrelated vertex \(index)")
        }
      }
      XCTAssertGreaterThan(arm,200,name)
      XCTAssertGreaterThan(hand,80,name)
      XCTAssertLessThan(arm,mesh.vertices.count/3,name)
    }
  }

  func testRejectsMalformedSkinWithoutAllocatingUnboundedInput() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let original = try Data(contentsOf:DistrictDecoration.quarterResource("kavya-photo",extension:"greet"))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:directory) }
    let path = directory.appendingPathComponent("bad.greet")
    var bad = original
    bad[0] = 0
    try bad.write(to:path)
    XCTAssertNil(try PhotoGreetingSkin.read(from:path,vertexCount:mesh.vertices.count))
    bad = original
    bad[8] = 0
    bad[9] = 0
    bad[10] = 0x80
    bad[11] = 0x7f
    try bad.write(to:path)
    XCTAssertNil(try PhotoGreetingSkin.read(from:path,vertexCount:mesh.vertices.count))
    XCTAssertNil(try PhotoGreetingSkin.read(from:path,vertexCount:4097))
  }
}
