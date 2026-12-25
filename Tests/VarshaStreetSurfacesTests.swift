import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class VarshaStreetSurfacesTests: XCTestCase {
  func testStreetSurfaceFittingsStayBoundedAndOffCrossingRamps() throws {
    let layout = try DistrictLayout.loadQuarter()
    var kit = QuarterStreetscape()
    kit.ordinaryStreetSurfaces(layout)
    let vertexCount = kit.batches.values.reduce(0) { $0 + $1.count }
    XCTAssertGreaterThan(vertexCount, 0)
    XCTAssertLessThanOrEqual(vertexCount, 20_000)
    let cuts = try XCTUnwrap(kit.batches[.cement])
    let paint = try XCTUnwrap(kit.batches[.marking])
    let patches = try XCTUnwrap(kit.batches[.asphalt])
    for vertex in cuts {
      XCTAssertEqual(vertex.p.y, QuarterSession.floor(at: [vertex.p.x, vertex.p.z])+0.006, accuracy: 0.0005)
      XCTAssertGreaterThan(vertex.n.y, 0.99)
    }
    for i in stride(from: 0, to: paint.count, by: 3) {
      let triangle = paint[i..<(i+3)]
      let lo = try XCTUnwrap(triangle.map(\.p.z).min())
      let hi = try XCTUnwrap(triangle.map(\.p.z).max())
      XCTAssertFalse(CityPlan.avenueCrossings.contains { $0+4.14 > lo && $0-4.14 < hi })
      for vertex in triangle {
        XCTAssertEqual(vertex.p.y, 0.04, accuracy: 0.0001)
        XCTAssertLessThan(abs(vertex.p.x), 7.1)
        XCTAssertGreaterThan(abs(vertex.p.x), 6.9)
        XCTAssertGreaterThan(vertex.n.y, 0.99)
      }
    }
    for vertex in patches {
      XCTAssertGreaterThan(vertex.p.y, QuarterStreetscape.roadSurfaceY)
      XCTAssertLessThan(vertex.p.y, 0.04)
      XCTAssertGreaterThan(vertex.n.y, 0.99)
    }
  }
}
