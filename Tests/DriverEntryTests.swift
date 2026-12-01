import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class DriverEntryTests: XCTestCase {
  func testAuthoredHandFollowsTheRenderedHandleBeforeSeating() throws {
    let door = try DistrictDecoration.authoredMesh("quarter-door")
    let metal = try XCTUnwrap(door.submeshes.first { $0.material.rawValue == 5 })
    let points = door.indices[metal.indexRange].map { door.vertices[Int($0)].position }
      .filter { (0.16...0.37).contains($0.z) && (0.75...0.85).contains($0.y) }
    let first = try XCTUnwrap(points.first)
    let handle = (points.reduce(first, simd_min) + points.reduce(first, simd_max)) / 2
    XCTAssertLessThan(simd_distance(handle, DriverEntry.handle), 0.002)
    let body = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    // Right-hand contact vertex in the first frame of the tenth twelve-frame clip.
    let start = 16 + 12 * (9 * 12 * body.vertices.count + 311)
    XCTAssertLessThan(start + 6, data.count)
    guard start + 6 <= data.count else { return }
    let hand = data.withUnsafeBytes { bytes -> SIMD3<Float> in
      func axis(_ i: Int) -> Float {
        Float(bytes.loadUnaligned(fromByteOffset: start + i * 2, as: Int16.self)) / 1000
      }
      return [axis(0), axis(1), axis(2)]
    }
    let car = Pose(position: [3, 1], heading: -0.71)
    let entry = DriverEntry(car: car, outside: car.position - car.forward * 2.3, facing: 0, yaw: 1)
    for second: Float in [0.34, 0.39, 0.48, 0.56, 0.63] {
      let p = entry.frame((entry.approachTime + second) / entry.duration)
      XCTAssertEqual(p.reach, 1, accuracy: 0.0001)
      XCTAssertEqual(p.seat, 0)
      let actual =
        p.root
        + SIMD3(
          cos(p.turn) * hand.x + sin(p.turn) * hand.z, hand.y,
          -sin(p.turn) * hand.x + cos(p.turn) * hand.z)
      let offset = handle - DriverEntry.hinge
      let hardware =
        DriverEntry.hinge
        + SIMD3(
          cos(p.door) * offset.x + sin(p.door) * offset.z,
          offset.y, -sin(p.door) * offset.x + cos(p.door) * offset.z)
      XCTAssertLessThan(simd_distance(actual, hardware), 0.002)
      if second <= 0.34 { XCTAssertEqual(p.door, 0) }
      if second >= 0.56 { XCTAssertGreaterThan(p.door, 0.08) }
    }
    let finished = entry.frame(1)
    XCTAssertEqual(finished.seat, 1)
    XCTAssertEqual(finished.reach, 0)
    XCTAssertEqual(finished.door, 0, accuracy: 0.0001)
    XCTAssertLessThan(simd_distance(finished.root, DriverEntry.seat), 0.0001)
  }

  func testApproachStepAndUserPanDuringBoarding() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    let car = s.scene.car
    for offset: SIMD2<Float> in [[0, 2.34], [1.48, 0], [0, -2.34], [1.203, 0.472]] {
      let entry = DriverEntry(
        car: Pose(position: .zero, heading: 0), outside: offset,
        facing: 0.64, yaw: 1.15)
      var old = entry.frame(0)
      for i in 1...Int(ceil(entry.approachTime * 60)) {
        let next = entry.frame(Float(i) / (60 * entry.duration))
        XCTAssertLessThan(simd_distance(old.root, next.root), 0.035)
        let delta = next.turn - old.turn
        XCTAssertLessThan(abs(atan2(sin(delta), cos(delta))), 0.35)
        old = next
      }
    }
    let side = SIMD2(-car.forward.y, car.forward.x)
    s.scene.player.position = car.position + side * 1.48
    s.yaw = 1.25
    s.input.key(14, pressed: true)
    s.advance(1.0 / 60)
    XCTAssertNotNil(s.transfer?.entry)
    XCTAssertEqual(s.yaw, 1.25, accuracy: 0.001)
    s.look(dx: 0.25 / 0.0028, dy: 0)
    for _ in 0..<400 where s.transfer != nil { s.advance(1.0 / 60) }
    XCTAssertNil(s.transfer)
    XCTAssertTrue(s.scene.driving)
    let remaining = s.yaw - car.heading - 0.25
    XCTAssertEqual(atan2(sin(remaining), cos(remaining)), 0, accuracy: 0.002)
  }
}
