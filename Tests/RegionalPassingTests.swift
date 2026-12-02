import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalPassingTests: XCTestCase {
  func testHeadOnShopperMovesAsideAndBothRemainClear() throws {
    let layout = try DistrictLayout.loadRegion()
    let worker = try XCTUnwrap(HouseholdLife.regionalResidents.first {
      $0.routine.person.id == "regional.sangam.courtyard-07.venu"
    })
    let routine = worker.routine
    let sample = try XCTUnwrap((0..<2880).map { Float($0)*0.25 }.first { time in
      let pose = routine.pose(daylightSeconds:time)
      return pose.activity == .goingOnErrand && simd_distance(pose.point,[768,-1271]) < 1.2
    })
    let pose = routine.pose(daylightSeconds:sample)
    let toward = SIMD2<Float>(sin(pose.heading),-cos(pose.heading))
    let side = SIMD2<Float>(-toward.y,toward.x)
    var session = QuarterSession(layout)
    session.daylightSeconds = sample
    session.scene.player.position = pose.point+toward*1.35
    session.yaw = atan2(-toward.x,toward.y)
    session.facing = session.yaw
    session.advance(StreetSimulation.fixedStep)
    session.input.key(13,pressed:true)
    var greatestOffset: Float = 0
    var previous: HouseholdRoutine.Pose?
    for _ in 0..<600 {
      session.advance(StreetSimulation.fixedStep)
      guard let actor = session.householdLife.local.first(where: { $0.routine.person.id == routine.person.id }) else {
        return XCTFail("Shopper disappeared while passing")
      }
      let p = actor.pose.point
      greatestOffset = max(greatestOffset,abs(simd_dot(p-pose.point,side)))
      XCTAssertGreaterThanOrEqual(simd_distance(p,session.scene.player.position),0.619)
      XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p,margin:0.28) })
      if let previous {
        let moved = simd_distance(previous.point,p)
        XCTAssertLessThan(moved,0.045)
        if actor.pose.activity == previous.activity, actor.pose.speed > 0 {
          let advance = (actor.pose.cycle - previous.cycle + 1).truncatingRemainder(dividingBy:1)
          XCTAssertEqual(advance,moved/routine.walkCycleDistance,accuracy:0.0002)
        }
      }
      previous = actor.pose
    }
    session.input.key(13,pressed:false)
    XCTAssertGreaterThan(greatestOffset,0.45)
    XCTAssertLessThan(simd_dot(session.scene.player.position-pose.point,toward),-1)
  }

  func testBlockedShoulderRejoinsAndCullClearsPassingState() throws {
    let resident = try XCTUnwrap(HouseholdLife.regionalResidents.first {
      $0.routine.person.id == "regional.sangam.courtyard-07.venu"
    })
    let routine = resident.routine
    let startTime = try XCTUnwrap((0..<2880).map { Float($0)*0.25 }.first { time in
      let pose = routine.pose(daylightSeconds:time)
      return pose.activity == .goingOnErrand && simd_distance(pose.point,[768,-1271]) < 1.2
    })
    let start = routine.pose(daylightSeconds:startTime)
    let direction = SIMD2<Float>(sin(start.heading),-cos(start.heading))
    let side = SIMD2<Float>(-direction.y,direction.x)
    let player = start.point+direction*1.3
    let dt = Float(StreetSimulation.fixedStep)
    var life = HouseholdLife()
    var time = startTime
    func update(_ player: SIMD2<Float>?, observer: SIMD2<Float>,
                blocked: Bool = false) {
      life.update(daylightSeconds:time,observer:observer,player:player,step:dt) { a,b,_ in
        !blocked || simd_dot(b-a,direction) < 0.002
      }
      time += dt
    }
    update(player,observer:start.point)
    for _ in 0..<70 { update(player,observer:start.point) }
    let displaced = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    XCTAssertGreaterThan(abs(simd_dot(displaced-start.point,side)),0.65)
    // Simulate a wall ahead on the shoulder. The lane remains clear.
    for _ in 0..<130 { update(nil,observer:start.point,blocked:true) }
    let rejoined = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    XCTAssertLessThan(abs(simd_dot(rejoined-start.point,side)),0.08)
    for _ in 0..<40 { update(nil,observer:start.point) }
    let resumed = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    XCTAssertGreaterThan(simd_dot(resumed-rejoined,direction),0.4)

    // Recreate a passing state, then cull its actor while the observer remains
    // within the larger coverage rectangle.
    let nextPlayer = resumed+direction*1.2
    for _ in 0..<40 { update(nextPlayer,observer:resumed) }
    let shifted = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    XCTAssertGreaterThan(abs(simd_dot(shifted-resumed,side)),0.25)
    let far = resident.coverage.lower - SIMD2<Float>(64,64)
    XCTAssertTrue(resident.coverage.contains(far,margin:65))
    XCTAssertGreaterThan(simd_distance(far,shifted),65)
    update(nil,observer:far)
    XCTAssertFalse(life.local.contains { $0.routine.person.id == routine.person.id })
    update(nil,observer:resumed)
    let reappeared = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    update(nil,observer:resumed)
    let after = try XCTUnwrap(life.local.first { $0.routine.person.id == routine.person.id }).pose.point
    XCTAssertLessThan(simd_distance(reappeared,after),0.045)
  }
}
