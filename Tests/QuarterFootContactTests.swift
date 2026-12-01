import AegisCore
import Foundation
@testable import MonsoonApplication
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

final class QuarterFootContactTests: XCTestCase {
  func testDirectionChangesReduceWorldSpaceSupportFootTravel() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let url = try DistrictDecoration.quarterResource("kavya", extension: "feet")
    let rig = try XCTUnwrap(QuarterFootContact.read(from: url, vertices: mesh.vertices.count, hasSamples: true))
    let layout = try DistrictLayout.loadQuarter()
    struct Sole {
      let heel, toe, fittedHeel, fittedToe: V3
      let phase, support: Float
    }
    func soles(_ session: QuarterSession) -> [Sole] {
      let p = session.scene.player.position
      let floor = QuarterSession.floor(at: p)
      var model = simd_float4x4(simd_quatf(angle: .pi - session.facing, axis: [0, 1, 0]))
      model.columns.3 = [p.x, floor, p.y, 1]
      let fit = rig.solve(session, model: model, floorHeight: floor)
      XCTAssertEqual(fit.hipOffset, 0)
      let gait = QuarterGaitSample(session)
      return (0..<2).map { leg in
        let base = rig.stance(leg, session)
        let shoe = leg == 0 ? fit.fit.leftShoe : fit.fit.rightShoe
        let shin = leg == 0 ? fit.fit.leftShin : fit.fit.rightShin
        let thigh = leg == 0 ? fit.fit.leftThigh : fit.fit.rightThigh
        func xyz(_ p: V4) -> V3 { V3(p.x, p.y, p.z) }
        let knee = xyz(thigh * V4(base.knee, 1))
        let ankle = xyz(shoe * V4(base.ankle, 1))
        XCTAssertEqual(simd_distance(knee, base.hip), simd_distance(base.knee, base.hip), accuracy: 0.0001)
        XCTAssertEqual(simd_distance(knee, ankle), simd_distance(base.knee, base.ankle), accuracy: 0.0001)
        XCTAssertLessThan(simd_distance(ankle, xyz(shin * V4(base.ankle, 1))), 0.0001)
        XCTAssertGreaterThan(ankle.x * (base.ankle.x < 0 ? -1 : 1), 0.043)
        return Sole(heel: xyz(model * V4(base.heel, 1)), toe: xyz(model * V4(base.toe, 1)),
                    fittedHeel: xyz(model * shoe * V4(base.heel, 1)),
                    fittedToe: xyz(model * shoe * V4(base.toe, 1)),
                    phase: gait.phase(of: leg), support: gait.support)
      }
    }
    for pace in ["walk", "run", "sprint", "crouch"] {
      for reverse in [false, true] {
        var authored: Float = 0, corrected: Float = 0, count = 0
        for warmup in [43, 51, 62, 70] {
          var session = QuarterSession(layout)
          session.scene.player.position = [0, 34]
          session.yaw = 0
          session.facing = 0
          session.input.option = pace == "run"
          session.input.shift = pace == "sprint"
          session.input.control = pace == "crouch"
          session.input.key(13, pressed: true)
          for _ in 0..<warmup { session.advance(StreetSimulation.fixedStep) }
          var previous = soles(session)
          session.input.key(13, pressed: false)
          session.input.key(reverse ? 1 : (warmup.isMultiple(of: 2) ? 0 : 2), pressed: true)
          for _ in 0..<32 {
            session.advance(StreetSimulation.fixedStep)
            let current = soles(session)
            for (a, b) in zip(previous, current) where a.phase <= a.support && b.phase <= b.support && b.phase >= a.phase {
              let heel = a.phase < a.support * 0.4
              authored += simd_distance(heel ? a.heel : a.toe, heel ? b.heel : b.toe)
              corrected += simd_distance(heel ? a.fittedHeel : a.fittedToe, heel ? b.fittedHeel : b.fittedToe)
              count += 1
            }
            previous = current
          }
          session.focusLost()
          XCTAssertNil(session.leftPlant)
          XCTAssertNil(session.rightPlant)
        }
        print("turn ground travel | \(pace) reverse=\(reverse) | \(count) intervals | raw=\(authored) fitted=\(corrected) metres")
        XCTAssertGreaterThan(count, 55)
        XCTAssertLessThan(corrected, authored * 0.90, "\(pace) reverse=\(reverse)")
      }
    }
  }

  func testPlantedHeelAndToeTravelMatchesGroundSpeed() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let url = try DistrictDecoration.quarterResource("kavya", extension: "feet")
    let rig = try XCTUnwrap(QuarterFootContact.read(from: url, vertices: mesh.vertices.count, hasSamples: true))
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.stride = 1
    let gaits: [(name: String, pace: Float, travel: Float, support: Float, offset: Float)] = [
      ("walk", 0, 1.22, 0.62, 0), ("run", 1, 2.06, 0.45, 0.055), ("sprint", 2, 2.60, 0.37, 0),
    ]
    for gait in gaits {
      session.gaitBlend = gait.pace
      for leg in 0..<2 {
        for frame in 0..<12 {
          let cycle = Float(frame) / 12
          let phase = (cycle + gait.offset + Float(leg) * 0.5).truncatingRemainder(dividingBy: 1)
          guard phase + 1 / 12 <= gait.support else { continue }
          session.gait = cycle * 2 * .pi
          let from = rig.stance(leg, session)
          session.gait = (cycle + 1 / 12) * 2 * .pi
          let to = rig.stance(leg, session)
          let rollOnHeel = phase < gait.support * 0.40
          let footTravel = rollOnHeel ? to.heel.z - from.heel.z : to.toe.z - from.toe.z
          XCTAssertEqual(footTravel + gait.travel / 12, 0, accuracy: 0.002, "\(gait.name), foot \(leg), phase \(frame)")
        }
      }
    }
  }

  func testCurbCorrectionsReduceSolePenetrationAndPreserveFlatGround() throws {
    let gaits: [(String, Float)] = [("walk", 0), ("run", 1), ("sprint", 2)]
    for (name, pace) in gaits {
      try checkCurbCorrections(pace: pace, name: name)
    }
  }

  private func checkCurbCorrections(pace: Float, name: String) throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let url = try DistrictDecoration.quarterResource("kavya", extension: "feet")
    let rig = try XCTUnwrap(QuarterFootContact(
      data: Data(contentsOf: url), vertices: mesh.vertices.count, hasSamples: true))
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.stride = 1
    session.gaitBlend = pace
    func model(_ height: Float) -> simd_float4x4 {
      var result = simd_float4x4(simd_quatf(angle: .pi - session.facing, axis: [0, 1, 0]))
      let p = session.scene.player.position
      result.columns.3 = [p.x, height, p.y, 1]
      return result
    }
    func penetration(_ point: V3, model: simd_float4x4) -> Float {
      let world = model * V4(point, 1)
      return max(0, QuarterSession.floor(at: [world.x, world.z]) - world.y)
    }
    var before: Float = 0, after: Float = 0
    var corrected = 0
    for facing in [Float.pi / 2, -.pi / 2] {
      session.facing = facing
      for x: Float in [7.48, 7.60, 7.74, 7.83, 9.17, 9.36, 9.50] {
        session.scene.player.position = [x, 4.3]
        let ground = QuarterSession.floor(at: session.scene.player.position)
        for cycle in 0..<12 {
          session.gait = Float(cycle) * 2 * .pi / 12
          let reference = model(ground)
          let result = rig.solve(session, model: reference, floorHeight: ground)
          let adjusted = model(ground + result.hipOffset)
          if result.fit.enabled.x > 0 { corrected += 1 }
          for leg in 0..<2 {
            let stance = rig.stance(leg, session)
            let shoe = leg == 0 ? result.fit.leftShoe : result.fit.rightShoe
            let thigh = leg == 0 ? result.fit.leftThigh : result.fit.rightThigh
            let fitKnee = thigh * V4(stance.knee, 1)
            let fitAnkle = shoe * V4(stance.ankle, 1)
            let reach = simd_normalize(V3(fitAnkle.x, fitAnkle.y, fitAnkle.z) - stance.hip)
            let forward = V3(0, 0, 1) - reach * reach.z
            let knee = V3(fitKnee.x, fitKnee.y, fitKnee.z) - stance.hip
            XCTAssertGreaterThanOrEqual(simd_dot(knee, forward), -0.002, "\(name) knee at \(x), phase \(cycle)")
            for sole in [stance.heel, stance.toe] {
              let fit = shoe * V4(sole, 1)
              before += penetration(sole, model: reference)
              after += penetration(V3(fit.x, fit.y, fit.z), model: adjusted)
            }
          }
        }
      }
    }
    XCTAssertGreaterThan(corrected, 120, name)
    XCTAssertGreaterThan(before, 3, name)
    XCTAssertLessThan(after, before * 0.25, name)
    session.scene.player.position = [4, 4.3]
    let ground = QuarterSession.floor(at: session.scene.player.position)
    XCTAssertEqual(rig.solve(session, model: model(ground), floorHeight: ground).fit.enabled, .zero, name)
    session.scene.player.position = [7.65, 4.3]
    let curb = QuarterSession.floor(at: session.scene.player.position)
    session.jumpHeight = 0.15
    XCTAssertEqual(rig.solve(session, model: model(curb), floorHeight: curb).fit.enabled, .zero, name)
  }

  func testRejectsTruncationAndOverweightVertices() throws {
    let url = try DistrictDecoration.quarterResource("kavya-outfit", extension: "feet")
    let mesh = try DistrictDecoration.authoredMesh("kavya-outfit")
    var data = try Data(contentsOf: url)
    XCTAssertNotNil(QuarterFootContact(data: data, vertices: mesh.vertices.count, hasSamples: false))
    XCTAssertNil(QuarterFootContact(data: data.dropLast(), vertices: mesh.vertices.count, hasSamples: false))
    data[16] = 255
    data[17] = 128
    XCTAssertNil(QuarterFootContact(data: data, vertices: mesh.vertices.count, hasSamples: false))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let oversized = directory.appendingPathComponent("oversized.feet")
    try Data(count: 16 + mesh.vertices.count * 8 + 1).write(to: oversized)
    XCTAssertNil(try QuarterFootContact.read(from: oversized, vertices: mesh.vertices.count, hasSamples: false))
  }
}
