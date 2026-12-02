import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class SagarFreightTests: XCTestCase {
  func testContainerRigFitsTheYardAndKeepsTheLoadingLaneOpen() throws {
    let catalog = try HarbourVehicle.freight.load()
    let meshes = try HarbourVehicle.freight.meshes(catalog)
    let layout = try DistrictLayout.loadRegion()
    let envelope = catalog.clearanceBox
    XCTAssertEqual(envelope.max.z - envelope.min.z, 10.996, accuracy: 0.002)
    XCTAssertEqual(envelope.max.y, 3.913, accuracy: 0.002)
    XCTAssertEqual(catalog.wheels.count, 8)
    XCTAssertEqual(Set(catalog.wheels.map(\.z)), [-4.28,-1.40,2.61,3.95])
    let surface = RegionalAtlas.surface(catalog.parkedXZ)
    for vertex in meshes.body.vertices {
      for axis in 0..<3 {
        XCTAssertGreaterThanOrEqual(vertex.position[axis], envelope.min[axis] - 0.0001)
        XCTAssertLessThanOrEqual(vertex.position[axis], envelope.max[axis] + 0.0001)
      }
    }
    for wheel in catalog.wheels {
      let position = catalog.parkedXZ + SIMD2(wheel.x, wheel.z)
      XCTAssertEqual(surface + wheel.y + (try XCTUnwrap(meshes.wheel.vertices.map(\.position.y).min())),
                     RegionalAtlas.surface(position), accuracy: 0.002)
      XCTAssertTrue(catalog.footprint.contains(position))
    }
    let low = catalog.parkedXZ + SIMD2(envelope.min.x,envelope.min.z)
    let high = catalog.parkedXZ + SIMD2(envelope.max.x,envelope.max.z)
    XCTAssertGreaterThan(low.x - 2175, 8, "Through lane to the west")
    XCTAssertGreaterThan(RegionalAtlas.berthLip.lower.y - high.y, 8, "Berth foot access")
    let shed = try XCTUnwrap(RegionalAtlas.sites.first { $0.kind == .transitShed })
    XCTAssertGreaterThan(low.y - shed.bounds.upper.y, 4, "Keep all three loading doors clear")
    XCTAssertEqual(layout.buildings.filter { $0 == catalog.footprint }.count, 1)
    for other in layout.buildings where other != catalog.footprint {
      XCTAssertTrue(high.x < other.lower.x || low.x > other.upper.x ||
                    high.y < other.lower.y || low.y > other.upper.y)
    }
  }

  func testFreightContactAndRetreatThroughPlayControls() throws {
    var labels = Set<String>()
    try RegionalSurvey.serviceBay(DistrictLayout.loadRegion(), vehicle: .freight) { state, label in
      XCTAssertEqual(state.scene.driving, label.hasPrefix("freight-drive-"))
      labels.insert(label)
    }
    XCTAssertEqual(labels, Set(["walk", "drive"].flatMap { mode in
      ["day","wet-dusk","contact"].map { "freight-\(mode)-\($0)" }
    }).union(["freight-cab-day", "freight-cab-wet-dusk"]))
  }
}
