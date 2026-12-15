import AegisCore
import MonsoonWorld
import simd
import XCTest

@testable import MonsoonApplication

final class LivingStudyTests: XCTestCase {
  func testTrafficStopsResumesAndRecyclesOutsideTheQuarter() throws {
    let scene = QuarterSession(try DistrictLayout.loadQuarterFixture()).scene
    var life = AvenueLife()
    let start = life.cars
    let person = SIMD2<Float>(3.46,-30)
    func advance(_ dt: Float, _ pedestrians: [SIMD2<Float>]) {
      life.step(dt,scene:scene,walkers:pedestrians,rain:0,dusk:0,inside:false)
    }
    advance(.nan,[])
    advance(1,[])
    XCTAssertEqual(life.cars,start)
    for _ in 0..<1200 { advance(1/60,[person]) }
    XCTAssertTrue(life.cars[1].braking)
    XCTAssertLessThan(life.cars[1].speed,0.01)
    XCTAssertLessThan(life.cars[1].position.y,person.y-2.7)
    XCTAssertFalse(life.blocked(person,half:[0.48,0.48]))
    XCTAssertTrue(life.blocked(life.cars[1].position,half:[0.48,0.48]))
    var wraps = Set<Int>()
    for _ in 0..<7200 {
      let old = life.cars
      advance(1/60,[])
      for (i,c) in life.cars.enumerated() {
        if abs(c.position.y-old[i].position.y)>0.15 {
          XCTAssertGreaterThan(abs(old[i].position.y),365)
          XCTAssertGreaterThan(abs(c.position.y),365)
          wraps.insert(i)
        }
        XCTAssertTrue((0...8).contains(c.speed))
        XCTAssertTrue((0...2 * Float.pi).contains(c.wheel))
      }
      XCTAssertGreaterThan(simd_distance(life.cars[0].position,life.cars[1].position),4.4)
    }
    XCTAssertEqual(wraps,Set(start.indices))
    XCTAssertEqual(AvenueLife().cars,start)
  }

  func testPlantingMatchesCollisionAndLeavesEntranceClear() {
    for tree in DistrictPlanting.rainTrees + DistrictPlanting.palms {
      XCTAssertTrue(DistrictPlanting.blocked([tree.x,tree.z],half:[0.3,0.3]))
    }
    for z in DistrictPlanting.pots {
      XCTAssertTrue(DistrictPlanting.blocked([9.095,z],half:[0.3,0.3]))
      XCTAssertFalse(DistrictPlanting.blocked([8.55,z],half:[0.3,0.3]))
    }
    XCTAssertFalse(DistrictPlanting.blocked([9.095,7],half:[0.4,0.4]))
  }

  func testWalkerWaitsWhenPlanterDetourIsBlocked() {
    var walker = PavementWalker(adult:.amara,position:[8.93,11],northbound:true,speed:1.08)
    let car = Pose(position:[0,0])
    for _ in 0..<100 {
      walker.advance(1/60,player:nil,car:car,other:[8.275,walker.position.y],planting:true)
      XCTAssertFalse(DistrictPlanting.blocked(walker.position,half:[0.28,0.28]))
    }
    XCTAssertGreaterThan(walker.position.y,10.23)
    for _ in 0..<180 {
      walker.advance(1/60,player:nil,car:car,other:[0,0],planting:true)
      XCTAssertFalse(DistrictPlanting.blocked(walker.position,half:[0.28,0.28]))
    }
    XCTAssertLessThan(walker.position.y,9)
  }

  func testRainSlowsTrafficAndExposureAdaptsAtFixedTicks() throws {
    let scene = QuarterSession(try DistrictLayout.loadQuarterFixture()).scene
    var wet = AvenueLife(), dry = AvenueLife()
    for _ in 0..<360 {
      let before = try XCTUnwrap(wet.exposure).stops
      wet.step(1/60,scene:scene,walkers:[],rain:1,dusk:1,inside:false)
      dry.step(1/60,scene:scene,walkers:[],rain:0,dusk:0,inside:false)
      XCTAssertLessThanOrEqual(abs(try XCTUnwrap(wet.exposure).stops-before),2.21/60)
    }
    XCTAssertLessThan(wet.cars[0].speed,dry.cars[0].speed)
    XCTAssertGreaterThan(try XCTUnwrap(wet.exposure).stops,try XCTUnwrap(dry.exposure).stops)
  }

  func testTrafficMixIsStereoBoundedAndRepeatable() throws {
    let state = QuarterSession(try DistrictLayout.loadQuarterFixture())
    var a = TeaSound(living:true), b = TeaSound(living:true), control = TeaSound(living:false)
    for _ in 0..<8 {
      let block = try a.block(state)
      XCTAssertEqual(block.count,800)
      XCTAssertEqual(block,try b.block(state))
      XCTAssertNotEqual(block,try control.block(state))
      XCTAssertTrue(block.allSatisfy { abs(Int($0)) < 32767 })
      XCTAssertTrue(stride(from:0,to:block.count,by:2).contains { block[$0] != block[$0+1] })
    }
  }
}
