import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class VarshaStreetSurfacesTests: XCTestCase {
  func testDroppingTheKerbKeepsTheStreetOpenAndPolesOnPavement() throws {
    for z in QuarterStreetscape.lampStations {
      XCTAssertGreaterThan(QuarterSession.floor(at:[8.92,z]),0.34)
      XCTAssertTrue(CityPlan.avenueCrossings.allSatisfy { abs(z-$0) >= 4.5 })
    }
    let streets = QuarterStreetscape(try DistrictLayout.loadQuarter())
    let tar = try XCTUnwrap(streets.batches[.asphalt])
    let pavement = try XCTUnwrap(streets.batches[.cement])
    for z in CityPlan.avenueCrossings {
      for side: Float in [-1,1] {
        func onRamp(_ v: QuarterVertex) -> Bool {
          (7.75...9.25).contains(side*v.p.x) && abs(v.p.z-z)<3.19 && v.p.y>0.037 && v.p.y<0.05
        }
        XCTAssertTrue(tar.contains(where:onRamp))
        XCTAssertFalse(pavement.contains(where:onRamp))
      }
    }
  }

  func testOutdoorPaversNeverRetagTheRoadOrInteriorFloor() throws {
    var kit = QuarterStreetscape()
    kit.cityFootwayScenery()
    let path = try XCTUnwrap(kit.batches[.cement])
    XCTAssertFalse(path.isEmpty)
    XCTAssertTrue(path.allSatisfy { $0.uv.z == 1 })
    XCTAssertTrue(kit.batches[.marking,default:[]].allSatisfy { $0.uv.z == 0 })
    var building = QuarterStreetscape()
    building.box([2,0.018,4],[4,0.036,5],.cement,[0.43,0.40,0.35])
    XCTAssertTrue(try XCTUnwrap(building.batches[.cement]).allSatisfy { $0.uv.z == 0 })
    let street = QuarterStreetscape(try DistrictLayout.loadQuarter())
    XCTAssertTrue(try XCTUnwrap(street.batches[.asphalt]).allSatisfy { $0.uv.z == 0 })
  }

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
