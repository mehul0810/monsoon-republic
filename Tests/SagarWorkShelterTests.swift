import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SagarWorkShelterTests: XCTestCase {
  func testStormHoldsAfterTurnGreetingAndRouteRecovery() throws {
    let resident = RegionalResident.roster[0]
    var state = QuarterSession(try DistrictLayout.loadRegion())
    state.scene.player.position = resident.end + [0,-1.5]
    state.time = simd_distance(resident.start,resident.end)/resident.speed + resident.dwell - resident.phase - 1.4
    state.weather.advance(43)
    for _ in 0..<180 { state.advance(1/60) }
    XCTAssertNotNil(state.regionalLife.encounters[0].shelteredRouteTime)
    XCTAssertEqual(state.regionalLife.local.first?.pose.position,resident.end)
    XCTAssertEqual(state.regionalLife.local.first?.pose.velocity,.zero)
    state.input.key(14,pressed:true)
    state.advance(1/60)
    state.input.key(14,pressed:false)
    XCTAssertTrue(state.event.contains("bollards"),state.event)
    // Rain ends during the greeting. Finish speaking before departing.
    let held = try XCTUnwrap(state.regionalLife.encounters[0].shelteredRouteTime)
    state.weather.advance(60)
    state.advance(1/60)
    XCTAssertEqual(state.time-state.regionalLife.encounters[0].delay,held,accuracy:0.0001)
    for _ in 0..<89 { state.advance(1/60) }
    XCTAssertNil(state.regionalLife.encounters[0].shelteredRouteTime)
    XCTAssertLessThan(simd_distance(try XCTUnwrap(state.regionalLife.local.first).pose.position,resident.end),0.01)
    var previous = resident.end
    for _ in 0..<240 {
      state.advance(1/60)
      let now = try XCTUnwrap(state.regionalLife.local.first).pose.position
      XCTAssertLessThan(simd_distance(previous,now),0.022)
      previous = now
    }
    XCTAssertGreaterThan(simd_distance(previous,resident.end),1)
    state.input.reset = true
    state.advance(1/60)
    XCTAssertEqual(state.regionalLife.encounters[0].delay,0)
    XCTAssertNil(state.regionalLife.encounters[0].shelteredRouteTime)
  }

  func testGreetingAcrossDepartureStillReachesShelterWhenStreamedOut() {
    var life = RegionalLife()
    var weather = QuarterWeather()
    weather.advance(50)
    let end = RegionalResident.roster[0].end
    _ = life.tick(1/60,time:18,observer:end+[0,-1.5],onFoot:true,blockers:[],weather:weather.consequences)
    XCTAssertEqual(life.eligible,0)
    _ = life.greet(0,time:18)
    for i in 1...420 {
      _ = life.tick(1/60,time:18+Float(i)/60,observer:.zero,onFoot:true,blockers:[],weather:weather.consequences)
    }
    XCTAssertNotNil(life.encounters[0].shelteredRouteTime)
  }

  func testStormWaitSurvivesStreamingAndIgnoresUncoveredRoutes() throws {
    var near = RegionalLife(), far = RegionalLife(), dry = RegionalLife()
    var weather = QuarterWeather()
    weather.advance(50)
    let end = RegionalResident.roster[0].end
    for tick in 1...1800 {
      let time = Float(tick)/60
      let observer = end + [0,-5]
      _ = near.tick(1/60,time:time,observer:observer,onFoot:true,blockers:[],weather:weather.consequences)
      _ = far.tick(1/60,time:time,observer:tick < 1799 ? .zero : observer,onFoot:true,blockers:[],weather:weather.consequences)
      _ = dry.tick(1/60,time:time,observer:observer,onFoot:true,blockers:[])
    }
    XCTAssertEqual(near.local.first?.pose.position,end)
    XCTAssertEqual(far.local.first?.pose.position,end)
    XCTAssertEqual(near.encounters[0].delay,far.encounters[0].delay)
    XCTAssertGreaterThan(near.encounters[0].delay,10)
    XCTAssertTrue(near.encounters.dropFirst().allSatisfy { $0.delay == 0 })
    XCTAssertEqual(dry.encounters[0].delay,0)
    XCTAssertGreaterThan(simd_distance(try XCTUnwrap(dry.local.first).pose.position,end),8)
  }

  func testIdrisRouteAndVisitorApproachClearTheGroundedSupports() throws {
    let layout = try DistrictLayout.loadRegion()
    let resident = RegionalResident.roster[0]
    XCTAssertEqual(resident.name,"Idris")
    XCTAssertTrue(SagarWorkShelter.roof.contains(resident.end))
    XCTAssertFalse(SagarWorkShelter.roof.contains(resident.start))
    for obstacle in SagarWorkShelter.obstacles {
      XCTAssertTrue(layout.buildings.contains(obstacle))
    }
    for i in 0...160 {
      let point = simd_mix(resident.start,resident.end,SIMD2<Float>(repeating:Float(i)/160))
      XCTAssertTrue(RegionalAtlas.passable(point,radius:0.3))
      XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(point,margin:0.31) })
    }
    // A player can approach from the quay side and greet Idris without crossing the windbreak.
    for i in 0...60 {
      let point = resident.end + SIMD2<Float>(0,-Float(i)/20)
      XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(point,margin:0.31) })
    }
    var mesh = QuarterStreetscape()
    mesh.sagarWorkShelter()
    let vertices = mesh.batches.values.flatMap { $0 }
    let boards = try XCTUnwrap(mesh.batches[.wood])
    XCTAssertEqual(boards.count,6*36)
    XCTAssertTrue(boards.allSatisfy {
      SagarWorkShelter.windbreak.contains([$0.p.x,$0.p.z],margin:0.001)
    })
    let bands = try XCTUnwrap(mesh.batches[.painted])
    XCTAssertEqual(bands.count,SagarWorkShelter.posts.count*2*36)
    XCTAssertTrue(bands.allSatisfy { v in
      SagarWorkShelter.posts.contains { $0.contains([v.p.x,v.p.z]) }
    })
    let roof = SagarWorkShelter.roof
    var drainage = QuarterStreetscape()
    drainage.sagarGutter()
    let gutter = try XCTUnwrap(drainage.batches[.metal])
    XCTAssertEqual(gutter.count,19*36)
    XCTAssertTrue(gutter.allSatisfy { $0.p.y >= SagarWorkShelter.lowRoof-0.10 })
    XCTAssertTrue(gutter.allSatisfy {
      roof.contains([$0.p.x,$0.p.z],margin:0.001) && $0.p.y <= SagarWorkShelter.highRoof+0.10
    })
    XCTAssertGreaterThan(vertices.count,100)
    XCTAssertLessThan(vertices.count,4000)
    XCTAssertTrue(vertices.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite
      && $0.n.x.isFinite && $0.n.y.isFinite && $0.n.z.isFinite })
  }

  func testRealQuayRoofStopsRainExposureAndAllowsDrying() throws {
    let layout = try DistrictLayout.loadRegion()
    let resident = RegionalResident.roster[0]
    XCTAssertFalse(PhotoCastPreview.sheltered(resident.start,layout:layout))
    XCTAssertTrue(PhotoCastPreview.sheltered(resident.end,layout:layout))
    XCTAssertFalse(PhotoCastPreview.sheltered(resident.end,layout:try DistrictLayout.loadQuarter()))
    var climate = CastClimate()
    var weather = QuarterWeather()
    weather.advance(44)
    for _ in 0..<720 {
      climate.advance(weather:weather,covered:PhotoCastPreview.sheltered(resident.start,layout:layout),dt:1/60)
    }
    let wet = climate.moisture
    XCTAssertGreaterThan(wet,0.75)
    for _ in 0..<720 {
      climate.advance(weather:weather,covered:PhotoCastPreview.sheltered(resident.end,layout:layout),dt:1/60)
    }
    XCTAssertLessThan(climate.moisture,wet*0.5)
  }

  func testScheduledWorkerDriesDuringHisCoveredDwell() throws {
    let layout = try DistrictLayout.loadRegion()
    let resident = RegionalResident.roster[0]
    let duration = simd_distance(resident.start,resident.end)/resident.speed
    let arrival = duration-resident.phase+0.05
    var climate = CastClimate()
    var weather = QuarterWeather()
    weather.advance(44)
    for _ in 0..<720 {
      climate.advance(weather:weather,covered:false,dt:1/60)
    }
    let wet = climate.moisture
    var life = RegionalLife()
    var maximumTurnPace: Float = 0
    for frame in 0..<Int((resident.dwell-0.1)*60) {
      let time = arrival+Float(frame)/60
      _ = life.tick(1/60,time:time,observer:resident.end+[0,-3],onFoot:true,blockers:layout.pedestrianObstacles)
      let pose = try XCTUnwrap(life.local.first { $0.index == 0 }?.pose)
      XCTAssertEqual(pose.position,resident.end)
      XCTAssertEqual(pose.velocity,.zero)
      maximumTurnPace = max(maximumTurnPace,pose.pace)
      XCTAssertTrue(PhotoCastPreview.sheltered(pose.position,layout:layout))
      climate.advance(weather:weather,covered:PhotoCastPreview.sheltered(pose.position,layout:layout),dt:1/60)
    }
    XCTAssertGreaterThan(maximumTurnPace,0.2)
    XCTAssertLessThan(climate.moisture,wet*0.7)
  }

  func testCameraStaysBelowRoofWhenLookingUp() {
    let center = SagarWorkShelter.center
    let floor = RegionalAtlas.surface(center)
    let target = SIMD3<Float>(center.x,floor+1.2,center.y)
    let high = SIMD3<Float>(center.x-0.5,floor+4,center.y)
    let eye = FollowCamera.clearEye(anchor:center,target:target,eye:high,blockers:[],
                                    occluders:SagarWorkShelterView.cameraOccluders)
    XCTAssertLessThan(eye.y,SagarWorkShelter.lowRoof)
    XCTAssertGreaterThan(eye.y,target.y)
    let low = SIMD3<Float>(center.x-0.5,floor+1.8,center.y)
    XCTAssertEqual(FollowCamera.clearEye(anchor:center,target:target,eye:low,blockers:[],
                                        occluders:SagarWorkShelterView.cameraOccluders),low)
  }
}
