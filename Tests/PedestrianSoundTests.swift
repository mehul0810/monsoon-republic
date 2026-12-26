import AegisCore
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class PedestrianSoundTests: XCTestCase {
  private func record(_ list: inout RegionalFootfalls, x: Float, wet: Float = 0) {
    var motion = RegionalLocomotion()
    for z: Float in [0,0.03] {
      _ = motion.advance(root:Pose(position:[x,z],heading:0), seconds:1/60,
        cycleDistance:1.2, seedCycle:0.49, idleOffset:0, expectedWeight:1)
    }
    XCTAssertTrue(motion.stepped)
    list.record(&motion, actor:"walker.\(x)", at:[x,0.03], wetness:wet, seed:9)
  }

  func testContactAdmissionAndSpatialPlayback() throws {
    let layout = try DistrictLayout.loadRegion()
    func strike(_ x: Float, wet: Float) -> [SIMD2<Float>] {
      var list = RegionalFootfalls()
      record(&list,x:x,wet:wet)
      var sound = PedestrianSound()
      func pull() -> [SIMD2<Float>] {
        var result = Array(repeating:SIMD2<Float>.zero,count:400)
        sound.mix(list, listener:.zero, right:[1,0,0], layout:layout, audible:true, into:&result)
        return result
      }
      let first = pull()
      XCTAssertEqual(sound.voices,1)
      XCTAssertEqual(sound.residentBytes,122880)
      for _ in 0..<5 { _ = pull() }
      XCTAssertTrue(pull().allSatisfy { $0 == .zero })
      XCTAssertEqual(sound.voices,0)
      return first
    }
    let dry = strike(2, wet:0)
    XCTAssertNotEqual(dry,strike(2,wet:1))
    XCTAssertEqual(dry,strike(2,wet:0))
    XCTAssertGreaterThan(dry.reduce(Float(0)) { $0+abs($1.y) },dry.reduce(Float(0)) { $0+abs($1.x) })
    XCTAssertEqual(dry.map { $0.y },strike(-2,wet:0).map { $0.x })
  }

  func testBoundsAndRetirement() throws {
    var list = RegionalFootfalls()
    for i in 1...6 { record(&list,x:Float(i)) }
    XCTAssertEqual(list.events.map { $0.cue.id },[3,4,5,6])
    var sound = PedestrianSound()
    let layout = try DistrictLayout.loadRegion()
    var mix = Array(repeating:SIMD2<Float>.zero,count:400)
    sound.mix(list,listener:.zero,right:[1,0,0],layout:layout,audible:true,into:&mix)
    XCTAssertEqual(sound.voices,4)
    list.advance(0.11,audible:true)
    XCTAssertTrue(list.events.isEmpty)
    sound.mix(list,listener:.zero,right:[1,0,0],layout:layout,audible:false,into:&mix)
    XCTAssertEqual(sound.voices,0)
  }

  func testShopStepsUseDevAtTheDoorAndOnReturn() {
    var dev = TeaResident(), list = RegionalFootfalls()
    var directions = Set<String>()
    for _ in 0..<1100 {
      let before = dev.position
      dev.advance(1/60,player:[11,6.5],onFoot:true,smoothLocomotion:true)
      list.advance(1/60,audible:true)
      list.shopStep(dev,working:true,audible:true,dt:1/60)
      if let event = list.events.last, event.age == 0 {
        XCTAssertEqual(event.actor,"tea.dev")
        XCTAssertEqual(event.cue.center,dev.position)
        XCTAssertNotEqual(before,dev.position)
        directions.insert(dev.position.x < before.x ? "out" : "back")
      }
    }
    XCTAssertEqual(directions,["out","back"])
  }

  func testWetShoesCarryAcrossAudibleBoundaryWithoutReplayingDistantStep() throws {
    var motion = RegionalLocomotion(), list = RegionalFootfalls()
    var strikes = 0
    for i in 0..<60 {
      let p = SIMD2<Float>(8.1-Float(i)*0.025,0)
      _ = motion.advance(root:Pose(position:p,heading:0),seconds:1/60,
        cycleDistance:1.2,seedCycle:0.49,idleOffset:0,expectedWeight:1)
      guard motion.stepped else { continue }
      let near = p.x <= 8
      list.record(&motion,actor:"visitor",at:p,wetness:near ? 0 : 1,seed:3,audible:near)
      strikes += 1
      if strikes == 1 { XCTAssertTrue(list.events.isEmpty) }
      if strikes == 2 { break }
    }
    XCTAssertEqual(list.events.count,1)
    let cue = try XCTUnwrap(list.events.first?.cue)
    XCTAssertEqual(cue.id,2)
    XCTAssertGreaterThan(cue.wetness,0.25)
  }

  func testWaitTurnAndTeleportDoNotCreateSteps() {
    var motion = RegionalLocomotion()
    for i in 0..<90 {
      _ = motion.advance(root:Pose(position:[i < 45 ? 0 : 25,0],heading:i > 15 ? 2 : 0),
        seconds:1/60,cycleDistance:1.2,seedCycle:0.499,idleOffset:0,expectedWeight:1)
      XCTAssertFalse(motion.stepped)
    }
  }

  func testMeiWalkReachesLiveMixAndClearsOnFocusLossAndReset() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.scene.player.position = [5,-2]
    for _ in 0..<150 {
      s.advance(1/60)
      if s.footfalls.events.contains(where: { $0.actor == "street.mei" }) { break }
    }
    XCTAssertTrue(s.footfalls.events.contains { $0.actor == "street.mei" })
    XCTAssertNil(s.teaStudy.latest)
    XCTAssertEqual(s.weather.rain,0)
    var mixer = TeaSound(living:false)
    XCTAssertTrue(try mixer.block(s).contains { $0 != 0 })
    var reset = s
    reset.input.reset = true
    reset.advance(1/60)
    XCTAssertTrue(reset.footfalls.events.isEmpty)
    s.focusLost()
    XCTAssertTrue(s.footfalls.events.isEmpty)
  }
}
