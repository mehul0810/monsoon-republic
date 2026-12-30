import AegisCore
import XCTest
import MonsoonWorld
@testable import MonsoonApplication

final class RegionalWeatherConsequenceTests: XCTestCase {
  func testLiveFrontIsContinuousAndReproducibleAcrossRainAndRecovery() throws {
    var day = QuarterWeather(seed: 10)
    XCTAssertEqual(day.rain, 0)
    var wetAfter = false
    var peaks = Set<Int>()
    var peak = 0
    for step in 1...4320 {
      let last = day
      day.advance(0.25)
      XCTAssertLessThan(abs(day.rain - last.rain), 0.04)
      XCTAssertLessThan(abs(day.wetness - last.wetness), 0.03)
      XCTAssertLessThan(abs(day.cover - last.cover), 0.04)
      XCTAssertEqual(day.consequences.puddleWetness, day.wetness)
      XCTAssertEqual(day.consequences.rainIntensity, day.rain)
      peak = max(peak, day.state.weather.rainPermille)
      if step % 720 == 0 { peaks.insert(peak); peak = 0 }
      if step == 32 * 4 { XCTAssertGreaterThan(day.rain, 0.95) }
      if step == 61 * 4 { wetAfter = day.rain == 0 && day.wetness > 0.7 }
      if step % 11 == 0 {
        var replay = QuarterWeather(seed: 10)
        replay.advance(Float(step) / 4)
        XCTAssertEqual(day.state, replay.state)
        XCTAssertEqual(day.cover, replay.cover)
      }
    }
    XCTAssertTrue(wetAfter)
    XCTAssertGreaterThan(peaks.count, 3)
    var second = QuarterWeather(seed: 63)
    second.advance(32)
    XCTAssertLessThan(second.rain, 0.65)
    let before = second.state
    for dt: Float in [.nan,.infinity,-1,0] { second.advance(dt) }
    XCTAssertEqual(second.state, before)
    second.advance(.greatestFiniteMagnitude)
    XCTAssertTrue((0...1).contains(second.rain))
    var session = QuarterSession(try DistrictLayout.loadRegion())
    XCTAssertNil(session.weather.seed)
    session.weather = QuarterWeather(seed: 10)
    let initial = session.weather.state
    session.weather.advance(32)
    session.input.reset = true
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.weather.seed, 10)
    XCTAssertEqual(session.weather.state, initial)
  }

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
