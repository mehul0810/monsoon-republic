import AegisCore
import MonsoonAssets
import XCTest
import simd
@testable import MonsoonApplication

final class QuarterHatchDetailTests: XCTestCase {
  func testTrimFitsHatchAndStopLampsFaceRear() throws {
    let shell = try DistrictDecoration.authoredMesh("quarter-hatch")
    let high = try XCTUnwrap(shell.vertices.map(\.position.z).max())
    let mesh = try QuarterHatchDetail.mesh()
    XCTAssertLessThanOrEqual(mesh.vertices.count, 1280)
    XCTAssertLessThanOrEqual(mesh.indices.count, 1920)
    XCTAssertEqual(mesh.submeshes.map(\.material.rawValue), [0,1,4,5])
    for vertex in mesh.vertices {
      XCTAssertLessThanOrEqual(abs(vertex.position.x), 0.65)
      XCTAssertLessThanOrEqual(vertex.position.z, high + 0.0001)
      XCTAssertGreaterThan(vertex.position.z, 1.18)
    }
    let brake = try XCTUnwrap(mesh.submeshes.first { $0.material.rawValue == 4 })
    let lenses = Set(mesh.indices[brake.indexRange]).map { mesh.vertices[Int($0)] }
      .filter { $0.normal.z > 0.999 }
    XCTAssertEqual(lenses.count, 13 * 4)
    XCTAssertTrue(lenses.allSatisfy { $0.position.y > 1.49 && $0.position.z > 1.29 })
  }

  func testLoadIsBoundedAtEveryWheelAndResets() {
    let pivot = V4(0,QuarterSession.tire,0,1)
    for roll: Float in [-1,1] {
      for pitch: Float in [-1,1] {
        let load = QuarterHatchDetail.loadTransform(roll:roll,pitch:pitch,enabled:true)
        XCTAssertLessThan(simd_distance(load * pivot,pivot), 0.00001)
        for x: Float in [-0.793,0.793] {
          for z: Float in [-1.26,1.26] {
            let wheel = V4(x,QuarterSession.tire,z,1)
            XCTAssertLessThan(abs((load * wheel).y-wheel.y), 0.041)
          }
        }
      }
    }
    let nose = V4(0,QuarterSession.tire,-1.26,1)
    XCTAssertGreaterThan((QuarterHatchDetail.loadTransform(roll:0,pitch:0.01,enabled:true) * nose).y,nose.y)
    XCTAssertEqual(QuarterHatchDetail.loadTransform(roll:0,pitch:0,enabled:true) * nose,nose)
    XCTAssertEqual(QuarterHatchDetail.loadTransform(roll:.nan,pitch:1,enabled:true) * nose,nose)
  }
}
