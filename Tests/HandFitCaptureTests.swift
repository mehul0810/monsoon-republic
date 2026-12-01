import AegisCore
import Foundation
@testable import MonsoonApplication
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

/// Optional offline diagnostic capture. Normal test runs do not write a manifest.
final class HandFitCaptureTests: XCTestCase {
  func testCaptureHandFitSamplesWhenRequested() throws {
    let path = ProcessInfo.processInfo.environment["HAND_FIT_MANIFEST"]
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let rig = try XCTUnwrap(QuarterFootContact.read(from: DistrictDecoration.quarterResource("kavya", extension: "feet"), vertices: mesh.vertices.count, hasSamples: true))
    let look = try XCTUnwrap(QuarterLookRig(data: Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "look"))))
    let city = try DistrictLayout.loadQuarter(), region = try DistrictLayout.loadRegion()
    var records: [[String: Any]] = []
    func xyz(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }
    func matrix(_ m: simd_float4x4) -> [Float] {
      (0..<4).flatMap { c in (0..<4).map { r in m[c][r] } }
    }
    func record(_ s: QuarterSession, _ name: String, _ tick: Int) {
      let p = s.scene.player.position, ground = QuarterSession.floor(at: p)
      var model = simd_float4x4(simd_quatf(angle: .pi - s.facing, axis: [0, 1, 0]))
      model.columns.3 = [p.x, ground, p.y, 1]
      let fit = rig.solve(s, model: model, floorHeight: ground).fit
      let pivot = look.pivots(s), gait = QuarterGaitSample(s)
      records.append(["case": name, "tick": tick, "position": [p.x, p.y],
        "cycle": gait.cycle, "breath": gait.breath, "pace": gait.pace,
        "stride": gait.stride, "crouch": gait.crouch,
        "motion": [s.upperBody.angles.x, s.upperBody.angles.y, s.upperBody.angles.z, s.upperBody.angles.w],
        "waist": xyz(pivot.waist), "neck": xyz(pivot.neck), "head": xyz(pivot.head),
        "headAngles": xyz(s.upperBody.headAngles + pivot.counterTilt), "neckRoll": s.upperBody.neckRoll,
        "ribYaw": s.upperBody.ribYaw,
        "enabled": fit.enabled.x,
        "fit": [matrix(fit.leftThigh), matrix(fit.leftShin), matrix(fit.leftShoe),
                matrix(fit.rightThigh), matrix(fit.rightShin), matrix(fit.rightShoe)]])
    }
    for pace in 0..<3 {
      for reverse in [false, true] {
        var s = QuarterSession(city)
        s.scene.player.position = [0, 34]; s.yaw = 0; s.facing = 0
        s.input.option = pace == 1; s.input.shift = pace == 2
        s.input.key(13, pressed: true)
        for _ in 0..<55 { s.advance(StreetSimulation.fixedStep) }
        s.input.key(13, pressed: false); s.input.key(reverse ? 1 : 2, pressed: true)
        for tick in 0..<45 {
          s.advance(StreetSimulation.fixedStep)
          if tick.isMultiple(of: 3) { record(s, "turn-\(pace)-\(reverse)", tick) }
        }
      }
    }
    for sign: Float in [-1, 1] {
      var s = QuarterSession(city)
      s.scene.player.position = [sign > 0 ? 7.25 : 8.05, 4.3]
      s.yaw = sign > 0 ? .pi / 2 : -.pi / 2; s.facing = s.yaw
      s.input.key(13, pressed: true)
      let initial = s.scene.player.position
      for tick in 0..<50 {
        s.advance(StreetSimulation.fixedStep)
        if tick.isMultiple(of: 2) { record(s, "curb-\(sign)", tick) }
      }
      XCTAssertGreaterThan(simd_distance(initial, s.scene.player.position), 0.35, "curb route must move")
    }
    let a = RegionalAtlas.road[19], b = RegionalAtlas.road[20]
    let dir = simd_normalize(SIMD2(b.x-a.x, b.z-a.z))
    for sign: Float in [-1, 1] {
      var s = QuarterSession(region)
      s.scene.player.position = SIMD2((a.x+b.x)/2, (a.z+b.z)/2)
      s.yaw = atan2(dir.x*sign, -dir.y*sign); s.facing = s.yaw
      s.input.key(13, pressed: true)
      let initial = s.scene.player.position
      for tick in 0..<50 {
        s.advance(StreetSimulation.fixedStep)
        if tick.isMultiple(of: 2) { record(s, "grade-\(sign)", tick) }
      }
      XCTAssertGreaterThan(simd_distance(initial, s.scene.player.position), 0.35, "regional route must move")
    }
    for sign: Float in [-1, 1] {
      var s = QuarterSession(city)
      s.scene.player.position = [-1, 34]; s.yaw = 0; s.facing = 0
      s.input.key(13, pressed: true)
      for _ in 0..<45 { s.advance(StreetSimulation.fixedStep) }
      s.look(dx: sign * 450, dy: 0)
      for tick in 0..<90 {
        if tick == 45 { s.look(dx: -sign * 900, dy: 0) }
        s.advance(StreetSimulation.fixedStep)
        if tick.isMultiple(of: 3) { record(s, "gaze-\(sign)", tick) }
      }
    }
    XCTAssertEqual(records.count, 250)
    XCTAssertGreaterThan(records.filter { ($0["enabled"] as? Float ?? 0) > 0 }.count, 60)
    for name in Set(records.compactMap { $0["case"] as? String }) {
      let selected = records.filter { ($0["case"] as? String) == name }
      XCTAssertGreaterThanOrEqual(selected.count, 15, name)
      XCTAssertTrue(selected.contains { ($0["enabled"] as? Float ?? 0) > 0 }, name)
    }
    // Include every 60 Hz tick of the three steady gaits in the close-up film,
    // including ticks between its displayed 30 fps frames.
    try QuarterMotionQA.handMotion(layout: region) { state, pace, tick in
      record(state, "steady-" + pace, tick)
    }
    XCTAssertEqual(records.count, 610)
    try QuarterMotionQA.replay(layout: city, route: .doorwayGreeting, glanceSample: { state, frame, _ in
      record(state, "doorway-greeting", frame * 2)
    }) { _, _ in }
    XCTAssertEqual(records.count, 710)
    if let path {
      let data = try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys])
      try data.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
    }
  }
}
