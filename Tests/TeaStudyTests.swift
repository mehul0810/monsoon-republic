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
    var upper = QuarterStreetscape()
    upper.serviceTransom(back: 21.75)
    let slats = upper.batches.values.flatMap { $0 }
    XCTAssertFalse(slats.isEmpty)
    XCTAssertTrue(slats.allSatisfy {
      (21.725...21.75).contains($0.p.x) && (2.46...3.22).contains($0.p.y) &&
      (2...9).contains($0.p.z) && simd_length($0.n).isFinite
    })
    XCTAssertLessThanOrEqual(vertices.count + slats.count, 12000)
    XCTAssertEqual(vertices.count % 3, 0)
    for vertex in vertices {
      XCTAssertTrue((19.614...21.75).contains(vertex.p.x))
      XCTAssertTrue((0.1...2.53).contains(vertex.p.y))
      XCTAssertTrue((2.49...8.57).contains(vertex.p.z))
      XCTAssertEqual(simd_length(vertex.n), 1, accuracy: 0.0001)
    }
    print("Tea detail vertices", vertices.count + slats.count)
  }

  func testBadgeFacesAisleAndClearsLever() throws {
    var kit = QuarterStreetscape()
    kit.urnBadge()
    let enamel = try XCTUnwrap(kit.batches[.painted])
    XCTAssertFalse(enamel.isEmpty)
    XCTAssertTrue(enamel.allSatisfy { $0.n.x < -0.9 && $0.n.z > 0.39 })
    for v in kit.batches.values.flatMap({ $0 }) {
      XCTAssertGreaterThan(v.p.z, 4.29)
      XCTAssertGreaterThan(v.p.x, 19.75)
      XCTAssertTrue((1.19...1.31).contains(v.p.y))
    }
  }

  func testFerrulesCloseAndClearTheMovingTap() throws {
    var kit = QuarterStreetscape()
    kit.urnTrim()
    let vertices = try XCTUnwrap(kit.batches[.metal])
    let stride = 9 * 6
    XCTAssertEqual(vertices.count, 2 * 48 * stride)
    guard vertices.count == 2 * 48 * stride else { return }
    for start in [0, 48 * stride] {
      for ring in 0..<9 {
        let first = start + ring * 6
        let last = first + 47 * stride
        XCTAssertEqual(vertices[first].p, vertices[last + 5].p)
        XCTAssertEqual(vertices[first + 1].p, vertices[last + 2].p)
      }
    }
    for v in vertices {
      XCTAssertGreaterThan(v.p.x, 19.75)
      XCTAssertTrue(v.p.y < 1.13 || v.p.y > 1.38)
    }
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
    var uniform = PlayUniform()
    study.apply(to:&uniform, player:.zero, resident:.zero, staffPresent:false)
    let mark = try XCTUnwrap(study.trail.marks.first)
    XCTAssertLessThanOrEqual(uniform.teaTrackBounds.x, mark.center.x-0.14)
    XCTAssertLessThanOrEqual(uniform.teaTrackBounds.y, mark.center.y-0.14)
    XCTAssertGreaterThanOrEqual(uniform.teaTrackBounds.z, mark.center.x+0.14)
    XCTAssertGreaterThanOrEqual(uniform.teaTrackBounds.w, mark.center.y+0.14)
    study.advance(80,weather:session.weather,left:nil,right:nil,player:.zero,
                  resident:session.dev,dispensing:false,present:false)
    XCTAssertTrue(study.trail.marks.isEmpty)
    study.apply(to:&uniform, player:.zero, resident:.zero, staffPresent:false)
    XCTAssertGreaterThan(uniform.teaTrackBounds.x, uniform.teaTrackBounds.z)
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
