import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalFlyoverTests: XCTestCase {
  func testGroundReservationsAndClearance() throws {
    let line = RegionalFlyover.spine
    let piers = RegionalFlyover.obstacles
    if !RegionalAtlas.landscape {
      XCTAssertTrue(line.isEmpty && piers.isEmpty)
      return
    }
    XCTAssertEqual(line.count,81)
    XCTAssertEqual(piers.count,21)
    let layout = try DistrictLayout.loadRegion()
    for (number,bounds) in piers.enumerated() {
      let center = line[number*RegionalFlyover.supportInterval]
      XCTAssertTrue(bounds.contains(center))
      XCTAssertTrue(layout.pedestrianObstacles.contains(bounds))
      XCTAssertFalse(RegionalAtlas.passable(center,radius:0.3))
      XCTAssertTrue(RegionalFlyover.blocked(center,radius:0.3))
      XCTAssertGreaterThan(RegionalAtlas.carriageway(center).distance,20)
    }
    for i in 1..<line.count {
      let p = line[i-1], q = line[i]
      for j in 0..<8 {
        let sample = p+(q-p)*(Float(j)/8)
        XCTAssertTrue(RegionalFlyover.overlapsDeck(sample,radius:0))
        XCTAssertFalse(RegionalAtlas.sites.contains {
          $0.bounds.contains(sample,margin:RegionalFlyover.halfWidth+0.4)
        })
        XCTAssertFalse(RegionalAtlas.CoastMarket.blocked(sample,radius:RegionalFlyover.halfWidth))
      }
    }
    for lot in RegionalAtlas.infillBlocks {
      let radius = simd_distance(lot.center,lot.bounds.lower)
      XCTAssertFalse(RegionalFlyover.overlapsDeck(lot.center,radius:radius))
    }
    let halfway = line[42]
    XCTAssertFalse(RegionalFlyover.blocked(halfway,radius:0.3))
    XCTAssertFalse(RegionalFlyover.overlapsDeck([1218,306],radius:4))
    for x in 1140...1228 {
      XCTAssertTrue(RegionalAtlas.passable([Float(x),283],radius:0.29))
    }
  }

  func testStaticGeometryFitsTheTowerViewAndBudget() throws {
    var kit = QuarterStreetscape()
    kit.regionalFlyover()
    if !RegionalAtlas.landscape {
      XCTAssertTrue(kit.batches.isEmpty)
      return
    }
    let count = kit.batches.values.reduce(0) { $0+$1.count }
    XCTAssertLessThanOrEqual(count,36_000)
    XCTAssertEqual(kit.batches[.streetLamp]?.count,19*36)
    XCTAssertEqual(kit.batches[.marking]?.count,80*18)
    let lanes = try XCTUnwrap(kit.batches[.asphalt])
    XCTAssertEqual(lanes.count,80*6)
    XCTAssertTrue(kit.batches.values.allSatisfy { batch in
      batch.allSatisfy { v in
        v.p.x.isFinite && v.p.y.isFinite && v.p.z.isFinite && abs(simd_length(v.n)-1) < 0.001
      }
    })
    var nearest = Float.greatestFiniteMagnitude
    // The horizontal centre ray in the matched region-towers camera crosses
    // the clear lane well above the awnings and below the camera.
    let eye = SIMD2<Float>(1218,306)
    let dir = simd_normalize(SIMD2<Float>(1184,210)-eye)
    let towerEye = RegionalAtlas.ground([1184,210])+18
    for i in stride(from:0,to:lanes.count,by:6) {
      let a = lanes[i], b = lanes[i+1]
      if i > 0 {
        XCTAssertEqual(a.p,lanes[i-1].p)
        XCTAssertEqual(b.p,lanes[i-4].p)
      }
      for v in [a,b] {
        XCTAssertGreaterThan(v.n.y,0.999)
        let point = SIMD2(v.p.x,v.p.z)
        XCTAssertGreaterThan(v.p.y-RegionalAtlas.meshGround(point),6)
        let delta = point-eye
        let distance = simd_dot(delta,dir)
        if distance > 45 && distance < 85 {
          nearest = min(nearest,simd_length(delta-distance*dir))
          XCTAssertLessThan(v.p.y,towerEye-2)
        }
      }
    }
    XCTAssertLessThan(nearest,4)
  }
}
