import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalTerrainTests: XCTestCase {
  func testMountainMeshMatchesCollisionAndSharesBoundaryAttributes() throws {
    let sectors = [RegionalAtlas.Sector(24, 4), RegionalAtlas.Sector(25, 4)]
    var attributes = [[SIMD2<Int>: [QuarterVertex]]]()
    var colors = Set<SIMD3<Float>>()
    for sector in sectors {
      var kit = QuarterStreetscape()
      kit.appendTerrain(sector)
      let mesh = try XCTUnwrap(kit.batches[.regionalGround])
      XCTAssertGreaterThan(mesh.count, 0)
      XCTAssertLessThanOrEqual(mesh.count, 2400)
      XCTAssertEqual(mesh.count % 3, 0)
      var vertices: [SIMD2<Int>: [QuarterVertex]] = [:]
      for vertex in mesh {
        let point = SIMD2(vertex.p.x, vertex.p.z)
        XCTAssertEqual(vertex.p.y, RegionalAtlas.ground(point), accuracy: 0.001)
        let normal = SIMD3(vertex.n.x, vertex.n.y, vertex.n.z)
        XCTAssertEqual(simd_length(normal), 1, accuracy: 0.0001)
        XCTAssertGreaterThan(normal.y, 0)
        vertices[SIMD2(Int(point.x), Int(point.y)), default: []].append(vertex)
        colors.insert(SIMD3(vertex.tint.x, vertex.tint.y, vertex.tint.z))
      }
      for triangle in stride(from: 0, to: mesh.count, by: 3) {
        let a = mesh[triangle].p, b = mesh[triangle + 1].p, c = mesh[triangle + 2].p
        let midpoint = (a + b + c) / 3
        XCTAssertEqual(midpoint.y, RegionalAtlas.meshGround([midpoint.x, midpoint.z]), accuracy: 0.003)
      }
      // Both triangles in every regular terrain cell duplicate the diagonal vertices.
      let shared = vertices.values.filter { $0.count > 1 }
      XCTAssertGreaterThan(shared.count, 0)
      for group in shared {
        let first = try XCTUnwrap(group.first)
        for vertex in group.dropFirst() {
          XCTAssertEqual(simd_distance(first.n, vertex.n), 0, accuracy: 0.0001)
          XCTAssertEqual(simd_distance(first.tint, vertex.tint), 0, accuracy: 0.0001)
        }
      }
      attributes.append(vertices)
    }
    let boundary = Set(attributes[0].keys).intersection(attributes[1].keys)
    XCTAssertGreaterThanOrEqual(boundary.count, 21)
    for point in boundary {
      let a = try XCTUnwrap(attributes[0][point]?.first)
      let b = try XCTUnwrap(attributes[1][point]?.first)
      XCTAssertEqual(simd_distance(a.p, b.p), 0, accuracy: 0.0001)
      XCTAssertEqual(simd_distance(a.n, b.n), 0, accuracy: 0.0001)
      XCTAssertEqual(simd_distance(a.tint, b.tint), 0, accuracy: 0.0001)
    }
    XCTAssertGreaterThan(colors.count, 5)
  }

  func testHorizonHasBoundedGroundedTriangles() throws {
    let vertices = try XCTUnwrap(QuarterStreetscape.regionalHorizon().batches[.distantLand])
    XCTAssertGreaterThan(vertices.count, 0)
    XCTAssertLessThanOrEqual(vertices.count, 30240)
    XCTAssertEqual(vertices.count % 3, 0)
    for vertex in vertices {
      let point = SIMD2(vertex.p.x, vertex.p.z)
      XCTAssertEqual(vertex.p.y, RegionalAtlas.ground(point) - 135, accuracy: 0.001)
      let normal = SIMD3(vertex.n.x, vertex.n.y, vertex.n.z)
      XCTAssertEqual(simd_length(normal), 1, accuracy: 0.0001)
      XCTAssertGreaterThan(normal.y, 0)
    }
  }

  func testQuayDeckKeepsFlatHardNormals() throws {
    for (sector, expectedCount) in [(RegionalAtlas.Sector(25, 17), 216),
                                    (RegionalAtlas.Sector(26, 17), 72)] {
      var kit = QuarterStreetscape()
      kit.appendTerrain(sector)
      let vertices = try XCTUnwrap(kit.batches[.quaySlab])
      XCTAssertEqual(vertices.count, expectedCount)
      for vertex in vertices {
        XCTAssertEqual(vertex.p.y, RegionalAtlas.berthDeck, accuracy: 0.001)
        XCTAssertEqual(vertex.n.x, 0, accuracy: 0.0001)
        XCTAssertEqual(vertex.n.y, 1, accuracy: 0.0001)
        XCTAssertEqual(vertex.n.z, 0, accuracy: 0.0001)
      }
    }
  }
}
