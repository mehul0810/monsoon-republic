import AegisCore
import MonsoonAssets
@testable import MonsoonApplication
import MonsoonWorld
import XCTest
import simd

final class RegionalFootSupportTests: XCTestCase {
  func testRoadGradeSupportsSolesInBothDirections() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let rig = try XCTUnwrap(QuarterFootContact.read(
      from: DistrictDecoration.quarterResource("kavya", extension: "feet"),
      vertices: mesh.vertices.count, hasSamples: true))
    var session = QuarterSession(try DistrictLayout.loadRegion())
    let a = RegionalAtlas.road[19], b = RegionalAtlas.road[20]
    let direction = simd_normalize(SIMD2(b.x - a.x, b.z - a.z))
    let origin = SIMD2((a.x + b.x) / 2, (a.z + b.z) / 2)
    for sign: Float in [1, -1] {
      var before: Float = 0, after: Float = 0
      var fitted = 0
      session.facing = atan2(direction.x * sign, -direction.y * sign)
      session.stride = 0
      for step in -12...12 {
        session.scene.player.position = origin + direction * Float(step) * 0.5
        let point = session.scene.player.position
        let ground = QuarterSession.floor(at: point)
        var model = simd_float4x4(simd_quatf(angle: .pi - session.facing, axis: [0, 1, 0]))
        model.columns.3 = [point.x, ground, point.y, 1]
        let result = rig.solve(session, model: model, floorHeight: ground)
        XCTAssertGreaterThanOrEqual(result.hipOffset, -0.32)
        XCTAssertLessThanOrEqual(result.hipOffset, 0)
        if result.fit.enabled.x > 0 { fitted += 1 }
        for leg in 0..<2 {
          let base = rig.stance(leg, session)
          let shoe = leg == 0 ? result.fit.leftShoe : result.fit.rightShoe
          let ankle = shoe * SIMD4<Float>(base.ankle, 1)
          XCTAssertLessThan(simd_distance(SIMD3(ankle.x, ankle.y, ankle.z), base.ankle), 0.66)
          for local in [base.heel, base.toe] {
            let raw = model * SIMD4<Float>(local, 1)
            var adjusted = model * shoe * SIMD4<Float>(local, 1)
            adjusted.y += result.hipOffset
            before += abs(raw.y - QuarterSession.floor(at: [raw.x, raw.z]))
            after += abs(adjusted.y - QuarterSession.floor(at: [adjusted.x, adjusted.z]))
          }
        }
      }
      print("Regional grade sign=\(sign) fitted=\(fitted) raw=\(before) corrected=\(after)")
      XCTAssertGreaterThan(fitted, 20)
      XCTAssertGreaterThan(before, 0.2)
      XCTAssertLessThan(after, before * 0.8)
    }
  }

  func testBridgeEdgeNeverPullsRootTowardWater() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let rig = try XCTUnwrap(QuarterFootContact.read(
      from: DistrictDecoration.quarterResource("kavya", extension: "feet"),
      vertices: mesh.vertices.count, hasSamples: true))
    var session = QuarterSession(try DistrictLayout.loadRegion())
    let a = RegionalAtlas.road[14], b = RegionalAtlas.road[15]
    let dir = simd_normalize(SIMD2(b.x - a.x, b.z - a.z))
    let side = SIMD2(-dir.y, dir.x)
    var witnessedDrop = false
    for i in 0...100 {
      let center = simd_mix(SIMD2(a.x, a.z), SIMD2(b.x, b.z), SIMD2(repeating: Float(i) / 100))
      for sign: Float in [-1, 1] {
        let p = center + side * (sign * 5.49)
        let ground = QuarterSession.floor(at: p)
        let outside = QuarterSession.floor(at: p + side * (sign * 0.4))
        guard ground - outside > 1 else { continue }
        witnessedDrop = true
        session.scene.player.position = p
        session.facing = atan2(dir.x, -dir.y)
        var model = simd_float4x4(simd_quatf(angle: .pi - session.facing, axis: [0, 1, 0]))
        model.columns.3 = [p.x, ground, p.y, 1]
        let result = rig.solve(session, model: model, floorHeight: ground)
        XCTAssertGreaterThanOrEqual(result.hipOffset, -0.32)
        XCTAssertLessThanOrEqual(result.hipOffset, 0)
      }
    }
    XCTAssertTrue(witnessedDrop, "The test must exercise a real bridge-to-water height discontinuity")
  }
}
