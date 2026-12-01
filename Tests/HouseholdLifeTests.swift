import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class HouseholdLifeTests: XCTestCase {
  func testEveryHomeHasOneFamilyAndEveryShopHasAResidentSeller() throws {
    let residents = HouseholdLife.residents
    let families = CityHouseholds.families + CityHouseholds.regionalFamilies
    let homes = Set(CityAddresses.all.filter { $0.kind == .home }.map(\.id) + RegionalHomes.homes.map(\.id))
    XCTAssertEqual(Set(families.map(\.address)),homes)
    XCTAssertEqual(families.count,homes.count)
    XCTAssertEqual(residents.count,families.flatMap(\.members).count)
    XCTAssertEqual(Set(residents.map { $0.routine.person.id }).count,residents.count)
    let retail = CityAddresses.all.filter { $0.kind == .shop || $0.lot?.use == .bazaar }
    for shop in retail {
      let sellers = residents.filter { $0.routine.person.workplace == shop.id }
      XCTAssertEqual(sellers.count,1,shop.name)
      let seller = try XCTUnwrap(sellers.first)
      XCTAssertGreaterThan(seller.routine.duration,0,shop.name)
      XCTAssertGreaterThan(seller.routine.closes-seller.routine.opens,30,shop.name)
    }
    for f in families {
      let members = residents.filter { $0.routine.family.address == f.address }
      for (i,member) in members.enumerated() {
        for other in members.dropFirst(i+1) {
          XCTAssertGreaterThan(simd_distance(member.routine.home,other.routine.home),0.65,f.address)
        }
      }
    }
    print("Living world: \(homes.count) homes, \(residents.count) named residents and \(retail.count) staffed retail addresses")
  }

  func testRelativesCanIntroduceTheirFamilyInPlay() throws {
    let families = CityHouseholds.families
    func greeting(_ address: String, _ id: String) throws -> String {
      let family = try XCTUnwrap(families.first { $0.address == address })
      let speaker = try XCTUnwrap(family.members.first { $0.id == id })
      return family.introduction(by:speaker)
    }
    let twin = try greeting("city.rain-court","tanya")
    XCTAssertTrue(twin.contains("Ruben and I are twins"))
    XCTAssertTrue(twin.contains("18"))
    XCTAssertTrue(try greeting("city.north-garden-flats","salim").contains("son Amir is 18"))
    XCTAssertTrue(try greeting("city.gulmohar-court","anita").contains("Ravi and I"))
    XCTAssertTrue(try greeting("city.north-workers-court","asha").contains("brother, Arun"))
  }

  func testWorkersWalkContinuouslyThroughTheWorldAndReturnToTheirOwnHome() throws {
    let layout = try DistrictLayout.loadRegion()
    for person in HouseholdLife.cityResidents where person.routine.person.workplace != nil {
      let routine = person.routine
      let walkingTime = routine.opens-routine.duration/2-270+720
      let start = routine.pose(daylightSeconds:walkingTime)
      let next = routine.pose(daylightSeconds:walkingTime+0.15)
      XCTAssertEqual(start.activity,.goingToWork)
      let cycleDelta = (next.cycle-start.cycle+1).truncatingRemainder(dividingBy:1)
      XCTAssertEqual(cycleDelta,routine.walkingSpeed*0.15/1.32,accuracy:0.001)
      var last = routine.pose(daylightSeconds:719.5)
      var visited = Set<HouseholdRoutine.Activity>()
      for sample in 0..<1440 {
        let time = Float(sample)*0.5, pose = routine.pose(daylightSeconds:time)
        XCTAssertLessThanOrEqual(simd_distance(last.point,pose.point),routine.walkingSpeed*0.5+0.015,
                                 "Jump in \(routine.person.name)'s commute at \(time)")
        visited.insert(pose.activity)
        if pose.activity == .atHome { XCTAssertEqual(pose.point,routine.home) }
        if pose.activity == .goingToWork || pose.activity == .goingHome {
          if let obstacle = layout.pedestrianObstacles.first(where: { $0.contains(pose.point,margin:0.27) }) {
            XCTFail("\(routine.person.name) crosses a static wall at \(pose.point), \(obstacle)")
            break
          }
          if InhabitedRooms.at(pose.point)?.furniture.contains(where: { $0.contains(pose.point,margin:0.27) }) == true {
            XCTFail("\(routine.person.name) crossed furnishings at \(pose.point)")
            break
          }
        }
        last = pose
      }
      XCTAssertEqual(visited,[.atHome,.goingToWork,.atWork,.goingHome],routine.person.name)
    }
  }
}
