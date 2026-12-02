import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class BungalowTests: XCTestCase {
  func testHomeContainsRequestedRoomsAndWalkablePlot() {
    let layout = KavyaBungalow.layout
    XCTAssertTrue(layout.footprint.contains(layout.playerStart, margin: -0.28))
    XCTAssertEqual(KavyaBungalow.place(at:[45,-4]), "Living room")
    XCTAssertEqual(KavyaBungalow.place(at:[55,-4]), "Kitchen")
    XCTAssertEqual(KavyaBungalow.place(at:[45,4]), "Bedroom")
    XCTAssertEqual(KavyaBungalow.place(at:[55,4]), "Bathroom")
    XCTAssertEqual(KavyaBungalow.place(at:[50,-14]), "Front garden")
    XCTAssertEqual(KavyaBungalow.place(at:[50,12]), "Backyard")
    XCTAssertEqual(KavyaBungalow.bed.upper.x - KavyaBungalow.bed.lower.x, 2.05, accuracy: 0.001)
    XCTAssertGreaterThan(KavyaBungalow.bed.upper.y - KavyaBungalow.bed.lower.y, 2)
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.wardrobe))
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.toilet))
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.washbasin))
    XCTAssertTrue(KavyaBungalow.poolEdge.allSatisfy { layout.buildings.contains($0) })
  }

  func testPlayerCanWalkBetweenRoomsAndBothOutdoorAreas() throws {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    func walk(_ target: SIMD2<Float>, file: StaticString = #filePath, line: UInt = #line) {
      session.input.key(13, pressed:true)
      for _ in 0..<1600 {
        let delta = target - session.scene.player.position
        if simd_length(delta) < 0.20 { break }
        session.yaw = atan2(delta.x,-delta.y)
        session.advance(StreetSimulation.fixedStep)
      }
      session.input.key(13, pressed:false)
      for _ in 0..<15 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertLessThan(simd_distance(session.scene.player.position,target),0.30,
                        "walk blocked near \(session.scene.player.position) toward \(target)", file:file,line:line)
    }
    walk([50,-5])
    walk([46,-4.4])
    walk([50,-4.4])
    walk([53,-4.4])
    walk([50,-4.4])
    walk([50,3])
    walk([46,3])
    walk(KavyaBungalow.wardrobeApproach)
    walk([46,3])
    walk([50,3])
    walk([54,3])
    walk([50,3])
    walk([50,10])
    session.input.key(15, pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.scene.player.position,KavyaBungalow.start)
  }

  func testWallAndPoolEdgesPreventWalkingThrough() {
    func check(from: SIMD2<Float>, heading: Float, isBlocked: (SIMD2<Float>) -> Bool) {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
      session.scene.player.position = from
      session.yaw = heading
      session.input.key(13, pressed:true)
      for _ in 0..<400 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertTrue(isBlocked(session.scene.player.position), "unexpected position: \(session.scene.player.position)")
    }
    check(from:[45,-11], heading:.pi) { $0.y < -8.25 }
    check(from:[55,9], heading:.pi) { $0.y < 10.65 }
  }

  func testSceneGeometryIsBounded() {
    let scene = QuarterStreetscape.bungalow()
    XCTAssertFalse(scene.batches.isEmpty)
    let all = scene.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(all.count, 1000)
    XCTAssertLessThan(all.count, 100_000)
    XCTAssertTrue(all.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
  }
}
