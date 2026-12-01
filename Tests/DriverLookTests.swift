import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class DriverLookTests: XCTestCase {
  private func advance(_ session: inout QuarterSession, _ steps: Int) {
    for _ in 0..<steps { session.advance(StreetSimulation.fixedStep) }
  }

  private func board(_ layout: StreetLayout) throws -> QuarterSession {
    var s = QuarterSession(layout)
    let car = s.scene.car
    s.scene.player.position = car.position + SIMD2(-car.forward.y, car.forward.x) * 1.48
    s.yaw = car.heading
    s.input.key(14, pressed: true)
    advance(&s, 1)
    XCTAssertTrue(s.transfer?.entering == true)
    s.input.key(14, pressed: false)
    for _ in 0..<400 where s.transfer != nil { advance(&s, 1) }
    XCTAssertNil(s.transfer)
    XCTAssertTrue(s.scene.driving)
    return s
  }

  private func faceDirection(_ s: QuarterSession) -> V3 {
    let body = s.upperBody
    let skull = QuarterSkullTransform(angles: body.angles,
      headAngles: V4(body.headAngles, body.neckRoll), neck: .zero, head: [0, 0.1, 0])
    return simd_quatf(vector: skull.rotation).act([0, 0, 1])
  }

  func testStoppedDriverLooksBothWaysAndReleasesTheGlanceDuringExit() throws {
    let parked = try board(DistrictLayout.loadQuarter())
    for direction: Float in [-1, 1] {
      var s = parked
      s.look(dx: direction * 1.10 / 0.0028, dy: direction * 0.32 / 0.0025)
      advance(&s, 5)
      let early = faceDirection(s)
      advance(&s, 60)
      let held = faceDirection(s)
      XCTAssertGreaterThan(-direction * held.x, 0.49)
      XCTAssertGreaterThan(-direction * held.y, 0.12)
      XCTAssertGreaterThan(abs(held.x), abs(early.x) + 0.2)
      XCTAssertEqual(s.scene.car.position, parked.scene.car.position)
      XCTAssertEqual(s.scene.car.heading, parked.scene.car.heading)
      XCTAssertEqual(s.scene.speed, 0)

      s.input.key(14, pressed: true)
      advance(&s, 1)
      XCTAssertEqual(s.transfer?.entering, false)
      XCTAssertLessThan(simd_distance(faceDirection(s), held), 0.01)
      advance(&s, 1)
      XCTAssertLessThan(simd_distance(faceDirection(s), held), 0.06)
      advance(&s, 30)
      XCTAssertLessThan(abs(faceDirection(s).x), 0.04)
      advance(&s, 22)
      XCTAssertNil(s.transfer)
      XCTAssertFalse(s.scene.driving)
      XCTAssertLessThan(abs(faceDirection(s).x), 0.01)
    }
  }

  func testDriverLooksIntoMovingBendWithChaseCameraCentered() throws {
    let parked = try board(DistrictLayout.loadQuarter())
    for direction: Float in [-1, 1] {
      var s = parked
      s.scene.car = Pose(position: [0, 35], heading: 0)
      s.yaw = 0
      let steerKey: UInt16 = direction < 0 ? 0 : 2
      s.input.key(steerKey, pressed: true)
      advance(&s, 30)
      XCTAssertEqual(faceDirection(s).x, 0, accuracy: 0.001)
      s.input.key(13, pressed: true)
      advance(&s, 48)
      let face = faceDirection(s)
      XCTAssertGreaterThan(direction * s.scene.car.heading, 0.06)
      XCTAssertEqual(s.yaw, s.scene.car.heading, accuracy: 0.001)
      XCTAssertGreaterThan(-direction * face.x, 0.045)
      print("Seated bend \(direction): face yaw \(atan2(face.x, face.z)) rad, speed \(s.scene.speed) m/s")
      s.input.key(steerKey, pressed: false)
      advance(&s, 85)
      XCTAssertLessThan(abs(faceDirection(s).x), 0.012)
    }
  }

  func testLookingOutTheSideWindowDoesNotChangeTheDrivenPath() throws {
    var road = try board(DistrictLayout.loadQuarter())
    road.scene.car = Pose(position: [0, 35], heading: 0)
    road.yaw = 0
    road.input.key(13, pressed: true)
    road.input.key(2, pressed: true)
    var window = road
    window.look(dx: -Float.pi / (2 * 0.0028), dy: -95)
    for _ in 0..<48 {
      advance(&road, 1)
      advance(&window, 1)
      XCTAssertEqual(window.scene.car.position, road.scene.car.position)
      XCTAssertEqual(window.scene.car.heading, road.scene.car.heading)
      XCTAssertEqual(window.steerAngle, road.steerAngle)
      XCTAssertEqual(window.scene.speed, road.scene.speed)
    }
    XCTAssertGreaterThan(faceDirection(window).x, 0.65)
    XCTAssertLessThan(faceDirection(road).x, -0.10)
  }
}
