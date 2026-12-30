import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class HouseholdLifeTests: XCTestCase {
  func testDistinctAdultCastKeepsItsClothesAndStrideAcrossStreaming() throws {
    let families = CityHouseholds.families + CityHouseholds.regionalFamilies
    let people = families.flatMap(\.members)
    XCTAssertEqual(people.count, 85)
    let dressed = people.filter { !$0.usesTeaPerformance }
    XCTAssertEqual(dressed.count,84)
    XCTAssertEqual(Set(dressed.map { $0.style.shirt }).count, dressed.count)
    XCTAssertEqual(Set(dressed.map { $0.style.cheek }).count,dressed.count)
    for person in dressed {
      XCTAssertLessThanOrEqual(simd_length(person.style.cheek),0.003)
    }
    XCTAssertEqual(Set(people.map { $0.appearance.gender }), [.woman,.man])
    XCTAssertTrue(people.allSatisfy { (18...50).contains($0.age) && $0.appearance.rawValue > 0 })
    for family in families {
      XCTAssertEqual(Set(family.members.map(\.appearance)).count, family.members.count, family.address)
      for person in family.members {
        let style = person.style
        XCTAssertEqual(style, CityHouseholds.Style(id:person.id))
        for slot: UInt16 in [0,1,2,5,6,7,8] { XCTAssertNil(style.pigment(slot:slot)) }
        XCTAssertEqual(style.pigment(slot:3),style.shirt)
        XCTAssertEqual(style.pigment(slot:4),style.trousers)
        XCTAssertEqual(style.pigment(slot:9),style.trim)
        XCTAssertNotEqual(style.thought(hour:10,rain:0),style.thought(hour:10,rain:1))
        XCTAssertNotEqual(style.thought(hour:10,rain:0),style.thought(hour:22,rain:0))
      }
    }
    for item in HouseholdLife.residents where !item.routine.person.usesTeaPerformance {
      let r = item.routine, index = r.person.appearance.rawValue
      XCTAssertEqual(r.walkCycleDistance,RegionalResident.roster[index].walkCycleDistance)
      XCTAssertEqual(r.walkingSpeed,r.person.style.pace)
    }
    let home = try XCTUnwrap(HouseholdLife.residents.first { $0.routine.person.id == "rhea" })
    var life = HouseholdLife()
    func visit(_ rain: Float) throws -> HouseholdLife.Actor {
      life.update(daylightSeconds:420, observer:home.routine.home,liveRain:rain)
      return try XCTUnwrap(life.local.first { $0.routine.person.id == "rhea" })
    }
    let dry = try visit(0)
    life.update(daylightSeconds:420,observer:[-1100,1000],liveRain:1)
    let wet = try visit(1)
    XCTAssertEqual(dry.pose.point, wet.pose.point)
    XCTAssertNotEqual(dry.pose.heading, wet.pose.heading)
    XCTAssertEqual(dry.routine.person.style, wet.routine.person.style)
    XCTAssertNotEqual(dry.followUp(daylightSeconds:420,rain:0),wet.followUp(daylightSeconds:420,rain:1))
  }

  func testHomeRoundsStayInTheirOwnRoomAndReturnContinuously() throws {
    let residents = HouseholdLife.residents.filter { $0.towardsAisle != nil }
    XCTAssertGreaterThan(residents.count,50)
    for resident in residents {
      let r = resident.routine
      let room = try XCTUnwrap(InhabitedRooms.at(r.home))
      let anchors = HouseholdLife.residents.filter {
        $0.routine.family.address == r.family.address && $0.routine.person.id != r.person.id
      }
      for start in [r.person.style.earlyHour,r.person.style.eveningHour] {
        let origin = (start * 30 - 270 + 720).truncatingRemainder(dividingBy:720)
        var last = r.home, peak: Float = 0
        var facing: Float?
        for i in 0...280 {
          let clock = (origin + Float(i)/20).truncatingRemainder(dividingBy:720)
          let pose = resident.homePose(clock:clock,rain:0.75)
          XCTAssertTrue(room.bounds.contains(pose.point,margin:-0.27),r.person.id)
          XCTAssertFalse(room.furniture.contains { $0.contains(pose.point,margin:0.27) },r.person.id)
          XCTAssertTrue(anchors.allSatisfy { simd_distance($0.routine.home,pose.point) > 0.65 },r.person.id)
          XCTAssertLessThan(simd_distance(last,pose.point),0.052,r.person.id)
          if let facing {
            let angle = pose.heading - facing
            XCTAssertLessThan(abs(atan2(sin(angle),cos(angle))),0.245,r.person.id)
          }
          facing = pose.heading
          peak = max(peak,simd_distance(r.home,pose.point))
          last = pose.point
        }
        XCTAssertGreaterThan(peak,0.5)
        XCTAssertEqual(last,r.home)
      }
    }
  }

  func testRearErrandClearsTheFamilyAndHomeStepsYieldToThePlayer() throws {
    let residents = HouseholdLife.residents
    let tanya = try XCTUnwrap(residents.first { $0.routine.person.id == "tanya" }).routine
    let mira = try XCTUnwrap(residents.first { $0.routine.person.id == "mira" })
    var life = HouseholdLife()
    for edge in [tanya.opens - tanya.duration, tanya.closes + tanya.duration] {
      for i in -120...120 {
        let clock = (edge - 270 + 720 + Float(i)/20).truncatingRemainder(dividingBy:720)
        life.update(daylightSeconds:clock,observer:mira.routine.home,liveRain:0.65)
        let relatives = life.local.filter { $0.routine.family.address == tanya.family.address }
        let first = try XCTUnwrap(relatives.first { $0.routine.person.id == "tanya" })
        let second = try XCTUnwrap(relatives.first { $0.routine.person.id == "mira" })
        XCTAssertGreaterThan(simd_distance(first.pose.point,second.pose.point),0.65)
      }
    }
    let home = mira.routine.home
    let direction = simd_normalize(try XCTUnwrap(mira.towardsAisle) - home)
    let start = mira.routine.person.style.earlyHour*30 - 270 + 720
    var previous = home, peak: Float = 0
    for i in 0...300 {
      let player = i < 150 ? home + direction*0.67 : nil
      life.update(daylightSeconds:(start+Float(i)/60).truncatingRemainder(dividingBy:720),
                  observer:home,liveRain:0,player:player,step:1/60)
      let item = try XCTUnwrap(life.local.first { $0.routine.person.id == "mira" })
      if let player { XCTAssertGreaterThanOrEqual(simd_distance(item.pose.point,player),0.619) }
      XCTAssertLessThan(simd_distance(item.pose.point,previous),0.02)
      previous = item.pose.point
      peak = max(peak,simd_distance(home,previous))
    }
    XCTAssertGreaterThan(peak,0.5)
  }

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

  func testLiveCounterGreetingMaintainsEyeContactAcrossTheShopCounter() throws {
    let shop = try XCTUnwrap(CityInteriors.rooms.first { $0.id == "city.north-iron-market" })
    let customer = try XCTUnwrap(shop.shopper), seller = try XCTUnwrap(shop.seller)
    XCTAssertGreaterThan(simd_distance(customer,seller),2)
    var session = QuarterSession(try DistrictLayout.loadRegion())
    session.weather = QuarterWeather(seed:10)
    session.scene.player.position = customer
    let direction = seller - customer
    session.yaw = atan2(direction.x,-direction.y)
    session.facing = session.yaw
    session.advance(StreetSimulation.fixedStep)
    guard case .greetHousehold("aarti", _) = session.interaction else {
      return XCTFail("Aarti must be available at the assigned counter")
    }
    session.input.key(14,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(14,pressed:false)
    for _ in 0..<4 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNotNil(session.greetingEyes.fixation)
    session.scene.player.position = customer - simd_normalize(direction)*0.6
    for _ in 0..<12 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.greetingEyes.fixation)
  }

  func testShiftsChangeAtTheClockBoundaryRegardlessOfPathLength() {
    for resident in HouseholdLife.residents {
      let r = resident.routine
      guard r.duration > 0 else { continue }
      let start = (r.opens - 270 + 720).truncatingRemainder(dividingBy:720)
      let finish = (r.closes - 270 + 720).truncatingRemainder(dividingBy:720)
      let atDestination: HouseholdRoutine.Activity = r.errand == nil ? .atWork : .atErrand
      XCTAssertEqual(r.pose(daylightSeconds:start).activity,atDestination,r.person.id)
      XCTAssertEqual(r.pose(daylightSeconds:finish-0.01).activity,atDestination,r.person.id)
      XCTAssertEqual(r.pose(daylightSeconds:finish).activity,.goingHome,r.person.id)
      XCTAssertEqual(r.pose(daylightSeconds:finish+0.01).activity,.goingHome,r.person.id)
    }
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
