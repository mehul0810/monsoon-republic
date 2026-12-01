import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class SagarHarbourTests: XCTestCase {
  func testApproachGradeDeckAndWaterline() {
    var last = RegionalAtlas.surface([2175,369])
    for z in 370...439 {
      let p = SIMD2<Float>(2175,Float(z)), y = RegionalAtlas.surface(p)
      XCTAssertLessThan(abs(y-last),0.17)
      XCTAssertTrue(RegionalAtlas.passable(p,radius:0.3))
      if z >= 400 { XCTAssertEqual(y,RegionalAtlas.berthDeck,accuracy:0.002) }
      last = y
    }
    XCTAssertGreaterThan(RegionalAtlas.berthDeck-RegionalAtlas.waterLevel([2175,440]),2)
    XCTAssertFalse(RegionalAtlas.passable([2168,452.6],radius:0.28))
  }

  func testNormalArrivalExitAndQuayEdgeForWalkerAndDriver() throws {
    let layout = try DistrictLayout.loadRegion()
    var visited = Set<String>()
    try RegionalSurvey.harbourArrival(layout) { state, name in
      visited.insert(name)
      guard name == "quay-on-foot-day" else { return }
      var walker = state
      walker.yaw = .pi
      walker.input.key(13,pressed:true)
      for _ in 0..<350 { walker.advance(StreetSimulation.fixedStep) }
      XCTAssertGreaterThan(walker.scene.player.position.y,438.9)
      XCTAssertLessThan(walker.scene.player.position.y,RegionalAtlas.berthLip.lower.y)
    }
    let names = ["quay-driving","quay-on-foot","quay-low","quay-sector-before","quay-sector-after"]
    XCTAssertEqual(visited,Set(names.flatMap { [$0+"-day",$0+"-wet-dusk"] }))
    var driver=QuarterSession(layout)
    driver.scene.car=Pose(position:[2175,426],heading:.pi)
    driver.scene.driving=true
    driver.input.key(13,pressed:true)
    for _ in 0..<450 { driver.advance(StreetSimulation.fixedStep) }
    let nose=driver.scene.car.position.y+2.18
    XCTAssertLessThan(RegionalAtlas.berthLip.lower.y-nose,1.0, "braked or blocked within a metre of the coping")
    XCTAssertLessThanOrEqual(nose,RegionalAtlas.berthLip.lower.y)
    let cargo=RegionalAtlas.sites.filter { $0.kind == .transitShed || $0.kind == .freightStack }
    XCTAssertEqual(cargo.count,2)
    for site in cargo { XCTAssertTrue(layout.buildings.contains(site.bounds)) }
  }
}
