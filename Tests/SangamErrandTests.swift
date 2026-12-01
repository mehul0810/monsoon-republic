import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SangamErrandTests: XCTestCase {
  func testNeighborsVisitProvisionsAndReturnToTheirOwnHomes() throws {
    let shop = RegionalShops.sangam
    let layout = try DistrictLayout.loadRegion()
    let seller = try XCTUnwrap(HouseholdLife.regionalResidents.first {
      $0.routine.person.id == "regional.sangam.courtyard-07.meera"
    })
    let ids = ["regional.sangam.courtyard-07.venu", "regional.sangam.courtyard-05.urmi"]
    XCTAssertEqual(Set(CityHouseholds.regionalErrands.keys),Set(ids))
    let residents = try ids.map { id in
      try XCTUnwrap(HouseholdLife.regionalResidents.first { $0.routine.person.id == id })
    }
    XCTAssertEqual(Set(HouseholdLife.residents.map { $0.routine.person.id }).count, HouseholdLife.residents.count)
    for resident in residents {
      let routine = resident.routine
      let errand = try XCTUnwrap(routine.errand)
      XCTAssertEqual(errand.destination,shop.id)
      XCTAssertNil(routine.person.workplace)
      XCTAssertEqual(resident.destinationName,shop.name)
      XCTAssertGreaterThan(routine.duration,0)
      XCTAssertEqual(routine.closes-routine.opens,errand.stay,accuracy:0.001)
      let arrival = (errand.arrival-270).truncatingRemainder(dividingBy:720)
      let atShop = routine.pose(daylightSeconds:arrival+1)
      XCTAssertEqual(atShop.activity,.atErrand)
      XCTAssertEqual(atShop.point,shop.browsingPath.last)
      XCTAssertGreaterThan(simd_distance(atShop.point,shop.shopper),0.62)
      XCTAssertEqual(seller.routine.pose(daylightSeconds:arrival+1).activity,.atWork)
      var activities = Set<HouseholdRoutine.Activity>()
      var previous = routine.pose(daylightSeconds:719.75)
      for tick in 0..<2880 {
        let clock = Float(tick)*0.25
        let pose = routine.pose(daylightSeconds:clock)
        activities.insert(pose.activity)
        XCTAssertLessThanOrEqual(simd_distance(previous.point,pose.point),
                                 routine.walkingSpeed/3+0.015,routine.person.id)
        XCTAssertTrue(resident.coverage.contains(pose.point),routine.person.id)
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(pose.point,margin:0.27) },
                       "\(routine.person.id) at \(pose.point)")
        XCTAssertFalse(InhabitedRooms.at(pose.point)?.furniture.contains {
          $0.contains(pose.point,margin:0.27)
        } ?? false, "\(routine.person.id) at \(pose.point)")
        if pose.activity == .atHome { XCTAssertEqual(pose.point,routine.home) }
        if pose.activity == .atErrand {
          XCTAssertEqual(seller.routine.pose(daylightSeconds:clock).activity,.atWork)
        }
        let other = seller.routine.pose(daylightSeconds:clock)
        XCTAssertGreaterThan(simd_distance(pose.point,other.point),0.62,
                             "\(routine.person.id) and Meera at \(clock)")
        previous = pose
      }
      XCTAssertEqual(activities,[.atHome,.goingOnErrand,.atErrand,.goingHome])
    }
    for tick in 0..<2880 {
      let clock = Float(tick)*0.25
      let first = residents[0].routine.pose(daylightSeconds:clock)
      let second = residents[1].routine.pose(daylightSeconds:clock)
      XCTAssertGreaterThan(simd_distance(first.point,second.point),0.62,"shoppers at \(clock)")
      XCTAssertFalse(first.activity == .atErrand && second.activity == .atErrand)
    }
  }
}
