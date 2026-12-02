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

  func testSangamSellerHasOneIdentityAtHomeOnTheFootwayAndBehindTheCounter() throws {
    let shop = RegionalShops.sangam
    let workers = HouseholdLife.residents.filter { $0.routine.person.workplace == shop.id }
    XCTAssertEqual(workers.count,1)
    let worker = try XCTUnwrap(workers.first)
    let routine = worker.routine
    XCTAssertEqual(worker.homeName,"Nair home")
    XCTAssertEqual(worker.destinationName,shop.name)
    XCTAssertEqual(routine.person.name,"Meera")
    XCTAssertEqual(routine.pose(daylightSeconds:300-270).point,shop.seller)
    let layout = try DistrictLayout.loadRegion()
    var previous = routine.home
    for tick in 0..<2880 {
      let pose = routine.pose(daylightSeconds:Float(tick)/4)
      XCTAssertTrue(worker.coverage.contains(pose.point), "Seller culled along commute")
      if pose.activity == .goingToWork || pose.activity == .goingHome {
        XCTAssertTrue(RegionalAtlas.passable(pose.point,radius:0.28))
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(pose.point,margin:0.28) })
        if tick > 0 {
          let before = QuarterSession.floor(at:previous), after = QuarterSession.floor(at:pose.point)
          XCTAssertLessThan(abs(before-after),0.18,"\(previous) @ \(before) → \(pose.point) @ \(after)")
        }
      }
      previous = pose.point
    }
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

  func testOutingsFollowRealDoorsAndReturnToTheSameHome() throws {
    let layout = try DistrictLayout.loadRegion()
    let residents = HouseholdLife.cityResidents.filter { $0.routine.errand != nil }
    XCTAssertEqual(Set(residents.map { $0.routine.person.id }),Set(CityHouseholds.errands.keys))
    XCTAssertEqual(Set(residents.compactMap { $0.routine.errand?.destination }).count,residents.count)
    for resident in residents {
      let routine = resident.routine, id = routine.person.id
      let errand = try XCTUnwrap(routine.errand)
      XCTAssertNil(routine.person.workplace,id)
      XCTAssertGreaterThan(routine.duration,0,id)
      XCTAssertEqual(routine.closes-routine.opens,errand.stay,accuracy:0.002,id)
      let destination = try XCTUnwrap(CityInteriors.rooms.first { $0.id == errand.destination })
      var last = routine.pose(daylightSeconds:719.75)
      var activities = Set<HouseholdRoutine.Activity>()
      for tick in 0..<2880 {
        let pose = routine.pose(daylightSeconds:Float(tick)*0.25)
        let delta = simd_distance(last.point,pose.point)
        XCTAssertLessThanOrEqual(delta,routine.walkingSpeed/3+0.002,id)
        activities.insert(pose.activity)
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(pose.point,margin:0.27) },id)
        XCTAssertFalse(InhabitedRooms.at(pose.point)?.furniture.contains {
          $0.contains(pose.point,margin:0.27)
        } ?? false,id)
        if pose.activity == .atHome { XCTAssertEqual(pose.point,routine.home,id) }
        if pose.activity == .atErrand {
          XCTAssertEqual(pose.point,destination.aisle,id)
          XCTAssertEqual(pose.speed,0,id)
        }
        last = pose
      }
      XCTAssertEqual(activities,[.atHome,.goingOnErrand,.atErrand,.goingHome],id)
    }
  }

  func testGreetingAtTheMarketAndReturnReplay() throws {
    var frames = [String]()
    try HouseholdErrandSurvey.run(DistrictLayout.loadRegion()) { _,frame in frames.append(frame) }
    XCTAssertEqual(frames,["ashwin-at-market","ashwin-back-home"])
  }

  func testWorkersWalkContinuouslyThroughTheWorldAndReturnToTheirOwnHome() throws {
    let layout = try DistrictLayout.loadRegion()
    for person in HouseholdLife.residents where person.routine.person.workplace != nil {
      let routine = person.routine
      let walkingTime = routine.opens-routine.duration/2-270+720
      let start = routine.pose(daylightSeconds:walkingTime)
      let next = routine.pose(daylightSeconds:walkingTime+0.15)
      XCTAssertEqual(start.activity,.goingToWork)
      let cycleDelta = (next.cycle-start.cycle+1).truncatingRemainder(dividingBy:1)
      XCTAssertEqual(cycleDelta,routine.walkingSpeed*0.15/routine.walkCycleDistance,accuracy:0.001)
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
