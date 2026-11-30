import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class TeaResidentTests: XCTestCase {
  func testDoorwayVisitYieldsAndReturnsToStool() throws {
    let layout = try DistrictLayout.loadQuarter()
    var s = QuarterSession(layout)
    let passing = SIMD2<Float>(11.3, TeaResident.home.y)
    s.scene.player.position = passing
    func advance(_ frames: Int) {
      for _ in 0..<frames {
        let before = s.dev.position
        s.advance(1 / 60)
        XCTAssertLessThanOrEqual(simd_distance(before, s.dev.position), 0.019)
        XCTAssertGreaterThanOrEqual(simd_distance(s.dev.position, s.scene.player.position), 0.589)
        XCTAssertFalse(
          layout.pedestrianObstacles.contains { $0.contains(s.dev.position, margin: 0.24) })
      }
    }
    advance(230)
    XCTAssertEqual(s.dev.phase, .waiting)
    XCTAssertGreaterThan(s.dev.position.x, TeaResident.threshold.x + 0.9)
    XCTAssertTrue(s.canGreetDev)
    s.input.key(14, pressed: true)
    advance(60)
    XCTAssertFalse(s.scene.driving)
    XCTAssertEqual(s.dev.phase, .greeting)
    XCTAssertEqual(s.dev.gesture, 1)
    s.input.key(14, pressed: false)
    s.scene.player.position = [15, 6.6]
    advance(650)
    XCTAssertEqual(s.dev.position, TeaResident.home)
    XCTAssertEqual(s.dev.phase, .seated)
    XCTAssertEqual(s.dev.seated, 1)
    XCTAssertEqual(s.dev.heading, -.pi / 2, accuracy: 0.12)
    advance(180)
    XCTAssertEqual(s.dev.phase, .seated)
    s.scene.player.position = layout.playerStart
    advance(2)
    s.scene.player.position = [10, 7]
    advance(30)
    XCTAssertEqual(s.dev.phase, .rising)
    s.input.key(15, pressed: true)
    advance(1)
    XCTAssertEqual(s.dev.phase, .seated)
    XCTAssertFalse(s.dev.acknowledged)
  }

  func testUnobstructedWalkReachesTheActualDoorway() throws {
    let layout = try DistrictLayout.loadQuarter()
    let room = try XCTUnwrap(layout.interiors[4])
    var resident = TeaResident()
    for _ in 0..<360 {
      resident.advance(1 / 60, player: [10.1, 6.8], onFoot: true)
    }
    XCTAssertEqual(resident.phase, .waiting)
    XCTAssertEqual(resident.position.x, room.bounds.lower.x + 0.25, accuracy: 0.001)
    XCTAssertEqual(resident.position.y, TeaResident.threshold.y)
    XCTAssertTrue(resident.canGreet([10.1, 6.8]))
    for _ in 0..<1000 { resident.advance(1 / 60, player: [10.1, 6.8], onFoot: true) }
    XCTAssertEqual(resident.phase, .seated)
    XCTAssertEqual(resident.position, TeaResident.home)
  }
  func testBakedShoeFloorAndStoolContactAcrossRise() throws {
    let mesh = try DistrictDecoration.authoredMesh("dev")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("dev", extension: "poses"))
    let n = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + 48 * n * 12)
    guard data.count == 16 + 48 * n * 12 else { return }
    func points(_ clip: Int, _ sample: Int) -> [SIMD3<Float>] {
      data.withUnsafeBytes { bytes in
        (0..<n).map { i in
          let at = 16 + ((clip * 12 + sample) * n + i) * 12
          func axis(_ j: Int) -> Float {
            Float(bytes.loadUnaligned(fromByteOffset: at + j * 2, as: Int16.self)) / 1000
          }
          return SIMD3(axis(0), axis(1), axis(2))
        }
      }
    }
    for clip in 0..<4 {
      for frame in 0..<12 {
        let pose = points(clip, frame)
        XCTAssertEqual(pose.map(\.y).min(), 0)
      }
    }
    let walkA = points(1, 3)
    let walkB = points(1, 9)
    let stand = points(0, 0)
    let sit = points(2, 0)
    let shoes = stand.indices.filter { stand[$0].y < 0.08 }
    XCTAssertGreaterThan(shoes.map { abs(walkA[$0].z - walkB[$0].z) }.max() ?? 0, 0.25)
    // Clip the actual model triangles over the top surface. Edges can cross it
    // even when every corner lies outside its footprint.
    let stool = TeaResident.stool
    let home = TeaResident.home
    let planes: [(Int, Float, Float)] = [
      (2, home.x - stool.upper.x, 1), (2, home.x - stool.lower.x, -1),
      (0, stool.lower.y - home.y, 1), (0, stool.upper.y - home.y, -1),
    ]
    for blend: Float in [0, 0.25, 0.5, 0.75, 1] {
      let p = zip(stand, sit).map { $0 + ($1 - $0) * blend }
      for side: Float in [-1, 1] {
        let sole = shoes.filter { side * stand[$0].x > 0 }.map { p[$0].y }.min()
        XCTAssertLessThan(try XCTUnwrap(sole), 0.01)
      }
      var lowest = Float.infinity
      for i in stride(from: 0, to: mesh.indices.count, by: 3) {
        var poly = mesh.indices[i...i + 2].map { p[Int($0)] }
        for (axis, boundary, sign) in planes {
          guard !poly.isEmpty else { break }
          var clipped = [SIMD3<Float>]()
          for j in poly.indices {
            let a = poly[j]
            let b = poly[(j + 1) % poly.count]
            let d = sign * (a[axis] - boundary)
            let e = sign * (b[axis] - boundary)
            if d >= 0 { clipped.append(a) }
            if (d >= 0) != (e >= 0) { clipped.append(a + (b - a) * (d / (d - e))) }
          }
          poly = clipped
        }
        for v in poly { lowest = min(lowest, v.y) }
      }
      XCTAssertGreaterThanOrEqual(lowest, TeaResident.seatHeight - 0.004)
      if blend == 1 { XCTAssertEqual(lowest, TeaResident.seatHeight, accuracy: 0.004) }
    }
  }
}
