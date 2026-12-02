import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class ParcelPickupTests: XCTestCase {
  func testLoadBedAndChassisFitOutsideTheExchangeEntranceAndRoad() throws {
    let pickup = try ParkedVehicle.pickup.load()
    let mesh = try ParkedVehicle.pickup.meshes(pickup)
    let box = pickup.footprint
    XCTAssertEqual(box.upper.x-box.lower.x, 5.3565, accuracy: 0.001)
    XCTAssertEqual(pickup.wheels.count, 4)
    let lowest = try XCTUnwrap(mesh.wheel.vertices.map(\.position.y).min())
    for center in pickup.wheels {
      XCTAssertEqual(RegionalAtlas.surface(pickup.worldXZ(center)), center.y + lowest, accuracy: 0.001)
      XCTAssertTrue(box.contains(pickup.worldXZ(center)))
    }
    // Sample vertical rays inside the tray. A solid lid would be the highest hit.
    let vertices = mesh.body.vertices
    let indices = mesh.body.indices
    func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x*v.y - u.y*v.x }
    for point: SIMD2<Float> in [[0,1.0],[0.23,1.55],[-0.30,2.2]] {
      var heights: [Float] = []
      for i in stride(from: 0, to: indices.count, by: 3) {
        let a = vertices[Int(indices[i])].position
        let b = vertices[Int(indices[i+1])].position - a
        let c = vertices[Int(indices[i+2])].position - a
        let u = SIMD2(b.x,b.z), v = SIMD2(c.x,c.z), d = point-SIMD2(a.x,a.z)
        let area = cross(u,v)
        guard abs(area) > 0.000001 else { continue }
        let s = cross(d,v)/area, t = cross(u,d)/area
        if s >= 0, t >= 0, s+t <= 1 { heights.append(a.y + s*b.y + t*c.y) }
      }
      XCTAssertTrue((0.80...0.85).contains(try XCTUnwrap(heights.max())))
    }
    let layout = try DistrictLayout.loadRegion()
    let parcel = try XCTUnwrap(CityPlan.lots.first { $0.name == "Parcel exchange" })
    XCTAssertGreaterThan(box.lower.y - parcel.bounds.upper.y, 5)
    XCTAssertGreaterThan(26 - 3.5 - box.upper.y, 4.0)
    XCTAssertEqual(layout.buildings.filter { $0 == box }.count, 1)
    for obstacle in layout.buildings where obstacle != box {
      XCTAssertTrue(box.upper.x < obstacle.lower.x || box.lower.x > obstacle.upper.x ||
                    box.upper.y < obstacle.lower.y || box.lower.y > obstacle.upper.y)
    }
    XCTAssertNotNil(try XCTUnwrap(CityFootways.shared).route(from: [0,26], to: CityFootways.approach(for: parcel)))
  }

  func testHatchbackParkingAndPickupCollisionThroughInputMapper() throws {
    var views = Set<String>()
    try RegionalSurvey.parcelPickup(DistrictLayout.loadRegion()) { state, name in
      XCTAssertEqual(state.scene.driving, name.hasPrefix("pickup-driving"))
      views.insert(name)
    }
    XCTAssertEqual(views, ["pickup-driving-day","pickup-driving-wet-dusk","pickup-load-bed-day","pickup-load-bed-wet-dusk"])
  }
}
