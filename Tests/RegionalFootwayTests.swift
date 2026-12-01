import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalFootwayTests: XCTestCase {
  func testPathsAreBoundedAndReachRoadAndFrontage() throws {
    XCTAssertEqual(Set(RegionalFootways.routes.map(\.name)).count, RegionalFootways.routes.count)
    XCTAssertEqual(RegionalFootways.routes.count, 26)
    for route in RegionalFootways.routes {
      XCTAssertGreaterThanOrEqual(route.points.count, 2, route.name)
      XCTAssertLessThanOrEqual(route.points.count, 8, route.name)
      let start = try XCTUnwrap(route.points.first)
      let end = try XCTUnwrap(route.points.last)
      let joinsRoad = RegionalAtlas.carriageway(start).distance < 7.5
      let joinsAnother = RegionalFootways.routes.contains { other in
        guard other.name != route.name else { return false }
        return zip(other.points, other.points.dropFirst()).contains { a, b in
          let d = b - a
          let t = max(0, min(1, simd_dot(start - a, d) / simd_length_squared(d)))
          return simd_distance(start, a + d * t) < 0.01
        }
      }
      XCTAssertTrue(joinsRoad || joinsAnother, route.name)
      XCTAssertTrue(RegionalAtlas.sites.contains { site in
        let nearest = simd_clamp(end, site.bounds.lower, site.bounds.upper)
        return simd_distance(end, nearest) < 5
      }, route.name)
      for (a, b) in zip(route.points, route.points.dropFirst()) {
        let length = simd_distance(a, b)
        XCTAssertGreaterThan(length, 0.5, route.name)
        XCTAssertLessThan(length, 100, route.name)
        for i in 0...Int(ceil(length * 2)) {
          let point = simd_mix(a, b, SIMD2<Float>(repeating: Float(i) / ceil(length * 2)))
          XCTAssertTrue(RegionalAtlas.passable(point, radius: 0.28), "\(route.name) at \(point)")
        }
      }
    }
  }

  func testEachPathCanBeWalkedBothDirections() throws {
    let layout = try DistrictLayout.loadRegion()
    for route in RegionalFootways.routes {
      var outbound = route.points
      let road = RegionalAtlas.carriageway(outbound[0])
      if road.distance < 7.5 { outbound.insert(road.center, at: 0) }
      for points in [outbound, Array(outbound.reversed())] {
        var session = QuarterSession(layout)
        session.scene.player.position = try XCTUnwrap(points.first)
        for target in points.dropFirst() {
          session.input.key(13, pressed: true)
          for _ in 0..<5000 {
            let delta = target - session.scene.player.position
            if simd_length(delta) < 0.13 { break }
            let heading = atan2(delta.x, -delta.y)
            session.look(dx: atan2(sin(heading - session.yaw), cos(heading - session.yaw)) / 0.0028, dy: 0)
            session.advance(StreetSimulation.fixedStep)
          }
          session.input.key(13, pressed: false)
          XCTAssertLessThan(simd_distance(session.scene.player.position, target), 0.18,
                            "\(route.name) approaching \(target), reached \(session.scene.player.position)")
        }
      }
    }
  }

  func testFootwayGeometryFacesUpAndStaysBounded() {
    for route in RegionalFootways.routes {
      let p = route.points[1]
      let grid = (p - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
      let sector = RegionalAtlas.Sector(Int(floor(grid.x)), Int(floor(grid.y)))
      var mesh = QuarterStreetscape()
      mesh.appendFootways(sector)
      let vertices = mesh.batches[.cement, default: []]
      XCTAssertFalse(vertices.isEmpty, route.name)
      XCTAssertLessThan(vertices.count, 4000, route.name)
      XCTAssertTrue(vertices.allSatisfy { $0.n.y > 0 && $0.p.y.isFinite }, route.name)
      for i in stride(from: 0, to: vertices.count, by: 3) {
        let a = vertices[i].p, b = vertices[i + 1].p, c = vertices[i + 2].p
        let center = (a + b + c) / 3
        XCTAssertGreaterThanOrEqual(center.y + 0.01,
          QuarterSession.floor(at: [center.x, center.z]), "buried paving on \(route.name)")
      }
    }
  }
}
