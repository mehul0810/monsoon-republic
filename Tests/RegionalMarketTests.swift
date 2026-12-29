import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalMarketTests: XCTestCase {
  func testPromenadeAndObstacles() throws {
    typealias Market = RegionalAtlas.CoastMarket
    XCTAssertEqual(Market.bays.count,8)
    let layout = try DistrictLayout.loadRegion()
    if Market.enabled {
      XCTAssertEqual(Market.obstacles.count,Market.showcase ? 24 : 16)
      for block in Market.obstacles {
        XCTAssertTrue(layout.buildings.contains { $0.lower == block.lower && $0.upper == block.upper })
      }
      var state = QuarterSession(layout)
      state.scene.player.position = [Market.showcase ? 1156 : 1167,280]
      state.look(dx:(Float.pi-state.yaw)/0.0028,dy:0)
      let camera = QuarterViewpoint.follow(state,occluders:.empty)
      XCTAssertGreaterThan(camera.eye.z,Market.front)
    }
    for x in Market.bays {
      for z in [Market.front-2,Market.planter] {
        if Market.openShops.contains(x) && z == Market.front-2 {
          XCTAssertTrue(RegionalAtlas.passable([x,z],radius:0.29))
          continue
        }
        XCTAssertEqual(Market.blocked([x,z],radius:0.29),Market.enabled)
        if Market.enabled { XCTAssertFalse(RegionalAtlas.passable([x,z],radius:0.29)) }
      }
      XCTAssertFalse(Market.blocked([x+5.5,Market.front],radius:0.29))
    }
    for i in 0...176 {
      let p = SIMD2<Float>(1140+Float(i)*0.5,283)
      XCTAssertTrue(RegionalAtlas.passable(p,radius:0.29),"Blocked at \(p)")
      XCTAssertTrue(RegionalAtlas.surface(p).isFinite)
    }
  }

  func testSurveyReachesTheFarEndOfTheMarketAtWalkingSpeed() throws {
    var walk = QuarterSession(try DistrictLayout.loadRegion())
    walk.scene.player.position = [1140,283]
    walk.look(dx:(Float.pi/2-walk.yaw)/0.0028,dy:0)
    walk.input.key(13,pressed:true)
    let interval = QuarterMotionQA.marketSampleTicks
    XCTAssertLessThanOrEqual(interval,90)
    var replay = walk
    var samples = 0
    for tick in 0..<(60*interval) {
      walk.advance(StreetSimulation.fixedStep)
      replay.advance(StreetSimulation.fixedStep)
      if tick.isMultiple(of:interval) {
        samples += 1
        XCTAssertEqual(QuarterMotionQA.marketState(walk),QuarterMotionQA.marketState(replay))
        if samples == 60 { XCTAssertGreaterThanOrEqual(walk.scene.player.position.x-1140,88) }
      }
    }
    XCTAssertEqual(samples,60)
    XCTAssertGreaterThanOrEqual(walk.scene.player.position.x-1140,88)
    XCTAssertEqual(walk.scene.player.position.y,283,accuracy:0.2)
  }

  func testWalkThroughMarketBothDirections() throws {
    let layout = try DistrictLayout.loadRegion()
    var session = QuarterSession(layout)
    session.scene.player.position = [1140,283]
    for x: Float in [1228,1140] {
      let target = SIMD2<Float>(x,283)
      session.input.key(13,pressed:true)
      // Budget for the actual regional walking pace and acceleration, while
      // retaining the same start, target, collision path and arrival tolerance.
      let tickBudget = Int(ceil(simd_distance(target, session.scene.player.position) / RegionalLocomotion.walkSpeed * 60)) + 120
      for _ in 0..<tickBudget {
        let delta = target-session.scene.player.position
        if simd_length(delta) < 0.13 { break }
        let angle = atan2(delta.x,-delta.y)-session.yaw
        session.look(dx:atan2(sin(angle),cos(angle))/0.0028,dy:0)
        session.advance(StreetSimulation.fixedStep)
      }
      session.input.key(13,pressed:false)
      XCTAssertLessThan(simd_distance(target,session.scene.player.position),0.18)
    }
  }

  func testPlayerCarStopsAtPlanterAndClearsGap() throws {
    let layout = try DistrictLayout.loadRegion()
    for x: Float in [1145,1150.5] {
      var driver = QuarterSession(layout)
      driver.scene.driving = true
      driver.scene.car = Pose(position:[x,291.3],heading:0)
      driver.input.key(13,pressed:true)
      for _ in 0..<78 { driver.advance(StreetSimulation.fixedStep) }
      driver.input.key(13,pressed:false)
      let z = driver.scene.car.position.y
      if RegionalAtlas.CoastMarket.enabled && x == 1145 {
        XCTAssertTrue((290.03...290.13).contains(z),"Stopped at \(z)")
        XCTAssertEqual(driver.scene.speed,0)
      } else {
        XCTAssertLessThan(z,289)
      }
    }
  }

  func testOwnedBaysAndFiniteGeometry() {
    var leaves = 0
    for id in RegionalAtlas.nearby([1184,283]) {
      var kit = QuarterStreetscape()
      kit.coastMarket(id)
      let vertices = kit.batches.values.flatMap { $0 }
      if id.z != 16 || (id.x != 20 && id.x != 21) {
        XCTAssertTrue(vertices.isEmpty)
      }
      XCTAssertLessThan(vertices.count,65000)
      XCTAssertTrue(vertices.allSatisfy { v in
        v.p.x.isFinite && v.p.y.isFinite && v.p.z.isFinite && abs(simd_length(v.n)-1)<0.001
      })
      let foliage = kit.batches[.districtLeaf,default:[]]
      XCTAssertTrue(foliage.allSatisfy {
        (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y) && $0.n.y > 0
      })
      leaves += foliage.count
    }
    XCTAssertEqual(leaves,8*18*10*2*6 + (RegionalAtlas.CoastMarket.detailed ? 8*2016 : 0))
  }
}
