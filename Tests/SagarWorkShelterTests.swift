import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SagarWorkShelterTests: XCTestCase {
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
