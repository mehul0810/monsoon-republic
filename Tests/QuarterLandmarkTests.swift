import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest

@testable import MonsoonApplication

final class QuarterLandmarkTests: XCTestCase {
  func testPublicRoomsAndKerbsideRoute() throws {
    let layout = try DistrictLayout.loadQuarter()
    let fixture = try DistrictLayout.loadQuarterFixture()
    XCTAssertEqual(Set(fixture.interiors.keys), [DistrictLayout.bootstrapRoomIndex, QuarterLandmarks.hospital, QuarterLandmarks.tickets])
    for (index, original) in fixture.interiors {
      XCTAssertEqual(try XCTUnwrap(layout.interiors[index]).walls, original.walls)
    }
    XCTAssertEqual(layout.interiors.count, fixture.interiors.count + CityInteriors.rooms.count + CityInteriors.galleryRooms.count)
    var labels = Set<String>()
    try QuarterMotionQA.visitLandmarks(layout) { state, name in
      guard let name else { return }
      labels.insert(name)
      if name == "hospital-reception" || name == "ticket-counter" {
        let i = name == "hospital-reception" ? QuarterLandmarks.hospital : QuarterLandmarks.tickets
        XCTAssertTrue(
          try XCTUnwrap(layout.interiors[i]).bounds.contains(
            state.scene.player.position, margin: -0.6))
      }
      XCTAssertFalse(
        QuarterLandmarks.parking.contains { $0.contains(state.scene.player.position, margin: 0.28) }
      )
    }
    XCTAssertEqual(
      labels,
      [
        "hospital-wide", "hospital-front", "hospital-and-van", "hospital-reception",
        "ticket-counter", "auto-at-kerb", "tea-display", "tea-display-evening",
      ])
  }
  func testVehicleCollisionAndDeliveryTower() throws {
    let layout = try DistrictLayout.loadQuarter()
    for obstacle in QuarterLandmarks.parking {
      var s = QuarterSession(layout)
      let center = (obstacle.lower + obstacle.upper) * 0.5
      s.scene.driving = true
      s.scene.car = Pose(position: [center.x, obstacle.upper.y + 4], heading: 0)
      s.input.key(13, pressed: true)
      for _ in 0..<240 { s.advance(1 / 60) }
      XCTAssertGreaterThanOrEqual(s.scene.car.position.y, obstacle.upper.y + 2.17)
      XCTAssertLessThan(s.scene.car.position.y, obstacle.upper.y + 2.24)
    }
    let mesh = try DistrictDecoration.authoredMesh("quarter-rooftop-cell")
    XCTAssertEqual(mesh.indices.count, 1152 * 3)
    XCTAssertEqual(mesh.materials.count, 5)
    XCTAssertEqual(try XCTUnwrap(mesh.vertices.map { $0.position.y }.min()), 0, accuracy: 0.002)
    XCTAssertEqual(try XCTUnwrap(mesh.vertices.map { $0.position.y }.max()), 5.67, accuracy: 0.02)
    for v in mesh.vertices {
      XCTAssertLessThanOrEqual(abs(v.position.x), 1.6)
      XCTAssertLessThanOrEqual(abs(v.position.z), 1.6)
    }
  }
}
