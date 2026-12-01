import Foundation
import MonsoonAssets
import XCTest
import simd

final class StreetGroomTests: XCTestCase {
  func testLayeredLocksStayAttachedToTheUndercoatThroughBakedMotion() throws {
    for (name, clips) in [("kavya", 10), ("dev", 4)] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      func anchors(width: Int) throws -> [Int] {
        let material = try XCTUnwrap(mesh.materials.first { $0.baseColor?.width == width })
        let draw = try XCTUnwrap(mesh.submeshes.first { $0.material == material.handle })
        let ids = Array(Set(mesh.indices[draw.indexRange].map(Int.init))).sorted()
        return try [
          XCTUnwrap(ids.min { mesh.vertices[$0].position.y < mesh.vertices[$1].position.y }),
          XCTUnwrap(ids.max { mesh.vertices[$0].position.x < mesh.vertices[$1].position.x }),
        ]
      }
      let coat = try anchors(width: 128)
      let locks = try anchors(width: 64)
      let pairs = [(coat[0], locks[0]), (coat[1], locks[0]), (coat[1], locks[1])]
      let n = mesh.vertices.count
      let data = try Data(contentsOf: DistrictDecoration.quarterResource(name, extension: "poses"))
      XCTAssertEqual(data.count, 16 + clips * 12 * n * 12)
      guard data.count == 16 + clips * 12 * n * 12 else { continue }
      data.withUnsafeBytes { raw in
        for frame in 0..<(clips * 12) {
          func point(_ vertex: Int) -> SIMD3<Float> {
            let start = 16 + (frame * n + vertex) * 12
            func axis(_ i: Int) -> Float {
              Float(raw.loadUnaligned(fromByteOffset: start + i * 2, as: Int16.self)) / 1000
            }
            return [axis(0), axis(1), axis(2)]
          }
          for (a, b) in pairs {
            XCTAssertEqual(
              simd_distance(point(a), point(b)),
              simd_distance(mesh.vertices[a].position, mesh.vertices[b].position),
              accuracy: 0.0025, "\(name), frame \(frame)")
          }
        }
      }
    }
  }
}
