import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalLifeTests:XCTestCase {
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
