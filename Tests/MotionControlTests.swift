import AegisCore
import AppKit
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class MotionControlTests: XCTestCase {
  private let sprintFlightFrames: Set<Int> = [29, 35]
  private let leadPoseCount = 12 * 12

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
    XCTAssertEqual(data.count, 16 + leadPoseCount * count * 12)
    guard data.count == 16 + leadPoseCount * count * 12 else { return }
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
      if sprintFlightFrames.contains(frame) {
        XCTAssertTrue((5...25).contains(h.lowerBound))
      } else {
        XCTAssertEqual(h.lowerBound, 0)
      }
      XCTAssertLessThan(h.upperBound, 1420)
    }
    for frame in 60..<72 {
      let h = heightRange(frame)
      XCTAssertGreaterThan(h.lowerBound + 560, 213)
      XCTAssertLessThan(h.upperBound + 560, 1480)
    }
  }
  func testLeadGaitsHaveCompactFootTracksKneeFlexionAndAnkleRoll() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + leadPoseCount * count * 12)
    guard data.count == 16 + leadPoseCount * count * 12 else { return }

    // Sample surface bands around the thigh, knee and shin in the original bind mesh.
    let legs = try [-1 as Float, 1].map { side in
      let bands = [0.68 as Float, 0.482, 0.235].map { height in
        mesh.vertices.indices.filter { i in
          let point = mesh.vertices[i].position
          return (0.06...0.252).contains(side * point.x) && abs(point.y - height) < 0.038
        }
      }
      let sole = mesh.vertices.indices.filter { i in
        let point = mesh.vertices[i].position
        return side * point.x > 0.025 && point.y < 0.04
      }
      XCTAssertTrue(bands.allSatisfy { !$0.isEmpty })
      let heel = sole.filter { mesh.vertices[$0].position.z < -0.07 }
      let toe = sole.filter { mesh.vertices[$0].position.z > 0.04 }
      return try XCTUnwrap(sole.isEmpty || heel.isEmpty || toe.isEmpty
        ? nil : (bands: bands, sole: sole, heel: heel, toe: toe))
    }

    data.withUnsafeBytes { bytes in
      func point(clip: Int, frame: Int, vertex: Int) -> SIMD3<Float> {
        let offset = 16 + 12 * ((clip * 12 + frame) * count + vertex)
        return SIMD3(
          Float(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)),
          Float(bytes.loadUnaligned(fromByteOffset: offset + 2, as: Int16.self)),
          Float(bytes.loadUnaligned(fromByteOffset: offset + 4, as: Int16.self))) / 1000
      }
      func center(_ indices: [Int], clip: Int, frame: Int) -> SIMD3<Float> {
        indices.reduce(.zero) { $0 + point(clip: clip, frame: frame, vertex: $1) } / Float(indices.count)
      }
      for (clip, requiredBend, requiredLift) in [(1, 0.70 as Float, 0.10 as Float), (10, 0.77, 0.19), (2, 0.86, 0.27), (4, 0.80, 0.06)] {
        var peakBends: [Float] = [0, 0]
        var lift: [Float] = [0, 0]
        var pitches: [[Float]] = [[], []]
        for frame in 0..<12 {
          let soles = legs.map { center($0.sole, clip: clip, frame: frame) }
          XCTAssertTrue((0.22...0.31).contains(soles[1].x - soles[0].x))
          if clip == 1 { XCTAssertLessThan(abs(soles[1].z - soles[0].z), 0.71) }
          for (side, leg) in legs.enumerated() {
            let points = leg.bands.map { center($0, clip: clip, frame: frame) }
            let upper = simd_normalize(points[1] - points[0])
            let lower = simd_normalize(points[2] - points[1])
            let bend = acos(max(-1, min(1, simd_dot(upper, lower))))
            peakBends[side] = max(peakBends[side], bend)
            lift[side] = max(lift[side], soles[side].y)
            let boot = center(leg.toe, clip: clip, frame: frame) - center(leg.heel, clip: clip, frame: frame)
            pitches[side].append(atan2(boot.y, boot.z))
          }
        }
        XCTAssertTrue(peakBends.allSatisfy { $0 > requiredBend }, "clip \(clip) bends \(peakBends)")
        XCTAssertTrue(lift.allSatisfy { $0 > requiredLift }, "clip \(clip) clearance \(lift)")
        for samples in pitches {
          XCTAssertGreaterThan((samples.max() ?? 0) - (samples.min() ?? 0), 0.26, "clip \(clip) ankle roll")
        }
      }
      for leg in legs {
        for clip in [3, 7, 11] {
          let floor = leg.sole.map { point(clip: clip, frame: 0, vertex: $0).y }.min()
          XCTAssertEqual(floor, 0, "both feet are planted in clip \(clip)")
        }
        let boot: (Int) -> SIMD3<Float> = { frame in
          center(leg.toe, clip: 8, frame: frame) - center(leg.heel, clip: 8, frame: frame)
        }
        let takeoff = boot(0)
        let preLanding = boot(11)
        XCTAssertGreaterThan(atan2(preLanding.y, preLanding.z) - atan2(takeoff.y, takeoff.z), 0.44)
      }
    }
  }
  func testPlayableRunSprintAndJumpLandingPhases() throws {
    let layout = try DistrictLayout.loadQuarter()
    for (option, shift, pace, distance) in [
      (false, false, 0 as Float, 1.5095 as Float),
      (true, false, 1, 3.0033),
      (true, true, 2, 4.3417)
    ] {
      var session = QuarterSession(layout)
      session.input.option = option
      session.input.shift = shift
      session.input.key(13, pressed: true)
      for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertEqual(session.gaitBlend, pace, accuracy: 0.001)
      XCTAssertEqual(simd_distance(layout.playerStart, session.scene.player.position), distance, accuracy: 0.001)
      session.focusLost()
      XCTAssertFalse(session.input.option)
    }
    var jumper = QuarterSession(layout)
    jumper.input.key(49, pressed: true)
    var air: [Float] = []
    var contact: [Float] = []
    for _ in 0..<75 {
      jumper.advance(StreetSimulation.fixedStep)
      if jumper.jumpHeight > 0 { air.append(jumper.legPosePhase) }
      else { contact.append(jumper.legPosePhase) }
    }
    XCTAssertLessThan(try XCTUnwrap(air.first), 0.1)
    XCTAssertGreaterThan(try XCTUnwrap(air.last), 0.9)
    XCTAssertLessThan(try XCTUnwrap(contact.min()), -0.85)
    XCTAssertEqual(contact.last, 0)
  }
  func testLandingCompressionDoesNotFollowKavyaIntoTheCar() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    let car = session.scene.car
    session.scene.player.position = car.position + SIMD2(-car.forward.y, car.forward.x) * 1.48
    session.input.key(49, pressed: true)
    for _ in 0..<60 where session.legPosePhase >= 0 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(session.legPosePhase, 0)
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(session.scene.driving)
    XCTAssertEqual(session.legPosePhase, 0)
    for _ in 0..<400 where session.transfer != nil { session.advance(StreetSimulation.fixedStep) }
    session.input.key(14, pressed: false)
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertFalse(session.scene.driving)
    XCTAssertEqual(session.legPosePhase, 0)
  }
  func testPourKeepsFabricAndSkinTogetherWithHandOnLever() throws {
    for name in ["kavya", "kavya-outfit"] {
      let mesh = try DistrictDecoration.authoredMesh(name)
      let data = try Data(contentsOf: DistrictDecoration.quarterResource(name, extension: "poses"))
      let count = mesh.vertices.count
      XCTAssertEqual(data.count, 16 + leadPoseCount * count * 12)
      guard data.count == 16 + leadPoseCount * count * 12 else { continue }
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
    let directions: [[UInt16]] = [[2], [2, 1], [1]]
    for keys in directions {
      var s = QuarterSession(layout)
      s.look(dx: -Float.pi / 2 / 0.0028, dy: 0)
      for k in keys { s.input.key(k, pressed: true) }
      for _ in 0..<60 { s.advance(1 / 60) }
      XCTAssertEqual(
        Double(simd_distance(s.scene.player.position, layout.playerStart)), 1.5095, accuracy: 0.001)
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
    hold(2, 500)
    XCTAssertTrue(layout.interiors[4]!.bounds.contains(s.scene.player.position, margin: -0.6))
    // Let the walker clear the pavement while Kavya is still inside the shop.
    for _ in 0..<240 { s.advance(1 / 60) }
    hold(13, 29)
    for _ in 0..<650 where s.scene.player.position.x > -0.98 { hold(0, 1) }
    XCTAssertEqual(s.scene.player.position.x, -0.98, accuracy: 0.04, "Return through the shop door at \(s.scene.player.position)")
    for _ in 0..<140 where s.scene.player.position.y > 4.4 { hold(13, 1) }
    guard case .enter = s.interaction else {
      return XCTFail("The return route must reach the driver's door from \(s.scene.player.position), got \(s.interaction)")
    }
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
  func testGaitSpeedTransitionsAccelerateBrakeAndSettleOnFlatGround() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    var previousSpeed: Float = 0
    func step() -> Float {
      let x = session.scene.player.position.x
      session.advance(1 / 60)
      let speed = (session.scene.player.position.x - x) * 60
      XCTAssertLessThanOrEqual(speed - previousSpeed, 0.251)
      XCTAssertLessThanOrEqual(previousSpeed - speed, 0.535)
      previousSpeed = speed
      return speed
    }
    session.input.key(13, pressed: true)
    XCTAssertEqual(step(), 0.25, accuracy: 0.001)
    for _ in 0..<44 { _ = step() }
    XCTAssertEqual(previousSpeed, 1.58, accuracy: 0.001)
    session.input.option = true
    for _ in 0..<44 { _ = step() }
    XCTAssertEqual(previousSpeed, 3.35, accuracy: 0.001)
    session.input.shift = true
    for _ in 0..<35 { _ = step() }
    XCTAssertEqual(previousSpeed, 5.2, accuracy: 0.001)
    session.input.key(13, pressed: false)
    let release = session.scene.player.position
    for _ in 0..<30 { _ = step() }
    let brakingDistance = simd_distance(release, session.scene.player.position)
    XCTAssertGreaterThan(brakingDistance, 0.36)
    XCTAssertLessThan(brakingDistance, 0.43)
    XCTAssertEqual(previousSpeed, 0)
    XCTAssertLessThan(session.stride, 0.02)
  }

  func testRunningTurnsAndReversalsChangeVelocityContinuously() throws {
    let layout = try DistrictLayout.loadQuarter()
    func runningSession() -> QuarterSession {
      var session = QuarterSession(layout)
      session.scene.player.position = [-1, 34]
      session.input.shift = true
      session.input.key(13, pressed: true)
      for _ in 0..<45 { session.advance(1 / 60) }
      return session
    }
    func step(_ session: inout QuarterSession) -> SIMD2<Float> {
      let start = session.scene.player.position
      session.advance(1 / 60)
      return (session.scene.player.position - start) * 60
    }

    var turn = runningSession()
    let forward = step(&turn)
    XCTAssertEqual(forward.x, 5.2, accuracy: 0.002)
    turn.input.key(13, pressed: false)
    turn.input.key(2, pressed: true)
    let firstTurn = step(&turn)
    XCTAssertGreaterThan(firstTurn.x, 4.7)
    XCTAssertGreaterThan(firstTurn.y, 0)
    XCTAssertLessThanOrEqual(simd_distance(firstTurn, forward), 0.535)
    var turned = firstTurn
    for _ in 0..<59 { turned = step(&turn) }
    XCTAssertEqual(turned.x, 0, accuracy: 0.002)
    XCTAssertEqual(turned.y, 5.2, accuracy: 0.002)

    var reverse = runningSession()
    let before = step(&reverse)
    reverse.input.key(13, pressed: false)
    reverse.input.key(1, pressed: true)
    let firstReverse = step(&reverse)
    XCTAssertGreaterThan(firstReverse.x, 4.6)
    XCTAssertLessThanOrEqual(simd_distance(firstReverse, before), 0.535)
    var reversed = firstReverse
    for _ in 0..<59 { reversed = step(&reverse) }
    XCTAssertEqual(reversed.x, -5.2, accuracy: 0.002)
    XCTAssertEqual(reversed.y, 0, accuracy: 0.002)
  }

  func testTurnTravelRelativeToFacing() throws {
    let layout = try DistrictLayout.loadQuarter()
    for reverse in [false, true] {
      var session = QuarterSession(layout)
      session.scene.player.position = [-1, 34]
      session.input.shift = true
      session.input.key(13, pressed: true)
      for _ in 0..<45 { session.advance(1 / 60) }
      session.input.key(13, pressed: false)
      session.input.key(reverse ? 1 : 2, pressed: true)
      var backwards: Float = 0
      var lateral: Float = 0
      for frame in 0..<30 {
        let before = session.scene.player.position
        let previousFacing = session.facing
        session.advance(1 / 60)
        if reverse && frame == 0 {
          XCTAssertGreaterThan(abs(session.facing - previousFacing), 0.12)
        }
        let delta = session.scene.player.position - before
        let facing = Pose(position: .zero, heading: session.facing).forward
        backwards += max(0, -simd_dot(delta, facing))
        lateral += abs(simd_dot(delta, SIMD2(-facing.y, facing.x)))
      }
      print("pivot travel reverse=\(reverse) | backward=\(backwards) m lateral=\(lateral) m")
      XCTAssertLessThan(backwards, 0.01)
      XCTAssertLessThan(lateral, reverse ? 0.42 : 0.03)
    }
  }

  func testBlockedInputDoesNotRotateAStationaryPlayer() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.scene.player.position = [14.55, 2.6]
    session.input.key(13, pressed: true)
    for _ in 0..<120 { session.advance(1 / 60) }
    session.focusLost()
    let blocked = session.scene.player.position
    session.facing = 0
    session.scene.player.heading = 0
    session.input.key(13, pressed: true)
    for _ in 0..<60 { session.advance(1 / 60) }
    XCTAssertEqual(session.scene.player.position, blocked)
    XCTAssertEqual(session.facing, 0)
  }

  func testTeaWaitsForBrakingBeforeAligningToTheTap() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.scene.player.position = [18.60, QuarterSession.servingStance.y]
    session.input.shift = true
    session.input.key(13, pressed: true)
    for _ in 0..<12 { session.advance(1 / 60) }
    session.input.key(13, pressed: false)
    session.input.key(3, pressed: true)
    XCTAssertFalse(session.canServeTea)
    let release = session.scene.player.position.x
    session.advance(1 / 60)
    XCTAssertGreaterThan(session.scene.player.position.x - release, 0.025)
    XCTAssertEqual(session.teaReach, 0)
    XCTAssertFalse(session.dispensing)
    for _ in 0..<120 where !session.dispensing { session.advance(1 / 60) }
    XCTAssertTrue(session.dispensing)
    XCTAssertEqual(session.scene.player.position.x, QuarterSession.servingStance.x, accuracy: 0.012)
  }
  func testLookSprintCrouchClearanceAndFocus() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.look(dx: 0, dy: 3000)
    XCTAssertEqual(s.pitch, 1.07)
    s.input.shift = true
    s.input.key(13, pressed: true)
    for _ in 0..<60 { s.advance(1 / 60) }
    XCTAssertEqual(s.scene.player.position.x, 3.3417, accuracy: 0.002)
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
    XCTAssertEqual(data.count, 16 + count * 12 * leadPoseCount)
    guard data.count == 16 + count * 12 * leadPoseCount else { return }
    func position(_ clip: Int, _ frame: Int, _ v: Int, _ axis: Int) -> Int {
      let offset = 16 + ((clip * 12 + frame) * count + v) * 12 + axis * 2
      return Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Int16.self) })
    }
    for clip in 0..<6 {
      for frame in 0..<12 {
        let ys = (0..<count).map { position(clip, frame, $0, 1) }
        if clip < 5 {
          let floor = try XCTUnwrap(ys.min())
          if sprintFlightFrames.contains(clip * 12 + frame) {
            XCTAssertTrue((5...25).contains(floor))
          } else {
            XCTAssertEqual(floor, 0)
          }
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
