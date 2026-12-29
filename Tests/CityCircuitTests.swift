import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class CityCircuitTests: XCTestCase {
  func testClosedRoutesKeepWheelsOnRoadAndClearParkedVehicles() throws {
    let obstacles = try DistrictLayout.loadRegion().buildings + QuarterLandmarks.parking
    for side: Float in [-1,1] {
      var previous = CityCircuit.sample(0,side:side).pose
      for s in stride(from:Float(0),to:CityCircuit.length,by:0.25) {
        let car = CityCircuit.sample(s,side:side).pose
        let half = CityCircuit.extent(car.forward)
        XCTAssertLessThanOrEqual(simd_distance(car.position,previous.position),0.251)
        XCTAssertGreaterThan(simd_dot(previous.forward,car.forward),0.998)
        previous = car
        for b in obstacles where car.position.x+half.x >= b.lower.x && car.position.x-half.x <= b.upper.x {
          XCTAssertTrue(car.position.y+half.y < b.lower.y || car.position.y-half.y > b.upper.y,
                        "Conflict at \(car.position) with \(b.lower) to \(b.upper)")
        }
        let f = car.forward
        for x: Float in [-0.793,0.793] {
          for z: Float in [-1.26,1.26] {
            let p = car.position+f*z+SIMD2(-f.y,f.x)*x
            XCTAssertEqual(QuarterSession.floor(at:p),0.038,accuracy:0.001)
          }
        }
      }
      XCTAssertLessThan(simd_distance(previous.position,CityCircuit.sample(0,side:side).pose.position),0.251)
    }
  }

  func testTrafficMakesMultipleLapsAndBrakesForAResident() throws {
    let scene = QuarterSession(try DistrictLayout.loadRegion()).scene
    let person = SIMD2<Float>(3.65,-63)
    var traffic = AvenueLife(regional:true)
    let start = traffic.cars
    XCTAssertEqual(start.count,12)
    for side: Float in [-1,1] {
      let offsets = start.filter { $0.direction == side }.compactMap(\.progress).sorted()
      XCTAssertEqual(offsets.count,6)
      let wrapped = offsets.dropFirst() + [CityCircuit.length + (offsets.first ?? 0)]
      for (a,b) in zip(offsets,wrapped) {
        XCTAssertGreaterThan(b-a,80)
        XCTAssertLessThan(b-a,250)
      }
    }
    var laps = [Int](repeating:0,count:start.count)
    var leastSeparation: Float = .infinity
    var highestLateral: Float = 0
    for tick in 0..<(60*375) {
      let previous = traffic.cars
      traffic.step(1/60,scene:scene,walkers:tick<600 ? [person] : [],rain:0.6,dusk:0,inside:false)
      if tick < 600 { XCTAssertFalse(traffic.blocked(person,half:[0.30,0.30])) }
      if tick == 590 {
        XCTAssertTrue(traffic.cars[0].braking)
        XCTAssertLessThan(traffic.cars[0].speed,0.01)
      }
      for (i,car) in traffic.cars.enumerated() {
        if (car.progress ?? 0) < (previous[i].progress ?? 0) { laps[i] += 1 }
        if car.steering != 0 {
          highestLateral = max(highestLateral,abs(tan(car.steering))*car.speed*car.speed/QuarterSession.axle)
        }
        for j in 0..<i {
          leastSeparation = min(leastSeparation,simd_distance(car.position,traffic.cars[j].position))
        }
      }
    }
    XCTAssertTrue(laps.allSatisfy { $0 >= 2 })
    XCTAssertLessThan(highestLateral,3.2)
    XCTAssertGreaterThan(leastSeparation,4.8)
    XCTAssertEqual(AvenueLife(regional:true).cars,start)
  }


  func testEntryAndExitKeepActualDoorSwingClearOfApproachingTraffic() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.scene.car = Pose(position:[5.73,-62],heading:.pi)
    s.scene.player = Pose(position:[4.25,-62],heading:.pi)
    s.yaw = .pi
    for entering in [true,false] {
      s.input.key(14,pressed:true)
      var steps = 0
      for _ in 0..<240 {
        s.advance(StreetSimulation.fixedStep)
        s.input.key(14,pressed:false)
        guard let change = s.transfer else { break }
        steps += 1
        let sweep = CityCircuit.doorSweep(car:s.scene.car,outside:change.outside)
        XCTAssertFalse(s.avenue.blocked((sweep.lower+sweep.upper)*0.5,half:(sweep.upper-sweep.lower)*0.5))
        if let entry = change.entry {
          let pose = entry.frame(change.progress)
          let f = s.scene.car.forward, side = SIMD2(-f.y,f.x)
          for p in [pose.root,DriverEntry.swungHandle(pose.door)] {
            let at = s.scene.car.position + side*p.x - f*p.z
            XCTAssertTrue(sweep.contains(at))
            XCTAssertFalse(s.avenue.cars.contains { $0.covers(at,radius:0.22) })
          }
        }
      }
      XCTAssertGreaterThan(steps,40)
      XCTAssertEqual(s.scene.driving,entering)
      XCTAssertNil(s.transfer)
    }
  }

  func testMovingVehiclesShortenTheFollowArmOnlyAtRoofHeight() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.scene.player = Pose(position:[3.65,-65.20],heading:.pi)
    s.yaw = .pi
    s.pitch = 0
    s.zoomScale = 1
    let car = s.avenue.cars[0]
    for near in [true,false] {
      s.shoulderView = near
      let view = QuarterViewpoint.follow(s,occluders:.empty)
      XCTAssertFalse(car.covers([view.eye.x,view.eye.z],radius:0.1))
      XCTAssertGreaterThan(simd_distance(view.target,view.eye),0.35)
      let from = V3(3.65,2.0,-65.20), above = V3(3.65,2.8,-69)
      XCTAssertEqual(s.avenue.trafficEye(anchor:s.scene.player.position,target:from,eye:above,blockers:[]),above)
    }
  }

  func testBothHandsReachTheActualSteeringRimInEveryDriverRig() throws {
    let path = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let file = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:path,motionURL:file,useHighFidelityHero:false)
    for name in ["kavya"] + (0..<CityCircuit.commuterCount).map(CityCircuit.driver) {
      let actor = try XCTUnwrap(cast.actors[name])
      for i in -5...5 {
        let steering = QuarterSession.lowSpeedSteeringLock * Float(i) / 5
        let driver = try XCTUnwrap(CommuterSeat(actor.motion,steering:steering))
        let globals = try XCTUnwrap(actor.motion.skeleton.globalMatrices(for:driver.pose))
        let turn = DriverSteeringPose(frontWheelAngle:steering).transform
        for (side,joint) in [28,43].enumerated() {
          let v = globals[joint].columns.3
          let p = V3(v.x,v.y,v.z) - driver.pelvis
          let hand = DriverEntry.seat + V3(-p.x,p.y,-p.z)
          let target = turn * V4(DriverSteeringPose.center + V3(side==0 ? -0.1735 : 0.1735,0,0),1)
          XCTAssertLessThan(simd_distance(V4(hand,1),target),0.001,name)
        }
      }
    }
  }

  func testAdditionalCommuterIsAudibleOutsideTheOriginalMotorPool() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    try XCTSkipUnless(!DenseCoast.enabled && ProcessInfo.processInfo.environment["MR_AVENUE_TRAFFIC"] != "0",
                      "Requires the regional traffic simulation")
    let extra = try XCTUnwrap(s.avenue.cars.dropFirst(8).first)
    s.scene.player.position = extra.position + [4,0]
    s.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(s.avenue.cars.prefix(8).allSatisfy {
      simd_distance($0.position,s.scene.player.position)>58
    })
    var live = TeaSound(), quiet = TeaSound(living:false)
    XCTAssertNotEqual(try live.block(s),try quiet.block(s))
  }

  func testLiveTrafficAndAudioStayOutOfTheReferenceRoute() throws {
    let reference = QuarterSession(try DistrictLayout.loadQuarterFixture())
    XCTAssertFalse(reference.avenue.isRegional)
    let s = QuarterSession(try DistrictLayout.loadRegion())
    XCTAssertTrue(s.avenue.isRegional)
    var live = TeaSound(), quiet = TeaSound(living:false)
    XCTAssertNotEqual(try live.block(s),try quiet.block(s))
    var replay = TeaSound(), control = TeaSound(living:false)
    XCTAssertEqual(try replay.block(s,referenceRoute:true),try control.block(s,referenceRoute:true))
  }
}
