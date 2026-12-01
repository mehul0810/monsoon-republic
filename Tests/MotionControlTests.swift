import AegisCore
import AppKit
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class MotionControlTests: XCTestCase {
  func testTeaRequiresAStationaryReachAndResets() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.input.key(3, pressed: true)
    for _ in 0..<120 { s.advance(1 / 60) }
    XCTAssertEqual(s.teaFill, 0)
    s.scene.player.position = QuarterSession.servingStance
    s.input.key(8, pressed: true)
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertEqual(s.teaFill, 0)
    s.input.key(8, pressed: false)
    for _ in 0..<65 { s.advance(1 / 60) }
    XCTAssertGreaterThan(s.teaFill, 0)
    XCTAssertLessThan(s.teaFill, 1)
    s.focusLost()
    let partial = s.teaFill
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertEqual(s.teaFill, partial)
    XCTAssertFalse(s.dispensing)
    s.input.key(3, pressed: true)
    for _ in 0..<150 { s.advance(1 / 60) }
    XCTAssertEqual(s.teaFill, 1)
    s.input.key(5, pressed: true)
    XCTAssertTrue(s.observingTea)
    s.input.key(5, pressed: false)
    XCTAssertFalse(s.observingTea)
    s.input.key(15, pressed: true)
    s.advance(1 / 60)
    XCTAssertEqual(s.teaFill, 0)
    XCTAssertFalse(s.observingTea)
  }
  func testBrakingHoldsZeroAndSteeringPivotsAboutRearAxle() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.scene.driving = true
    s.input.key(13, pressed: true)
    for _ in 0..<50 { s.advance(1 / 60) }
    s.input.key(2, pressed: true)
    let before = s.scene.car
    s.advance(1 / 60)
    let moved = s.scene.car
    let oldRear = before.position - before.forward * QuarterSession.axle / 2
    let newRear = moved.position - moved.forward * QuarterSession.axle / 2
    XCTAssertGreaterThan(moved.heading, before.heading)
    XCTAssertGreaterThan(moved.position.x - before.position.x, newRear.x - oldRear.x)
    s.input.key(13, pressed: false)
    s.input.key(2, pressed: false)
    s.input.key(1, pressed: true)
    for _ in 0..<90 where s.scene.speed > 0 {
      s.advance(1 / 60)
      XCTAssertTrue(s.brakeLights)
    }
    XCTAssertEqual(s.scene.speed, 0)
    for _ in 0..<12 {
      s.advance(1 / 60)
      XCTAssertEqual(s.scene.speed, 0)
    }
    for _ in 0..<60 { s.advance(1 / 60) }
    XCTAssertLessThan(s.scene.speed, -0.5)
    XCTAssertFalse(s.brakeLights)
  }
  func testWalkFramingAndShopClearance() throws {
    let layout = try DistrictLayout.loadQuarter()
    let occluders = try DistrictDecoration.roomAwningCameraOccluders(
      for: DistrictDecoration.roomAwning())
    var samples = [String: Float]()
    try QuarterMotionQA.replay(layout: layout) { s, label in
      guard let label else { return }
      let v = QuarterViewpoint.follow(s, occluders: occluders)
      XCTAssertTrue(v.eye.x.isFinite && v.eye.y.isFinite && v.eye.z.isFinite)
      XCTAssertFalse(
        layout.pedestrianObstacles.contains(where: { $0.contains([v.eye.x, v.eye.z]) }), label)
      if label == "idle" || label == "idle-wide" {
        let axis = simd_normalize(v.target - v.eye)
        let right = simd_normalize(simd_cross(axis, V3(0, 1, 0)))
        let up = simd_cross(right, axis)
        let p = s.scene.player.position
        func screenY(_ h: Float) -> Float {
          let d = V3(p.x, QuarterSession.floor(at: p) + h, p.y) - v.eye
          return simd_dot(d, up) / (2 * tan(0.50) * simd_dot(d, axis))
        }
        samples[label] = screenY(1.659) - screenY(0)
      }
      if label == "seated" {
        var wide = s
        wide.shoulderView = false
        XCTAssertEqual(QuarterViewpoint.follow(wide, occluders: occluders).eye, v.eye)
      }
    }
    XCTAssertTrue((0.50...0.56).contains(try XCTUnwrap(samples["idle"])))
    XCTAssertTrue((0.39...0.46).contains(try XCTUnwrap(samples["idle-wide"])))
  }

  func testOutfitMotionAndSeatedEnvelope() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-outfit")
    let data = try Data(
      contentsOf: DistrictDecoration.quarterResource("kavya-outfit", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(mesh.materials.count, 7)
    XCTAssertEqual(data.count, 16 + 120 * count * 12)
    guard data.count == 16 + 120 * count * 12 else { return }
    func heightRange(_ frame: Int) -> ClosedRange<Int> {
      let heights = (0..<count).map { i in
        Int(
          data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: 16 + 12 * (frame * count + i) + 2, as: Int16.self)
          })
      }
      return heights.min()!...heights.max()!
    }
    for frame in 0..<60 {
      let h = heightRange(frame)
      XCTAssertEqual(h.lowerBound, 0)
      XCTAssertLessThan(h.upperBound, 1420)
    }
    for frame in 60..<72 {
      let h = heightRange(frame)
      XCTAssertGreaterThan(h.lowerBound + 560, 213)
      XCTAssertLessThan(h.upperBound + 560, 1480)
    }
  }
  func testPourKeepsFabricAndSkinTogetherWithHandOnLever() throws {
    for name in ["kavya", "kavya-outfit"] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      let data = try Data(contentsOf: DistrictDecoration.quarterResource(name, extension: "poses"))
      let count = mesh.vertices.count
      XCTAssertEqual(data.count, 16 + 120 * count * 12)
      guard data.count == 16 + 120 * count * 12 else { continue }
      let pose = data.withUnsafeBytes { bytes in
        (0..<count).map { i -> SIMD3<Float> in
          let start = 16 + (72 * count + i) * 12
          func axis(_ j: Int) -> Float {
            Float(bytes.loadUnaligned(fromByteOffset: start + j * 2, as: Int16.self)) / 1000
          }
          return SIMD3(axis(0), axis(1), axis(2))
        }
      }
      // A misbound hip vertex previously stretched over half a metre when the arm lifted.
      var extensionMax: Float = 0
      for index in stride(from: 0, to: mesh.indices.count, by: 3) {
        for corner in 0..<3 {
          let a = Int(mesh.indices[index + corner])
          let b = Int(mesh.indices[index + (corner + 1) % 3])
          let bind = simd_distance(mesh.vertices[a].position, mesh.vertices[b].position)
          extensionMax = max(extensionMax, simd_distance(pose[a], pose[b]) - bind)
        }
      }
      XCTAssertLessThan(extensionMax, 0.055, name)
      if name == "kavya" {
        let stance = QuarterSession.servingStance
        let handle = SIMD3(QuarterSession.tap.x + 0.005, 1.285, QuarterSession.tap.y)
        let gap = mesh.vertices.indices.compactMap { i -> Float? in
          let v = mesh.vertices[i].position
          guard v.x < -0.14, (0.70...0.95).contains(v.y) else { return nil }
          let p = pose[i]
          return simd_distance(
            SIMD3(
              stance.x + p.z, QuarterSession.floor(at: stance) + p.y,
              stance.y - p.x), handle)
        }.min()
        XCTAssertLessThan(try XCTUnwrap(gap), 0.015)
      }
    }
  }
  func testBundledWheelsFitThePaintedArches() throws {
    let shell = try DistrictDecoration.authoredMesh("quarter-hatch")
    let wheel = try DistrictDecoration.authoredMesh("quarter-wheel")
    let radius = try XCTUnwrap(wheel.vertices.map { hypot($0.position.y, $0.position.z) }.max())
    XCTAssertEqual(radius, QuarterSession.tire, accuracy: 0.0001)
    let paint = try XCTUnwrap(shell.submeshes.first { $0.material.rawValue == 0 })
    let triangles = Array(shell.indices[paint.indexRange])
    func edgeDistance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
      let edge = b - a
      let t = max(0, min(1, -simd_dot(a, edge) / max(1e-12, simd_length_squared(edge))))
      return simd_length(a + t * edge)
    }
    func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
    for side: Float in [-1, 1] {
      for axle in [-QuarterSession.axle / 2, QuarterSession.axle / 2] {
        var clearance = Float.infinity
        for i in stride(from: 0, to: triangles.count, by: 3) {
          let pts = triangles[i...i + 2].map { shell.vertices[Int($0)].position }
          guard pts.contains(where: { side * $0.x > 0.70 }) else { continue }
          let p = pts.map { SIMD2($0.y - radius, $0.z - axle) }
          let winding = (0..<3).map { cross(p[$0], p[($0 + 1) % 3]) }
          if winding.allSatisfy({ $0 > 0 }) || winding.allSatisfy({ $0 < 0 }) {
            XCTFail("Paint crosses the tire axis")
            return
          }
          for j in 0..<3 { clearance = min(clearance, edgeDistance(p[j], p[(j + 1) % 3]) - radius) }
        }
        XCTAssertGreaterThan(clearance, 0.015)
        XCTAssertLessThan(clearance, 0.065)
      }
    }
  }
  func testKavyaBlinksBrieflyAndFullyReopensBetweenBlinks() {
    var previouslyClosed = false, durations: [Int] = []
    var peaks: [Float] = []
    for frame in 0..<780 {
      let time = Float(frame) / 60
      let amount = QuarterExpression.eyelid(at: time)
      XCTAssertTrue((0...1).contains(amount))
      XCTAssertEqual(amount, QuarterExpression.eyelid(at: time + 13), accuracy: 0.0001)
      if amount > 0 {
        if !previouslyClosed { durations.append(0); peaks.append(0) }
        durations[durations.count - 1] += 1
        peaks[peaks.count - 1] = max(peaks.last!, amount)
      }
      previouslyClosed = amount > 0
    }
    XCTAssertEqual(durations.count, 3)
    XCTAssertTrue(durations.allSatisfy { (11...13).contains($0) })
    XCTAssertTrue(peaks.allSatisfy { $0 > 0.97 })
  }

  func testPlayableCaptureUsesCompleteLoop() throws {
    var named = Set<String>()
    try QuarterMotionQA.replay(layout: DistrictLayout.loadQuarter()) { _, name in
      if let name { XCTAssertTrue(named.insert(name).inserted) }
    }
    XCTAssertTrue(
      named.isSuperset(of: [
        "idle-front", "face-blink", "face-reopened", "sprint", "crouch-walk", "enter", "seated", "drive", "turn", "on-foot-again",
        "restart", "counter-approach", "counter-study", "pour", "chai-ready",
      ]))
  }
  func testLegacySteerAndNewStrafe() throws {
    let layout = try DistrictLayout.loadQuarter()
    var legacy = StreetSimulation(layout: layout)
    for _ in 0..<30 {
      legacy.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(steer: 1))
    }
    XCTAssertEqual(legacy.snapshot.player.position, layout.playerStart)
    XCTAssertGreaterThan(legacy.snapshot.player.heading, 1)
    for (keys, length) in [([UInt16(2)], 2.25), ([2, 1], 2.25), ([1], 2.25)] {
      var s = QuarterSession(layout)
      s.look(dx: -Float.pi / 2 / 0.0028, dy: 0)
      for k in keys { s.input.key(k, pressed: true) }
      for _ in 0..<60 { s.advance(1 / 60) }
      XCTAssertEqual(
        Double(simd_distance(s.scene.player.position, layout.playerStart)), length, accuracy: 0.001)
    }
  }
  func testQuarterWalkDriveStopExitRestart() throws {
    let layout = try DistrictLayout.loadQuarter()
    var s = QuarterSession(layout)
    s.look(dx: -Float.pi / 2 / 0.0028, dy: 0)
    func hold(_ k: UInt16, _ count: Int) {
      s.input.key(k, pressed: true)
      for _ in 0..<count { s.advance(1 / 60) }
      s.input.key(k, pressed: false)
    }
    hold(14, 1)
    XCTAssertFalse(s.scene.driving)
    hold(2, 345)
    XCTAssertTrue(layout.interiors[4]!.bounds.contains(s.scene.player.position, margin: -0.6))
    hold(0, 345)
    hold(13, 70)
    hold(14, 1)
    XCTAssertTrue(s.scene.driving)
    for _ in 0..<300 where s.transfer != nil { s.advance(1 / 60) }
    hold(13, 315)
    XCTAssertTrue(s.scene.goalReached)
    hold(14, 1)
    XCTAssertTrue(s.scene.driving)
    for _ in 0..<600 where s.scene.speed != 0 { s.advance(1 / 60) }
    XCTAssertEqual(s.scene.speed, 0)
    hold(14, 1)
    XCTAssertFalse(s.scene.driving)
    for _ in 0..<52 { s.advance(1 / 60) }
    hold(14, 1)
    XCTAssertTrue(s.scene.driving)
    for _ in 0..<300 where s.transfer != nil { s.advance(1 / 60) }
    hold(1, 120)
    XCTAssertLessThan(s.scene.speed, 0)
    s.input.key(2, pressed: true)
    hold(1, 30)
    XCTAssertLessThan(s.scene.car.heading, 0)
    hold(15, 1)
    XCTAssertFalse(s.scene.driving)
    XCTAssertEqual(s.scene.player.position, layout.playerStart)
    s.advance(1 / 60)
    XCTAssertEqual(s.scene.player.position, layout.playerStart)
  }
  func testLookSprintCrouchClearanceAndFocus() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.look(dx: 0, dy: 3000)
    XCTAssertEqual(s.pitch, 1.07)
    s.input.shift = true
    s.input.key(13, pressed: true)
    for _ in 0..<60 { s.advance(1 / 60) }
    XCTAssertEqual(s.scene.player.position.x, 4.5, accuracy: 0.002)
    s.focusLost()
    let pos = s.scene.player.position
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertEqual(s.scene.player.position, pos)
    s.scene.player.position = [14.55, 2.6]
    s.input.key(13, pressed: true)
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertLessThan(s.scene.player.position.x, 15)
    s.input.control = true
    for _ in 0..<60 { s.advance(1 / 60) }
    s.input.control = false
    s.input.key(13, pressed: false)
    for _ in 0..<30 { s.advance(1 / 60) }
    XCTAssertEqual(s.crouch, 1)
  }
  func testNativeEventsSuppressHeldKeysAcrossTransferAndFocus() throws {
    func event(
      _ type: NSEvent.EventType, _ code: UInt16,
      _ flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false
    ) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: flags,
          timestamp: 0, windowNumber: 0, context: nil, characters: "",
          charactersIgnoringModifiers: "",
          isARepeat: repeatKey, keyCode: code))
    }
    var input = QuarterInput()
    input.receive(try event(.keyDown, 13))
    input.receive(try event(.keyDown, 2))
    XCTAssertEqual(input.axes, [1, 1])
    input.receive(try event(.flagsChanged, 56, [.shift, .control]))
    XCTAssertTrue(input.shift && input.crouch)
    input.clear()
    input.receive(try event(.keyDown, 13, repeatKey: true))
    XCTAssertEqual(input.axes, .zero)
    input.receive(try event(.keyUp, 13))
    input.receive(try event(.keyDown, 13))
    XCTAssertEqual(input.axes, [0, 1])
    input.loseFocus()
    input.receive(try event(.keyDown, 2, repeatKey: true))
    XCTAssertEqual(input.axes, .zero)
    input.receive(try event(.keyDown, 14))
    XCTAssertTrue(input.interact)
    input.interact = false
    input.receive(try event(.keyDown, 14, repeatKey: true))
    XCTAssertFalse(input.interact)
  }
  func testBrakeToZeroBeforeReversingAndCoastToRest() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.scene.driving = true
    session.input.key(13, pressed: true)
    for _ in 0..<30 { session.advance(1 / 60) }
    XCTAssertGreaterThan(session.scene.speed, 2)
    session.input.key(13, pressed: false)
    session.input.key(1, pressed: true)
    var sawZero = false
    for _ in 0..<40 {
      session.advance(1 / 60)
      if session.scene.speed == 0 { sawZero = true }
      if session.scene.speed < 0 { XCTAssertTrue(sawZero) }
    }
    XCTAssertLessThan(session.scene.speed, 0)
    session.input.key(1, pressed: false)
    for _ in 0..<60 { session.advance(1 / 60) }
    let car = session.scene.car.position
    XCTAssertEqual(session.scene.speed, 0)
    session.advance(1 / 60)
    XCTAssertEqual(car, session.scene.car.position)
  }

  func testBakedKavyaGroundAndCabinEnvelopes() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(data.prefix(4), Data("KVP1".utf8))
    XCTAssertEqual(data.count, 16 + count * 12 * 120)
    guard data.count == 16 + count * 12 * 120 else { return }
    func position(_ clip: Int, _ frame: Int, _ v: Int, _ axis: Int) -> Int {
      let offset = 16 + ((clip * 12 + frame) * count + v) * 12 + axis * 2
      return Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Int16.self) })
    }
    for clip in 0..<6 {
      for frame in 0..<12 {
        let ys = (0..<count).map { position(clip, frame, $0, 1) }
        if clip < 5 {
          XCTAssertEqual(ys.min(), 0)
          XCTAssertGreaterThan(ys.max()!, 1300)
          if clip == 3 { XCTAssertLessThan(ys.max()!, 1380) }
        } else {
          XCTAssertGreaterThan(ys.min()! + 560, 213)
          XCTAssertLessThan(ys.max()! + 560, 1480)
        }
      }
    }
    for clip in [1, 2, 4] {
      let swing = (0..<count).map { abs(position(clip, 3, $0, 2) - position(clip, 9, $0, 2)) }.max()
      XCTAssertGreaterThan(try XCTUnwrap(swing), 175)
    }
  }
}
