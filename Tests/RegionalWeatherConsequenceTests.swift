import AegisCore
import XCTest
@testable import MonsoonApplication

final class RegionalWeatherConsequenceTests: XCTestCase {
  func testWeatherAndGripShareAuthoredSurfaceState() {
    var weather=QuarterWeather()
    XCTAssertEqual(weather.consequences.tyreGripMultiplier,1)
    XCTAssertEqual(weather.consequences.rainAudioGain,0)
    weather.advance(60)
    XCTAssertEqual(weather.consequences.rainIntensity,weather.rain)
    XCTAssertEqual(weather.consequences.puddleWetness,weather.wetness)
    XCTAssertEqual(weather.consequences.tyreGripMultiplier,0.55,accuracy:0.001)
    let dry=QuarterSession.regionalVehicleDynamics(grip:1)
    let wet=QuarterSession.regionalVehicleDynamics(grip:weather.consequences.tyreGripMultiplier)
    XCTAssertLessThan(wet.forwardAcceleration,dry.forwardAcceleration)
    XCTAssertLessThan(wet.brakingAcceleration,dry.brakingAcceleration)
    XCTAssertEqual(wet.forwardSpeedLimit,dry.forwardSpeedLimit)
    let start=PlanarVehicleMotion.State(speed:10,directionDelay:0)!
    let dryStep=PlanarVehicleMotion.advance(start,throttle:-1,seconds:1/60,configuration:dry)!
    let wetStep=PlanarVehicleMotion.advance(start,throttle:-1,seconds:1/60,configuration:wet)!
    XCTAssertGreaterThan(wetStep.speed,dryStep.speed)
    weather.advance(43)
    XCTAssertEqual(weather.rain,0)
    XCTAssertGreaterThan(weather.consequences.rainAudioGain,0)
    XCTAssertLessThan(weather.consequences.tyreGripMultiplier,1)
    weather.advance(72)
    XCTAssertEqual(weather.consequences.puddleWetness,0)
    XCTAssertEqual(weather.consequences.tyreGripMultiplier,1)
    XCTAssertEqual(QuarterSession.regionalVehicleDynamics(grip:.nan),dry)
  }
}
