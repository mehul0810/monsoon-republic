import AegisCore
import MonsoonWorld
import XCTest

@testable import MonsoonApplication

final class TeaInteriorTests: XCTestCase {
  func testServiceWallFinishesStayNearExistingInteriorWalls() throws {
    let layout = try DistrictLayout.loadQuarter()
    let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
    let bounds = room.bounds
    XCTAssertEqual(bounds, Bounds([9.5, 0], [22, 11]))
    var kit = QuarterStreetscape()
    kit.teaInterior(room)
    let vertices = kit.batches.values.flatMap { $0 }
    print("Tea interior vertices \(vertices.count), triangles \(vertices.count/3)")
    XCTAssertGreaterThan(vertices.count, 0)
    XCTAssertLessThan(vertices.count, 6000)
    let inset = StreetInterior.wallThickness
    let walls = [bounds.lower.y + inset, bounds.upper.y - inset]
    let back = bounds.upper.x - inset
    var rearVertices = 0
    var lowWallVertices = 0
    var highWallVertices = 0
    for vertex in vertices {
      let p = vertex.p
      let nearSide = walls.contains { abs(p.z - $0) <= 0.025 }
      let nearRear = abs(p.x - back) <= 0.025
      XCTAssertTrue(nearSide || nearRear)
      XCTAssertGreaterThanOrEqual(p.y, 0.06)
      XCTAssertLessThanOrEqual(p.y, 2.72)
      XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite)
      if abs(vertex.n.x) > 0.9 {
        XCTAssertEqual(vertex.n.x, -1, accuracy: 0.0001)
        rearVertices += 1
      } else if abs(p.z - walls[0]) < 0.025 {
        XCTAssertEqual(vertex.n.z, 1, accuracy: 0.0001)
        lowWallVertices += 1
      } else {
        XCTAssertEqual(vertex.n.z, -1, accuracy: 0.0001)
        highWallVertices += 1
      }
    }
    XCTAssertGreaterThan(rearVertices, 0)
    XCTAssertGreaterThan(lowWallVertices, 0)
    XCTAssertGreaterThan(highWallVertices, 0)
    XCTAssertTrue(kit.batches[.glazedTile]?.isEmpty == false)
    XCTAssertTrue(kit.batches[.painted]?.isEmpty == false)
    XCTAssertTrue(
      "CUTTING CHAIMASALA CHAIBISCUITS".filter { $0 != " " }.allSatisfy {
        QuarterStreetscape.alphabet[$0] != nil
      })
  }
}
