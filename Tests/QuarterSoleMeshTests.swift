import AegisCore
import Foundation
@testable import MonsoonApplication
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

final class QuarterSoleMeshTests: XCTestCase {
  func testTurningSupportFootMeshTravel() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let count = mesh.vertices.count
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    XCTAssertEqual(data.count, 16 + 12 * 12 * count * 12)
    let rig = try XCTUnwrap(QuarterFootContact.read(from: DistrictDecoration.quarterResource("kavya", extension: "feet"), vertices: count, hasSamples: true))
    let weightBytes = [UInt8](rig.weights)
    let patches: [[[Int]]] = (0..<2).map { leg in
      let sign: Float = leg == 0 ? 1 : -1
      return (0..<2).map { patch in
        mesh.vertices.indices.filter { i in
          let p = mesh.vertices[i].position
          return sign * p.x > 0.055 && p.y < 0.045 && (patch == 0 ? p.z < -0.08 : p.z > 0.03)
        }
      }
    }
    print("PATCH COUNTS", patches.map { $0.map { $0.count } })
    XCTAssertTrue(patches.flatMap { $0 }.allSatisfy { !$0.isEmpty })
    func sample(_ id: Int, _ clip: Int, _ cycle: Float) -> SIMD3<Float> {
      let phase = (cycle - floor(cycle)) * 12
      let frame = Int(phase), t = phase - Float(frame)
      func key(_ delta: Int) -> SIMD3<Float> {
        let offset = 16 + ((clip * 12 + (frame + delta + 12) % 12) * count + id) * 12
        return data.withUnsafeBytes { bytes in
          SIMD3<Float>(Float(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: offset + 2, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: offset + 4, as: Int16.self))) * 0.001
        }
      }
      let a = key(0), b = key(1)
      if [1, 2, 4, 10].contains(clip) {
        return MonotoneCubic.sample(previous: key(-1), start: a, end: b, next: key(2), progress: t)!
      }
      return simd_mix(a, b, SIMD3(repeating: t))
    }
    func positions(_ session: QuarterSession) -> [[[(SIMD3<Float>, SIMD3<Float>)]]] {
      let p = session.scene.player.position
      let floorHeight = QuarterSession.floor(at: p)
      var model = simd_float4x4(simd_quatf(angle: .pi - session.facing, axis: [0, 1, 0]))
      model.columns.3 = [p.x, floorHeight, p.y, 1]
      let result = rig.solve(session, model: model, floorHeight: floorHeight)
      var adjustedModel = model
      adjustedModel.columns.3.y += result.hipOffset
      let fit = result.fit
      let transforms = [fit.leftThigh, fit.leftShin, fit.leftShoe, fit.rightThigh, fit.rightShin, fit.rightShoe]
      let cycle = session.gait / (2 * .pi)
      let from = session.gaitBlend <= 1 ? 1 : 10
      let to = session.gaitBlend <= 1 ? 10 : 2
      let blend = session.gaitBlend <= 1 ? session.gaitBlend : session.gaitBlend - 1
      return patches.map { leg in leg.map { ids in
        return ids.map { id in
          let idle = sample(id, 0, session.time / 3.4)
          let moving = simd_mix(sample(id, from, cycle), sample(id, to, cycle), SIMD3(repeating: blend))
          let vertex = simd_mix(idle, moving, SIMD3(repeating: session.stride))
          let v4 = SIMD4<Float>(vertex, 1)
          var fitted = v4
          if fit.enabled.x > 0 {
            for i in 0..<6 {
              fitted += (transforms[i] * v4 - v4) * (Float(weightBytes[id * 8 + i]) / 255)
            }
          }
          let a = model * v4, b = adjustedModel * fitted
          return (SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z))
        }
      }}
    }
    let layout = try DistrictLayout.loadQuarter()
    for pace in ["walk", "run", "sprint"] {
      for reverse in [false, true] {
        var raw: Float = 0, fitted: Float = 0, intervals = 0
        for warmup in [43, 51, 62, 70] {
          var s = QuarterSession(layout)
          s.scene.player.position = [0, 34]
          s.yaw = 0; s.facing = 0
          s.input.option = pace == "run"; s.input.shift = pace == "sprint"
          s.input.key(13, pressed: true)
          for _ in 0..<warmup { s.advance(StreetSimulation.fixedStep) }
          var previous = positions(s), oldGait = QuarterGaitSample(s)
          s.input.key(13, pressed: false)
          s.input.key(reverse ? 1 : (warmup.isMultiple(of: 2) ? 0 : 2), pressed: true)
          for _ in 0..<32 {
            s.advance(StreetSimulation.fixedStep)
            let current = positions(s), gait = QuarterGaitSample(s)
            for leg in 0..<2 {
              let a = oldGait.phase(of: leg), b = gait.phase(of: leg)
              if a <= oldGait.support && b <= gait.support && b >= a {
                let patch = a < oldGait.support * 0.4 ? 0 : 1
                let points = zip(previous[leg][patch], current[leg][patch])
                var patchRaw: Float = 0, patchFitted: Float = 0
                for (a, b) in points {
                  patchRaw += simd_distance(a.0, b.0)
                  patchFitted += simd_distance(a.1, b.1)
                }
                raw += patchRaw / Float(previous[leg][patch].count)
                fitted += patchFitted / Float(previous[leg][patch].count)
                intervals += 1
              }
            }
            previous = current; oldGait = gait
          }
        }
        print("SOLE MESH CPU | \(pace) reverse=\(reverse) | intervals=\(intervals) | raw=\(raw) fitted=\(fitted) ratio=\(fitted/raw)")
        XCTAssertGreaterThan(intervals, 55)
        XCTAssertLessThan(fitted, raw, "\(pace), reverse=\(reverse)")
      }
    }
  }
}
