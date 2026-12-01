import AegisCore
import MonsoonWorld
import XCTest

final class CityAddressTests: XCTestCase {
  func testRegistryCoversEachLotOnceWithStableUniqueIdentifiers() throws {
    let all = CityAddresses.all
    XCTAssertEqual(all.count, 57)
    XCTAssertEqual(Set(all.map(\.id)).count, all.count)
    XCTAssertTrue(all.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty && !$0.kind.label.isEmpty })
    let city = all.filter { $0.lot != nil }
    XCTAssertEqual(city.count, CityPlan.lots.count)
    for lot in CityPlan.lots {
      let matches = city.filter { $0.lot?.bounds == lot.bounds }
      XCTAssertEqual(matches.count, 1, lot.name)
      let address = try XCTUnwrap(matches.first)
      XCTAssertEqual(address.name, lot.name)
      XCTAssertEqual(address.bounds, lot.bounds)
      XCTAssertEqual(address.approach, CityFootways.approach(for: lot))
    }
    // These are persisted identities, not generated from the current label or
    // the order in which lots happen to be declared.
    XCTAssertEqual(
      city.first { $0.bounds == Bounds([132, -88.5], [166, -69.5]) }?.id,
      "city.tamarind-court")
    XCTAssertEqual(
      city.first { $0.bounds == Bounds([-222, -163.5], [-184, -136.5]) }?.id,
      "city.cotton-exchange")
    XCTAssertEqual(city.first { $0.id == "city.south-library" }?.kind, .civic)
    XCTAssertEqual(city.first { $0.id == "city.primary-care" }?.kind, .health)
  }

  func testOriginalQuarterFrontagesMatchRenderedBuildingsAndDoors() throws {
    let layout = try DistrictLayout.loadQuarter()
    let expected: [(String, Int, CityAddress.Kind)] = [
      ("quarter.varsha-tea", 4, .shop), ("quarter.nira-hospital", 3, .health),
      ("quarter.city-tickets", 1, .civic), ("quarter.west-gallery-north", 0, .home),
      ("quarter.west-gallery-south", 25, .home),
    ]
    for (id, index, kind) in expected {
      let address = try XCTUnwrap(CityAddresses.all.first { $0.id == id })
      XCTAssertNil(address.lot)
      XCTAssertEqual(address.bounds, layout.buildings[index], id)
      XCTAssertEqual(address.kind, kind, id)
      if let room = layout.interiors[index] {
        XCTAssertEqual(
          address.approach.y, (room.doorway.lower.y + room.doorway.upper.y) / 2,
          accuracy: 0.0001, id)
      }
      let front = address.bounds.lower.x > 0 ? address.bounds.lower.x : address.bounds.upper.x
      let outside =
        address.bounds.lower.x > 0 ? front - address.approach.x : address.approach.x - front
      XCTAssertGreaterThanOrEqual(outside, 0.6, id)
    }
  }

  func testApproachesStayClearOfStaticPedestrianObstacles() throws {
    let layout = try DistrictLayout.loadQuarter()
    for address in CityAddresses.all {
      XCTAssertTrue(CityPlan.bounds.contains(address.approach), address.id)
      XCTAssertFalse(
        layout.pedestrianObstacles.contains { $0.contains(address.approach, margin: 0.35) },
        "Approach for \(address.id) intersects a static obstacle")
    }
  }
}
