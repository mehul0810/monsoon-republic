import Foundation
import MonsoonAssets
@testable import MonsoonApplication
import XCTest

final class PhotoPhoneSkinTests: XCTestCase {
  func testSkinMatchesOriginalMeshAndLimitsMovementToTheRightArm() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let url = try DistrictDecoration.quarterResource("kavya-photo",extension:"phone")
    let data = try XCTUnwrap(PhotoPhoneSkin.read(from:url,vertexCount:mesh.vertices.count))
    XCTAssertNil(try PhotoPhoneSkin.read(from:url,vertexCount:mesh.vertices.count+1))
    var handVertices = 0
    for (index, vertex) in mesh.vertices.enumerated() {
      let offset = 56+index*3
      XCTAssertLessThanOrEqual(data[offset+2],data[offset+1])
      XCTAssertLessThanOrEqual(data[offset+1],data[offset])
      if data[offset+2] > 128 { handVertices += 1 }
      if vertex.position.x > 0.08 || vertex.position.y < 0.60 {
        XCTAssertEqual(data[offset],0,"Unexpected influence at vertex \(index)")
      }
    }
    XCTAssertGreaterThan(handVertices,80)
    // The game prop buffer is derived from these exact three idle joints.
    let wrist = data.withUnsafeBytes { bytes in
      Float(bitPattern:UInt32(littleEndian:bytes.loadUnaligned(fromByteOffset:40,as:UInt32.self)))
    }
    XCTAssertEqual(wrist,-0.2673477,accuracy:0.00001)
  }

  func testRejectsNonfinitePivotAndUnboundedOrInvalidWeights() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let url = try DistrictDecoration.quarterResource("kavya-photo",extension:"phone")
    let original = try Data(contentsOf:url)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:directory) }
    let path = directory.appendingPathComponent("bad.phone")
    var bad = original
    bad[8] = 0; bad[9] = 0; bad[10] = 0x80; bad[11] = 0x7f
    try bad.write(to:path)
    XCTAssertNil(try PhotoPhoneSkin.read(from:path,vertexCount:mesh.vertices.count))
    try Data(original.dropLast()).write(to:path)
    XCTAssertNil(try PhotoPhoneSkin.read(from:path,vertexCount:mesh.vertices.count))
    bad = original
    bad[56] = 0; bad[57] = 255
    try bad.write(to:path)
    XCTAssertNil(try PhotoPhoneSkin.read(from:path,vertexCount:mesh.vertices.count))
    XCTAssertNil(try PhotoPhoneSkin.read(from:path,vertexCount:4097))
  }
}
