import AegisAssets
import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class ReleaseRouteTests: XCTestCase {
  func testAcceptedTicksAcrossCadencesAndStall() throws {
    let layout = try DistrictLayout.loadQuarter()
    var baseline = QuarterSession(layout)
    var slow = QuarterSession(layout)
    var fast = QuarterSession(layout)
    var stalled = QuarterSession(layout)
    let start = baseline.scene
    let step = StreetSimulation.fixedStep
    stalled.advance(-step)
    XCTAssertEqual(stalled.scene, start)
    for block in 0..<60 {
      let walking = block < 20 || block >= 40
      baseline.input.key(13, pressed: walking)
      slow.input.key(13, pressed: walking)
      fast.input.key(13, pressed: walking)
      stalled.input.key(13, pressed: walking)
      for _ in 0..<6 { baseline.advance(step) }
      for _ in 0..<3 { slow.advance(2 * step) }
      for _ in 0..<12 { fast.advance(step / 2) }
      if block == 10 {
        var clock = FixedStepClock()
        let result = clock.advance(elapsedSeconds: 0.5)
        XCTAssertEqual(result.fixedSteps, 6)
        XCTAssertEqual(result.frameClampDroppedSeconds, 0.4, accuracy: 1e-9)
        stalled.advance(0.5)
      } else {
        for _ in 0..<6 { stalled.advance(step) }
      }
      XCTAssertEqual(slow.scene, baseline.scene)
      XCTAssertEqual(fast.scene, baseline.scene)
      XCTAssertEqual(stalled.scene, baseline.scene)
      if block == 1 { XCTAssertNotEqual(baseline.scene.player.position, start.player.position) }
    }
  }

  func testShippedRockPacksRecoverAfterTruncation() throws {
    for name in ["kesar-rock-a", "kesar-rock-b"] {
      let url = try DistrictDecoration.quarterResource(name, extension: "agmesh")
      let reference = try StaticMeshPack.read(from: url)
      let bytes = try Data(contentsOf: url)
      XCTAssertThrowsError(try StaticMeshPack.decode(Data(bytes.dropLast())))
      let recovered = try StaticMeshPack.decode(bytes)
      XCTAssertFalse(recovered.indices.isEmpty)
      XCTAssertEqual(recovered.indices, reference.indices)
      XCTAssertEqual(recovered.vertices.map(\.position), reference.vertices.map(\.position))
    }
  }
}
