import AegisCore
import XCTest
@testable import MonsoonApplication

final class PortraitAttachmentTests: XCTestCase {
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
