import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalLifeTests:XCTestCase {
  func testLiveRainChangesPersonalPaceWithoutMovingAnUnloadedActorOffSchedule() throws {
    let roster = RegionalResident.roster
    XCTAssertEqual(roster[0].age, 25)
    XCTAssertTrue(roster.allSatisfy { (18...50).contains($0.age) })
    XCTAssertEqual(Set(roster.map(\.wetReply)).count,roster.count)
    var weather = QuarterWeather(seed:10)
    weather.advance(32)
    let dt: Float = 1/60
    for i in 1..<roster.count {
      let actor = roster[i]
      var near = RegionalLife(), far = RegionalLife()
      for step in 1...120 {
        let time = Float(step)*dt
        _ = near.tick(dt,time:time,observer:actor.start,onFoot:false,blockers:[],weather:weather.consequences,live:true)
        _ = far.tick(dt,time:time,observer:step == 120 ? actor.start : .zero,onFoot:false,blockers:[],
                     weather:weather.consequences,live:true)
      }
      let local = try XCTUnwrap(near.local.first { $0.index == i })
      let returned = try XCTUnwrap(far.local.first { $0.index == i })
      XCTAssertEqual(local.pose.position,returned.pose.position)
      XCTAssertEqual(local.pose.velocity,returned.pose.velocity)
      XCTAssertEqual(near.encounters[i].delay,2*(1-actor.wetPace)*weather.rain,accuracy:0.0001)
      XCTAssertTrue(near.greet(i,time:2,rain:weather.rain).contains(actor.wetReply))
    }
  }

  func testSevenOriginalRegionalResidentsWalkClearSchedules() throws {
    let layout=try DistrictLayout.loadRegion()
    XCTAssertEqual(Set(RegionalResident.roster.map(\.name)).count,7)
    for r in RegionalResident.roster {
      for i in 0...100 {
        let p=r.start+(r.end-r.start)*Float(i)/100
        XCTAssertTrue(RegionalAtlas.passable(p,radius:0.3),r.name)
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p,margin:0.31) },r.name)
      }
    }
  }
  func testIdrisSlowsToRestAndStepsThroughBothTurnsWithoutSnapping() {
    let person = RegionalResident.roster[0]
    let duration = simd_distance(person.start, person.end) / person.speed
    let half = duration + person.dwell
    let dt: Float = 1 / 60
    for leg in 0..<2 {
      let depart = Float(leg) * half - person.phase
      let arrive = depart + duration
      let endpoint = leg == 0 ? person.end : person.start
      let beforeStop = person.scheduled(arrive - dt)
      XCTAssertLessThan(beforeStop.pace, 0.05)
      XCTAssertLessThan(simd_distance(beforeStop.position, endpoint), 0.001)
      XCTAssertLessThan(person.scheduled(depart + dt).pace, 0.05)
      let mid = person.scheduled(depart + half - 0.65)
      XCTAssertEqual(mid.position, endpoint)
      XCTAssertGreaterThan(mid.pace, 0.40)
      XCTAssertEqual(mid.turn, 1, accuracy: 0.001)
      var previous = person.scheduled(arrive + 0.02)
      var rotation: Float = 0
      for frame in 1...Int((person.dwell + 0.2) / dt) {
        let next = person.scheduled(arrive + 0.02 + Float(frame) * dt)
        let change = abs(atan2(sin(next.heading - previous.heading), cos(next.heading - previous.heading)))
        XCTAssertLessThan(change, 0.07)
        rotation += change
        previous = next
      }
      XCTAssertEqual(rotation, .pi, accuracy: 0.01)
    }
  }

  func testPhotoCastSurveyMotionUsesBoundedClipInputsWithoutMovingResident() throws {
    let person = RegionalResident.roster[0]
    var life = RegionalLife()
    _ = life.tick(1/60, time: 2, observer: person.start + [0,-4], onFoot: true, blockers: [])
    let before = try XCTUnwrap(life.local.first(where: { $0.index == 0 })?.pose)
    XCTAssertTrue(life.setPhotoCastSurveyMotion(index: 0, speed: 2.2, turn: 0, cycle: 0.25))
    let jog = try XCTUnwrap(life.local.first(where: { $0.index == 0 })?.pose)
    XCTAssertEqual(jog.position, before.position)
    XCTAssertEqual(jog.heading, before.heading)
    XCTAssertEqual(jog.pace, 1)
    XCTAssertEqual(simd_length(jog.velocity), 2.2, accuracy: 0.001)
    XCTAssertEqual(jog.cycle, 0.25)
    XCTAssertFalse(life.setPhotoCastSurveyMotion(index: 0, speed: 4.3, turn: 0, cycle: 0.25))
    XCTAssertEqual(life.local.first(where: { $0.index == 0 })?.pose.velocity, jog.velocity)
  }

  func testWalkCyclesTrackTravelAndGreetingTurnsStayContinuous() {
    for (index, actor) in RegionalResident.roster.enumerated() {
      let period = 2 * (simd_distance(actor.start,actor.end)/actor.speed + actor.dwell)
      let time: Float = period + 2 - actor.phase
      let first = actor.scheduled(time), next = actor.scheduled(time + 0.25)
      XCTAssertEqual((next.cycle-first.cycle)*actor.walkCycleDistance,
                     simd_distance(first.position,next.position), accuracy:0.001, actor.name)
      XCTAssertLessThan(next.cycle-first.cycle,0.35,actor.name)
      var life = RegionalLife()
      let forward = SIMD2(sin(first.heading),-cos(first.heading))
      let observer = first.position + SIMD2(-forward.y,forward.x) * 1.4
      _ = life.tick(1/60,time:time,observer:observer,onFoot:true,blockers:[])
      XCTAssertEqual(life.eligible,index,actor.name)
      _ = life.greet(index,time:time)
      var previous = first.heading
      for frame in 1...20 {
        _ = life.tick(1/60,time:time+Float(frame)/60,observer:observer,onFoot:true,blockers:[])
        guard let pose = life.local.first(where: { $0.index == index })?.pose else { return XCTFail(actor.name) }
        let change = atan2(sin(pose.heading-previous),cos(pose.heading-previous))
        XCTAssertLessThan(abs(change),0.065,actor.name)
        previous = pose.heading
      }
      XCTAssertGreaterThan(abs(atan2(sin(previous-first.heading),cos(previous-first.heading))),0.5,actor.name)
    }
  }

  func testEveryResidentReturnsToTheSameErrandAfterGreeting() {
    for (i,r) in RegionalResident.roster.enumerated() {
      var life=RegionalLife()
      let t:Float=1, p=r.scheduled(t), observer=p.position+SIMD2(sin(p.heading),-cos(p.heading))*1.45
      _=life.tick(1/60,time:t,observer:observer,onFoot:true,blockers:[])
      XCTAssertEqual(life.eligible,i)
      XCTAssertTrue(life.greet(i,time:t).hasPrefix(r.name+":"))
      for k in 1...240 {
        _=life.tick(1/60,time:t+Float(k)/60,observer:observer,onFoot:true,blockers:[])
      }
      XCTAssertGreaterThan(life.encounters[i].delay,0.5)
      _=life.tick(1/60,time:100,observer:[0,0],onFoot:true,blockers:[])
      XCTAssertTrue(life.local.isEmpty)
      let returning=r.scheduled(120-life.encounters[i].delay)
      _=life.tick(1/60,time:120,observer:returning.position+[3,2],onFoot:true,blockers:[])
      XCTAssertLessThan(simd_distance(life.local.first(where:{$0.index==i})!.pose.position,returning.position),0.01)
    }
  }
  func testVisibilityPassingAndCrowding() {
    let person=RegionalResident.roster[0], pose=person.scheduled(3)
    let f=SIMD2(sin(pose.heading),-cos(pose.heading)), point=pose.position+f
    let mid=(pose.position+point)/2
    var life=RegionalLife()
    _=life.tick(1/60,time:3,observer:point,onFoot:true,blockers:[Bounds(mid-[0.1,0.1],mid+[0.1,0.1])])
    XCTAssertNil(life.eligible)
    var lines=0
    for i in 0..<360 {
      let t=3+Float(i)/60, p=person.scheduled(t-life.encounters[0].delay)
      if life.tick(1/60,time:t,observer:p.position+f*0.9,onFoot:true,blockers:[]) != nil { lines+=1 }
    }
    XCTAssertEqual(lines,1)
    XCTAssertNil(life.eligible)
  }
}
