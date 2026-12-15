import AegisCore
import XCTest
import CryptoKit
@testable import MonsoonApplication

final class PortraitAttachmentTests: XCTestCase {
  func testControlSidecarRequiresExactGeometryAndActiveChannels() throws {
    var mesh = SHA256()
    mesh.update(data:Data([42]))
    func encode(_ bytes: [UInt8]) -> Data {
      var h = mesh
      h.update(data:Data(bytes))
      return Data(h.finalize()) + Data(bytes)
    }
    let data = encode([255,128,1,2,3,4])
    let decoded = try PortraitAttachment.decodeControls(data,count:1,meshHash:mesh)
    XCTAssertEqual(decoded.first?[0],1)
    XCTAssertEqual(decoded.first?[5],4.0/255.0)
    XCTAssertThrowsError(try PortraitAttachment.decodeControls(data,count:1,meshHash:SHA256()))
    XCTAssertThrowsError(try PortraitAttachment.decodeControls(data.dropLast(),count:1,meshHash:mesh))
    XCTAssertThrowsError(try PortraitAttachment.decodeControls(data,count:Int.max,meshHash:mesh))
    XCTAssertThrowsError(try PortraitAttachment.decodeControls(encode([0,1,2,3,4,5]),count:1,meshHash:mesh))
  }

  func testGripRejectsReorderedBindAndDamagedWeights() throws {
    let positions: [V3] = [[0,0,0],[1,0,0]]
    let bind = Data(repeating:0,count:12) + Data([0,0,128,63]) + Data(repeating:0,count:8)
    let weights = Data([255,0,0,0,0,0,60,60,60,60])
    let encoded = Data(SHA256.hash(data:bind+weights)) + weights
    let grip = try PortraitAttachment.decodeGrip(encoded, positions:positions)
    XCTAssertEqual(grip[0][0],1)
    XCTAssertEqual(grip[1][4],Float(60)/255)
    XCTAssertThrowsError(try PortraitAttachment.decodeGrip(encoded,positions:positions.reversed()))
    XCTAssertThrowsError(try PortraitAttachment.decodeGrip(encoded.dropLast(),positions:positions))
    XCTAssertThrowsError(try PortraitAttachment.decodeGrip(encoded,positions:[[.nan,0,0],[1,0,0]]))
    XCTAssertThrowsError(try PortraitAttachment.decodeGrip(encoded.dropLast()+Data([59]),positions:positions))
  }

  private func fixture(_ slot: UInt16) throws -> SceneMesh {
    let id = SceneMesh.MaterialHandle(rawValue:slot)
    let points: [V3] = [[-0.049,1.65,0.064],[0.049,1.65,0.064],[0,1.73,0.068],
                        [-0.02,1.59,0.04],[0.02,1.59,0.04],[0,1.61,0.08],[0,1.40,0.03]]
    let vertices = points.map { SceneMesh.Vertex(position:$0, normal:[0,0,1]) }
    let material = try XCTUnwrap(SceneMesh.Material(handle:id,linearColor:[1,1,1]))
    let submesh = try XCTUnwrap(SceneMesh.Submesh(indexRange:0..<9,material:id))
    return try XCTUnwrap(SceneMesh(vertices:vertices,indices:[0,1,2,3,4,5,3,4,6],
      materials:[material],submeshes:[submesh]))
  }

  func testLandmarksStayInOriginalStream() throws {
    let face = try fixture(1)
    XCTAssertEqual(try PortraitAttachment.landmarks(face,first:100),[100,6,101,102])
    XCTAssertThrowsError(try PortraitAttachment.landmarks(face,first:Int.max))
    XCTAssertThrowsError(try PortraitAttachment.landmarks(face,first:-1))
    XCTAssertThrowsError(try PortraitAttachment.landmarks(fixture(0),first:0))
  }

  func testRemoveOnlyCompleteInsertTriangles() throws {
    let body = try fixture(0)
    XCTAssertEqual(PortraitAttachment.bodyIndices(body),[3,4,6])
    XCTAssertEqual(body.indices.count,9)
  }
}
