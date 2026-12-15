import AegisCore
import MonsoonWorld
import simd
@testable import MonsoonApplication
import XCTest

final class TeaStudyTests: XCTestCase {
  func testBoundedFixtureGeometry() {
    var kit = QuarterStreetscape()
    kit.teaFixtures()
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(vertices.count, 0)
    XCTAssertLessThanOrEqual(vertices.count, 12000)
    XCTAssertEqual(vertices.count % 3, 0)
    for vertex in vertices {
      XCTAssertTrue((19.614...21.75).contains(vertex.p.x))
      XCTAssertTrue((0.1...2.53).contains(vertex.p.y))
      XCTAssertTrue((2.49...8.57).contains(vertex.p.z))
      XCTAssertEqual(simd_length(vertex.n), 1, accuracy: 0.0001)
    }
    print("Tea detail vertices", vertices.count)
  }

  func testWetFootStrikeOnlyOnceAndDrying() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    var study = TeaStudy()
    session.weather.advance(60)
    let root = session.scene.player
    func strike(_ x: Float, _ cycle: Float) {
      var pose = root
      pose.position = [x,7]
      session.gait = cycle * 2 * .pi
      let plant = QuarterFootPlant(root: pose, gait: QuarterGaitSample(session), lastPhase: 0)
      study.advance(1/60,weather:session.weather,left:plant,right:nil,player:pose.position,
                    resident:session.dev,dispensing:false,present:false)
    }
    strike(9,1)
    strike(10,2)
    strike(10,2)
    XCTAssertEqual(study.trail.marks.count,1)
    study.advance(80,weather:session.weather,left:nil,right:nil,player:.zero,
                  resident:session.dev,dispensing:false,present:false)
    XCTAssertTrue(study.trail.marks.isEmpty)
  }

  func testOutdoorMixAttenuatesAtCounter() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    session.weather.advance(60)
    func mix(_ x: Float) throws -> TeaSound {
      var sound = TeaSound()
      session.scene.player.position = [x,7]
      for _ in 0..<12 { try sound.append(session) }
      return sound
    }
    let a = try mix(8), b = try mix(19)
    XCTAssertEqual(try mix(8).wave(), a.wave())
    XCTAssertEqual(a.wave().count, 44 + 12*400*4)
    func energy(_ s: TeaSound) -> Double {
      s.pcm.withUnsafeBytes { raw in
        raw.bindMemory(to: Int16.self).reduce(0.0) { $0 + Double($1)*Double($1) }
      }
    }
    XCTAssertGreaterThan(energy(a),energy(b)*10)
    XCTAssertGreaterThan(energy(b),0)
  }

  func testSharedInputAcrossDryAndStormRoutes() throws {
    let layout = try DistrictLayout.loadQuarterFixture()
    func run(_ storm: Bool) throws -> [SIMD2<Float>] {
      var trace: [SIMD2<Float>] = []
      var peak = 0
      try QuarterMotionQA.replay(layout:layout,route:.through,storm:storm,eachStep: { state, _ in
        trace.append(state.scene.controlledPose.position)
        peak = max(peak,state.teaStudy.trail.marks.count)
      }) { state, name in
        if name == "restart" { XCTAssertTrue(state.teaStudy.trail.marks.isEmpty) }
        if name == "counter-study" { XCTAssertTrue(state.observingTea) }
      }
      if TeaStudy.enabled && storm { XCTAssertGreaterThan(peak,0) }
      XCTAssertLessThanOrEqual(peak,8)
      return trace
    }
    let dry = try run(false), wet = try run(true)
    XCTAssertFalse(dry.isEmpty)
    XCTAssertTrue(dry == wet)
    print("Matched fixed steps", dry.count)
  }
}
