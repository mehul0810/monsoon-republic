import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class PhonePoseTests: XCTestCase {
  private func step(_ state: inout QuarterSession, _ frames: Int) {
    for _ in 0..<frames { state.advance(StreetSimulation.fixedStep) }
  }

  func testShoulderFramingApproachesThePhoneAndPreservesTheWideCamera() throws {
    var state = QuarterSession(try DistrictLayout.loadRegion(), phoneAvailable: true)
    state.scene.player.position = [-1, 34]
    state.yaw = .pi
    state.facing = .pi
    var idle = state
    state.input.key(35, pressed: true)
    step(&state, 90)
    step(&idle, 90)
    let close = QuarterViewpoint.follow(state, occluders: .empty)
    let initial = QuarterViewpoint.follow(idle, occluders: .empty)
    XCTAssertLessThan(simd_distance(close.eye, close.target), simd_distance(initial.eye, initial.target)*0.55)
    XCTAssertFalse(state.layout.pedestrianObstacles.contains { $0.contains([close.eye.x, close.eye.z]) })
    state.shoulderView = false
    idle.shoulderView = false
    let wide = QuarterViewpoint.follow(state, occluders: .empty)
    let previous = QuarterViewpoint.follow(idle, occluders: .empty)
    XCTAssertEqual(wide.eye, previous.eye)
    XCTAssertEqual(wide.target, previous.target)
  }

  func testHoldAndReleaseBlendThePhoneAndLookAtIt() throws {
    var state = QuarterSession(try DistrictLayout.loadRegion(),phoneAvailable:true)
    XCTAssertEqual(state.phonePoseWeight,0)
    XCTAssertFalse(state.phoneIsHeld)
    state.input.key(35,pressed:true)
    step(&state,12)
    XCTAssertGreaterThan(state.phonePoseWeight,0.1)
    XCTAssertLessThan(state.phonePoseWeight,1)
    step(&state,30)
    XCTAssertEqual(state.phonePoseWeight,1,accuracy:0.001)
    XCTAssertGreaterThan(state.phoneFraming,0.8)
    XCTAssertTrue(state.phoneIsHeld)
    XCTAssertLessThan(state.upperBody.headAngles.x,-0.15,"Look right toward the handset")
    XCTAssertGreaterThan(state.upperBody.headAngles.y,0.10,"Look down toward the handset")
    XCTAssertTrue(state.phoneReadout.hasPrefix(state.cityClock.display))
    XCTAssertTrue(state.phoneReadout.contains("Clear"))
    XCTAssertEqual(state.phoneWeatherCode,0)
    state.weather.advance(20)
    XCTAssertTrue(state.phoneReadout.contains("Cloudy"))
    XCTAssertEqual(state.phoneWeatherCode,1)
    state.weather.advance(4)
    XCTAssertTrue(state.phoneReadout.contains("Rain"))
    XCTAssertEqual(state.phoneWeatherCode,2)
    state.weather.advance(36)
    XCTAssertTrue(state.phoneReadout.contains("Heavy rain"))
    XCTAssertEqual(state.phoneWeatherCode,3)
    state.input.key(35,pressed:false)
    step(&state,5)
    XCTAssertGreaterThan(state.phonePoseWeight,0)
    XCTAssertLessThan(state.phonePoseWeight,1)
    step(&state,30)
    XCTAssertEqual(state.phonePoseWeight,0,accuracy:0.001)
    XCTAssertFalse(state.phoneIsHeld)
    step(&state,60)
    XCTAssertLessThan(abs(state.upperBody.headAngles.x),0.01)
    XCTAssertLessThan(abs(state.upperBody.headAngles.y),0.01)
  }

  func testMovementCrouchAndJumpTakePriorityAndRequireFreshPhonePress() throws {
    for interruption: UInt16 in [13,8,49] {
      var state = QuarterSession(try DistrictLayout.loadRegion(),phoneAvailable:true)
      state.input.key(35,pressed:true)
      step(&state,36)
      XCTAssertGreaterThan(state.phonePoseWeight,0.99)
      state.input.key(interruption,pressed:true)
      step(&state,18)
      XCTAssertEqual(state.phonePoseWeight,0,accuracy:0.001)
      XCTAssertFalse(state.phoneIsHeld)
      state.input.key(interruption,pressed:false)
      step(&state,80)
      XCTAssertEqual(state.phonePoseWeight,0,accuracy:0.001)
      state.input.key(35,pressed:false)
      state.input.key(35,pressed:true)
      step(&state,36)
      XCTAssertGreaterThan(state.phonePoseWeight,0.99)
    }
  }

  func testGreetingVehicleAndFocusLossClearThePhone() throws {
    var state = try IdrisPlaytestStart.session(DistrictLayout.loadRegion(),phoneAvailable:true)
    state.input.key(35,pressed:true)
    step(&state,36)
    XCTAssertGreaterThan(state.phonePoseWeight,0.99)
    state.input.key(14,pressed:true)
    step(&state,1)
    state.input.key(14,pressed:false)
    XCTAssertTrue(state.event.hasPrefix("Idris:"))
    XCTAssertEqual(state.phonePoseWeight,0)
    XCTAssertGreaterThan(state.phoneFraming,0)
    step(&state,30)
    XCTAssertGreaterThan(state.kavyaGreetingWeight,0.3)
    step(&state,100)
    XCTAssertEqual(state.phoneFraming,0)

    var driver = QuarterSession(try DistrictLayout.loadRegion(),phoneAvailable:true)
    driver.input.key(35,pressed:true)
    step(&driver,36)
    driver.scene.driving = true
    step(&driver,1)
    XCTAssertEqual(driver.phonePoseWeight,0)
    XCTAssertEqual(driver.phoneFraming,0)
    driver.scene.driving = false
    driver.input.key(35,pressed:false)
    driver.input.key(35,pressed:true)
    step(&driver,36)
    XCTAssertGreaterThan(driver.phonePoseWeight,0.99)
    driver.focusLost()
    XCTAssertEqual(driver.phonePoseWeight,0)
    XCTAssertEqual(driver.phoneFraming,0)
    XCTAssertFalse(driver.phoneIsHeld)
  }
  func testLegacyCastIgnoresPAndAcceptedGreetingCompletesBeforePhone() throws {
    var legacy = try IdrisPlaytestStart.session(DistrictLayout.loadRegion(),phoneAvailable:false)
    legacy.input.key(14,pressed:true)
    step(&legacy,1)
    legacy.input.key(14,pressed:false)
    step(&legacy,12)
    let wave = legacy.kavyaGreetingWeight
    XCTAssertGreaterThan(wave,0)
    legacy.input.key(35,pressed:true)
    step(&legacy,20)
    XCTAssertGreaterThan(legacy.kavyaGreetingWeight,wave)
    XCTAssertEqual(legacy.phonePoseWeight,0)
    XCTAssertFalse(legacy.phoneIsHeld)
    step(&legacy,150)
    XCTAssertEqual(legacy.phonePoseWeight,0)

    var photo = try IdrisPlaytestStart.session(DistrictLayout.loadRegion(),phoneAvailable:true)
    photo.input.key(14,pressed:true)
    step(&photo,1)
    photo.input.key(14,pressed:false)
    step(&photo,12)
    photo.input.key(35,pressed:true)
    step(&photo,20)
    XCTAssertGreaterThan(photo.kavyaGreetingWeight,0.5)
    XCTAssertGreaterThan(photo.idrisGreetingWeight,0.3)
    XCTAssertEqual(photo.phonePoseWeight,0)
    step(&photo,130)
    XCTAssertLessThan(photo.kavyaGreetingWeight,0.01)
    XCTAssertEqual(photo.phonePoseWeight,1,accuracy:0.001)
  }

}
