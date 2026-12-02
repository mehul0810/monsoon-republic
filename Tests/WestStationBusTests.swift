import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class WestStationBusTests: XCTestCase {
  func testStationBayAndTyreContact() throws {
    let bus = try ParkedVehicle.cityBus.load()
    let mesh = try ParkedVehicle.cityBus.meshes(bus)
    let bounds = bus.footprint
    XCTAssertEqual(bus.yaw, -.pi / 2, accuracy: 0.0001)
    XCTAssertGreaterThan(bounds.upper.x - bounds.lower.x, 10.5)
    XCTAssertLessThan(bounds.upper.y - bounds.lower.y, 2.6)
    let lowest = try XCTUnwrap(mesh.wheel.vertices.map(\.position.y).min())
    XCTAssertEqual(bus.wheels.count, 4)
    for wheel in bus.wheels {
      XCTAssertTrue(bounds.contains(bus.worldXZ(wheel)))
      XCTAssertEqual(RegionalAtlas.surface(bus.parkedXZ) + wheel.y + lowest,
                     RegionalAtlas.surface(bus.worldXZ(wheel)), accuracy: 0.001)
    }
    let layout = try DistrictLayout.loadRegion()
    XCTAssertEqual(layout.buildings.filter { $0 == bounds }.count, 1)
    let station = try XCTUnwrap(CityPlan.lots.first { $0.name == "West bus station" })
    let parcel = try XCTUnwrap(CityPlan.lots.first { $0.name == "Parcel exchange" })
    XCTAssertGreaterThan(bounds.lower.y - station.bounds.upper.y, 7)
    XCTAssertGreaterThan(parcel.bounds.lower.y - bounds.upper.y, 9)
    for obstacle in layout.buildings where obstacle != bounds {
      XCTAssertTrue(bounds.upper.x < obstacle.lower.x || bounds.lower.x > obstacle.upper.x ||
                    bounds.upper.y < obstacle.lower.y || bounds.lower.y > obstacle.upper.y)
    }
    let network = try XCTUnwrap(CityFootways.shared)
    let approach = CityFootways.approach(for: station)
    XCTAssertNotNil(network.route(from: [0,26], to: approach))
    var previous = bus.parkedXZ + SIMD2<Float>(0,-6)
    let route = try XCTUnwrap(network.route(from: previous, to: bus.parkedXZ + [0,6]))
    for next in route {
      let steps = max(1, Int(ceil(simd_distance(previous,next) / 0.2)))
      for i in 0...steps {
        let sample = previous + (next-previous) * (Float(i) / Float(steps))
        XCTAssertFalse(bounds.contains(sample, margin: 0.28))
      }
      previous = next
    }
  }

  func testBothCamerasAndBlockedApproachAndRecovery() throws {
    var labels = Set<String>()
    try RegionalSurvey.stationBus(DistrictLayout.loadRegion()) { state, label in
      XCTAssertEqual(state.scene.driving, label.contains("-drive-"))
      labels.insert(label)
    }
    XCTAssertEqual(labels, Set(["west-bus-drive","west-bus-doors","west-bus-front"].flatMap { prefix in
      [prefix+"-day",prefix+"-wet-dusk"]
    } + ["west-bus-doors-contact","west-bus-drive-contact"]))
  }
}
