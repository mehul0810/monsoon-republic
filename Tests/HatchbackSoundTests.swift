import AegisCore
import Foundation
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class HatchbackSoundTests: XCTestCase {
  func testPlayerEngineTracksControlsWeatherAndStoppedWheels() throws {
    var session = QuarterSession(try DistrictLayout.loadRegion())
    session.scene.driving = true
    let idle = try XCTUnwrap(HatchbackSound.telemetry(session))
    XCTAssertTrue(idle.running)
    XCTAssertEqual(idle.driveLoad, 0)
    XCTAssertEqual(idle.contacts.count, 4)
    session.input.key(13, pressed: true)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    let acceleration = try XCTUnwrap(HatchbackSound.telemetry(session))
    XCTAssertGreaterThan(acceleration.engineRPM, idle.engineRPM)
    XCTAssertGreaterThan(acceleration.driveLoad, 0)
    XCTAssertEqual(acceleration.groundSpeed, Double(abs(session.scene.speed)))
    XCTAssertTrue(acceleration.contacts.allSatisfy { $0.wetness == 0 })
    session.input.key(13, pressed: false)
    session.input.key(1, pressed: true)
    session.weather.advance(58)
    session.advance(StreetSimulation.fixedStep)
    let brake = try XCTUnwrap(HatchbackSound.telemetry(session))
    XCTAssertEqual(brake.driveLoad, 0)
    XCTAssertTrue(brake.contacts.allSatisfy { $0.wetness > 0.9 && $0.longitudinalSlip > 0 })
    session.scene.speed = 0
    let stopped = try XCTUnwrap(HatchbackSound.telemetry(session))
    XCTAssertTrue(stopped.contacts.allSatisfy { $0.longitudinalSlip == 0 && $0.lateralSlip == 0 })
    session.scene.speed = .nan
    XCTAssertNil(HatchbackSound.telemetry(session))
  }

  func testStereoPowerCoastWetAndExitEnvelopes() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    var a = HatchbackSound()
    func block(_ voice: inout HatchbackSound) -> [SIMD2<Float>] {
      var mix = Array(repeating: SIMD2<Float>.zero, count: TeaSound.rate / 60)
      voice.mix(s, into: &mix)
      return mix
    }
    func power(_ mix: [SIMD2<Float>]) -> Float {
      mix.reduce(0) { $0 + $1.x * $1.x + $1.y * $1.y } / Float(mix.count)
    }
    XCTAssertEqual(power(block(&a)), 0)
    s.scene.driving = true
    s.scene.speed = 11
    s.input.key(13, pressed: true)
    for _ in 0..<20 { _ = block(&a) }
    var wet = a
    let loaded = block(&a)
    XCTAssertGreaterThan(power(loaded), 0.001)
    XCTAssertLessThan(loaded.map { abs($0.x) }.max()!, 0.6)
    s.weather.advance(64)
    for _ in 0..<20 { _ = block(&wet) }
    let puddle = block(&wet)
    XCTAssertGreaterThan(power(puddle.map { SIMD2(repeating: $0.x - $0.y) }),
                         power(loaded.map { SIMD2(repeating: $0.x - $0.y) }))
    s.weather = QuarterWeather()
    s.input.key(13, pressed: false)
    for _ in 0..<20 { _ = block(&a) }
    let coast = block(&a)
    XCTAssertLessThan(power(coast), power(loaded))
    s.scene.driving = false
    s.scene.speed = 0
    XCTAssertGreaterThan(power(block(&a)), 0)
    for _ in 0..<60 { _ = block(&a) }
    XCTAssertEqual(power(block(&a)), 0)
  }

  func testLiveMixerStartsAtDriverHandoffAndKeepsReplaySeparate() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.scene.player.position = s.scene.car.position + [1.48, 0]
    s.input.key(14, pressed: true)
    s.advance(StreetSimulation.fixedStep)
    s.input.key(14, pressed: false)
    XCTAssertNotNil(s.transfer)
    var live = TeaSound(living: false)
    var reference = TeaSound(living: false)
    XCTAssertEqual(try live.block(s), try reference.block(s, referenceRoute: true))
    for _ in 0..<300 where s.transfer != nil { s.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(s.scene.driving)
    let audio = try live.block(s)
    XCTAssertNotEqual(audio, try reference.block(s, referenceRoute: true))
    XCTAssertFalse(audio.contains(Int16.max))
    XCTAssertTrue(live.pcm.isEmpty)
  }
}
