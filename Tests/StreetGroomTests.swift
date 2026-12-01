import Foundation
import MonsoonAssets
import XCTest
import simd

final class StreetGroomTests: XCTestCase {
  func testLayeredLocksStayAttachedToTheUndercoatThroughBakedMotion() throws {
    for (name, clips) in [("kavya", 12), ("dev", 4)] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      func group(width: Int) throws -> [Int] {
        let material = try XCTUnwrap(mesh.materials.first { $0.baseColor?.width == width })
        let draw = try XCTUnwrap(mesh.submeshes.first { $0.material == material.handle })
        return Array(Set(mesh.indices[draw.indexRange].map(Int.init))).sorted()
      }
      func anchors(_ ids: [Int]) throws -> [Int] {
        return try [
          XCTUnwrap(ids.min { mesh.vertices[$0].position.y < mesh.vertices[$1].position.y }),
          XCTUnwrap(ids.max { mesh.vertices[$0].position.x < mesh.vertices[$1].position.x }),
        ]
      }
      let undercoat = try group(width: 128)
      let coat = try anchors(undercoat)
      let locks = try anchors(group(width: 64))
      // The accessory points are rigidly head-weighted. Pick three from the
      // groom itself to remove head translation and rotation before measuring sway.
      let crown = undercoat.filter { mesh.vertices[$0].position.y > 1.55 }
      let side = crown.min { mesh.vertices[$0].position.x < mesh.vertices[$1].position.x }
      let front = crown.max { mesh.vertices[$0].position.z < mesh.vertices[$1].position.z }
      let movingTail = name == "kavya"
      if movingTail { XCTAssertNotNil(side); XCTAssertNotNil(front) }
      var largestWalk: Float = 0, largestRun: Float = 0
      let pairs = [(coat[0], locks[0]), (coat[1], locks[1])]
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
          if movingTail, let side, let front {
            func tipInHead(_ point: (Int) -> SIMD3<Float>) -> SIMD3<Float> {
              let origin = point(coat[1])
              let x = simd_normalize(point(side) - origin)
              let y = simd_normalize(simd_cross(x, point(front) - origin))
              let offset = point(locks[0]) - origin
              return [simd_dot(offset,x), simd_dot(offset,y), simd_dot(offset,simd_cross(x,y))]
            }
            let displacement = simd_distance(tipInHead(point), tipInHead { mesh.vertices[$0].position })
            switch frame / 12 {
            case 1: largestWalk = max(largestWalk, displacement)
            case 2, 10: largestRun = max(largestRun, displacement)
            default: XCTAssertLessThan(displacement, 0.004)
            }
          }
          let flexible = movingTail && [1, 2, 10].contains(frame / 12)
          for (a, b) in pairs + (flexible ? [] : [(coat[1], locks[0])]) {
            XCTAssertEqual(
              simd_distance(point(a), point(b)),
              simd_distance(mesh.vertices[a].position, mesh.vertices[b].position),
              accuracy: 0.0025, "\(name), frame \(frame)")
          }
        }
      }
      if movingTail {
        XCTAssertTrue((0.018...0.044).contains(largestWalk), "walk braid displacement: \(largestWalk)")
        XCTAssertTrue((0.029...0.060).contains(largestRun), "run braid displacement: \(largestRun)")
      }
    }
  }
}
