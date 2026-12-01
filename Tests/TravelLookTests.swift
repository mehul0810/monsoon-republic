import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class TravelLookTests: XCTestCase {
  private func step(_ s: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { s.advance(StreetSimulation.fixedStep) }
  }

  // Model yaw and world heading have opposite signs in the player mesh.
  private func faceYawRelativeToRoot(_ s: QuarterSession) -> Float {
    let body = s.upperBody
    let skull = QuarterSkullTransform(angles: body.angles, headAngles: V4(body.headAngles, body.neckRoll),
                                      neck: .zero, head: [0, 0.1, 0])
    let forward = simd_quatf(vector: skull.rotation).act(V3(0, 0, 1))
    return -(atan2(forward.x, forward.z) + body.ribYaw)
  }

  private func start(_ layout: StreetLayout) -> QuarterSession {
    var s = QuarterSession(layout)
    s.scene.player.position = [-1, 34]
    s.yaw = 0
    s.facing = 0
    return s
  }

  func testMovingTurnsLeadWithTheFaceThenSettleAlongTheNewPath() throws {
    let layout = try DistrictLayout.loadQuarter()
    for pace in 0..<3 {
      for direction: Float in [-1, 1] {
        var s = start(layout)
        s.input.option = pace == 1
        s.input.shift = pace == 2
        s.input.key(13, pressed: true)
        step(&s, 45)
        let side: UInt16 = direction > 0 ? 2 : 0
        s.input.key(13, pressed: false)
        s.input.key(side, pressed: true)
        step(&s, 5)
        let lead = direction * faceYawRelativeToRoot(s)
        XCTAssertGreaterThan(lead, 0.08)
        step(&s, 62)
        let settled = faceYawRelativeToRoot(s)
        XCTAssertEqual(s.facing, direction * .pi / 2, accuracy: 0.01)
        XCTAssertLessThan(abs(settled), 0.015)
        XCTAssertEqual(s.yaw, 0)
        if direction > 0 { print("Travel gaze pace \(pace): lead \(lead) rad after five ticks, settled \(settled) rad") }
        s.input.key(side, pressed: false)
        step(&s, 55)
        XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.015)
      }
    }
  }

  func testMouseAndKeyboardCanLookAwayUntilTheNextDirectionRequest() throws {
    let layout = try DistrictLayout.loadQuarter()
    for keyboard in [false, true] {
      var s = start(layout)
      s.input.key(2, pressed: true)
      step(&s, 65)
      s.look(dx: 0, dy: 36)
      step(&s, 24)
      XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.015)
      XCTAssertGreaterThan(s.upperBody.headAngles.y, 0.025)
      if keyboard {
        s.input.key(7, pressed: true)
        step(&s, 5)
        s.input.key(7, pressed: false)
      } else { s.look(dx: 64, dy: 0) }
      step(&s, 60)
      XCTAssertLessThan(faceYawRelativeToRoot(s), -0.85)
      s.input.key(2, pressed: false)
      s.input.key(13, pressed: true)
      s.input.key(0, pressed: true)
      step(&s, 70)
      XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.02)
    }
  }

  func testLookingAlongTheCounterWhenTheRequestedDiagonalIsObstructed() throws {
    var s = start(try DistrictLayout.loadQuarter())
    let x = QuarterSession.serviceCounter.lower.x - 0.2801
    s.scene.player.position = [x, 6.5]
    s.input.key(2, pressed: true)
    step(&s, 45)
    XCTAssertEqual(s.scene.player.position.x, x, accuracy: 0.0001)
    XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.015)
    s.input.key(13, pressed: true)
    step(&s, 65)
    XCTAssertEqual(s.scene.player.position.x, x, accuracy: 0.0001)
    XCTAssertLessThan(s.scene.player.position.y, 5.7)
    XCTAssertLessThan(abs(s.facing), 0.01)
    XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.015)
  }

  func testReversalLooksIntoTheChosenTurnInTheQuarterAndAtKesar() throws {
    let sites = [(try DistrictLayout.loadQuarter(), SIMD2<Float>(-1, 34)),
                 (try DistrictLayout.loadRegion(), SIMD2<Float>(2140, -2090))]
    for (layout, site) in sites {
      var s = start(layout)
      s.scene.player.position = site
      s.yaw = 0.699877
      s.facing = s.yaw
      s.input.option = true
      s.input.key(13, pressed: true)
      step(&s, 40)
      XCTAssertGreaterThan(simd_distance(s.scene.player.position, site), 1.3)
      let heading = s.facing
      s.input.key(13, pressed: false)
      s.input.key(1, pressed: true)
      step(&s, 5)
      let rootTurn = atan2(sin(s.facing - heading), cos(s.facing - heading))
      XCTAssertGreaterThan(abs(rootTurn), 0.3)
      XCTAssertGreaterThan(copysign(1, rootTurn) * faceYawRelativeToRoot(s), 0.12)
      step(&s, 85)
      XCTAssertLessThan(cos(s.facing - heading), -0.99)
      XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.02)
    }
  }

  func testLastInputWinsWhenMouseAndKeysArriveBetweenTicks() throws {
    var s = start(try DistrictLayout.loadQuarter())
    s.input.key(2, pressed: true)
    s.look(dx: 32, dy: 0)
    step(&s, 70)
    XCTAssertLessThan(faceYawRelativeToRoot(s), -0.85)
    // These events all arrive before the next simulation tick.
    s.look(dx: 32, dy: 0)
    s.input.key(2, pressed: false)
    s.input.key(2, pressed: true)
    step(&s, 70)
    XCTAssertLessThan(abs(faceYawRelativeToRoot(s)), 0.02)
    s.focusLost()
    XCTAssertEqual(s.upperBody.headAngles, .zero)
    s.look(dx: -40, dy: 0)
    step(&s, 65)
    XCTAssertLessThan(faceYawRelativeToRoot(s), -0.85)
  }

  func testHoldingTheCameraTurnKeyKeepsLookingWhileMovementStarts() throws {
    var s = start(try DistrictLayout.loadQuarter())
    s.input.key(7, pressed: true)
    s.input.key(2, pressed: true)
    step(&s, 35)
    XCTAssertLessThan(faceYawRelativeToRoot(s), -0.7)
    s.input.key(7, pressed: false)
    step(&s, 50)
    XCTAssertLessThan(faceYawRelativeToRoot(s), -0.85)
  }
}
