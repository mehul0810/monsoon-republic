import XCTest
import MonsoonMissions
import simd
@testable import MonsoonApplication

final class HarbourSoundTests: XCTestCase {
  private func block(_ run: HarbourRun, _ sound: inout HarbourSound, _ point: SIMD2<Float>,
                     shelter: Float = 0) -> [SIMD2<Float>] {
    var samples = [SIMD2<Float>](repeating:.zero,count:TeaSound.rate/60)
    sound.mix(run,listener:point,right:[1,0,0],shelter:shelter,into:&samples)
    XCTAssertTrue(samples.allSatisfy { $0.x.isFinite && $0.y.isFinite && simd_length($0) <= 1 })
    return samples
  }

  private func energy(_ samples: [SIMD2<Float>]) -> SIMD2<Float> {
    samples.reduce(.zero) { $0 + $1 * $1 }
  }

  func testRopeFollowsTheActiveEndAndRingsOnlyOnRelease() {
    var run = HarbourRun()
    var audio = HarbourSound()
    let at = HarbourRun.Line.stern.bollard - [1,0.3]
    run.accept()
    run.handOver()
    XCTAssertEqual(energy(block(run,&audio,at)),.zero)
    for _ in 0..<36 { run.tick(1/60,holding:.stern) }
    let rasp = energy(block(run,&audio,at))
    XCTAssertGreaterThan(rasp.y,0.05)
    XCTAssertGreaterThan(rasp.y,rasp.x*3)
    run.interrupt()
    XCTAssertEqual(energy(block(run,&audio,at)),.zero)
    for _ in 0..<75 { run.tick(1/60,holding:.stern) }
    XCTAssertEqual(run.lastReleased,.stern)
    let slap = block(run,&audio,at)
    XCTAssertGreaterThan(energy(slap).y,0.1)
    for _ in 0..<36 { run.tick(1/60,holding:nil) }
    XCTAssertEqual(energy(block(run,&audio,at)),.zero)
  }

  func testDepartingMotorAndHornAreRepeatableSpatialAndFinite() {
    var run = HarbourRun()
    run.accept()
    run.handOver()
    for line in HarbourRun.Line.allCases {
      for _ in 0..<75 { run.tick(1/60,holding:line) }
    }
    for _ in 0..<45 { run.tick(1/60,holding:nil) }
    let at = HarbourRun.origin + [8,-13]
    var a = HarbourSound(), b = HarbourSound(), sheltered = HarbourSound()
    let horn = block(run,&a,at)
    let power = energy(horn)
    XCTAssertEqual(horn,block(run,&b,at))
    XCTAssertNotEqual(horn,block(run,&a,at))
    XCTAssertGreaterThan(power.x,0.008)
    XCTAssertGreaterThan(power.x,power.y*2)
    XCTAssertLessThan(energy(block(run,&sheltered,at,shelter:1)).x,power.x*0.1)
    XCTAssertEqual(energy(block(HarbourRun(),&a,at)),.zero)
    for _ in 0..<42 { run.tick(1/60,holding:nil) }
    XCTAssertEqual(energy(block(run,&b,at+[500,0])),.zero)
    for _ in 0..<3600 { run.tick(1/60,holding:nil) }
    XCTAssertEqual(energy(block(run,&a,at)),.zero)
  }
}
