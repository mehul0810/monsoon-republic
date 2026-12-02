import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class QuarterPhysicsCrateTests: XCTestCase {
  func testSpawnAndGeometryShareTheSameDimensions() throws {
    let layout = try DistrictLayout.loadRegion()
    let crate = QuarterPhysicsCrate()
    let point = SIMD2(crate.position.x, crate.position.z)
    XCTAssertTrue(layout.footprint.contains(point, margin: -0.3))
    XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(point, margin: 0.3) })
    XCTAssertEqual(crate.position.y - QuarterPhysicsCrate.halfExtent.y,
                   QuarterSession.floor(at: point), accuracy: 0.0001)
    let vertices = try XCTUnwrap(QuarterPhysicsCrate.mesh().batches[.wood])
    XCTAssertEqual(vertices.count, 36)
    for axis in 0..<3 {
      XCTAssertEqual(vertices.map { $0.p[axis] }.min()!, -QuarterPhysicsCrate.halfExtent[axis], accuracy: 0.0001)
      XCTAssertEqual(vertices.map { $0.p[axis] }.max()!, QuarterPhysicsCrate.halfExtent[axis], accuracy: 0.0001)
    }
  }

  func testSessionCopiesAndResetKeepIndependentCrateState() throws {
    let layout = try DistrictLayout.loadRegion()
    var first = QuarterSession(layout)
    let second = first
    first.physicsCrate.position.x += 1
    XCTAssertNotEqual(first.physicsCrate.position, second.physicsCrate.position)
    first.input.key(15, pressed: true)
    first.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(first.physicsCrate.position, second.physicsCrate.position)
  }
}
