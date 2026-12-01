import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalWalkingDirectionsTests: XCTestCase {
  func testNairHomeAndShopRoutesClearDoorsAndFurniture() throws {
    let home = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.sangam.courtyard-07" })
    let shop = RegionalShops.sangam
    let layout = try DistrictLayout.loadRegion()
    // The seller starts behind the counter. Its direct line to the door is
    // blocked, so the exit has to turn around the counter.
    let cases: [(SIMD2<Float>, SIMD2<Float>, StreetInterior, [Bounds])] = [
      (home.household[3], shop.outside, home.interior, home.furniture),
      (shop.seller, home.outside, shop.interior, shop.furniture)
    ]
    for (start, destination, room, furniture) in cases {
      let path = try XCTUnwrap(RegionalWalkingDirections.route(from: start, to: destination))
      XCTAssertEqual(path.first, start)
      XCTAssertEqual(path.last, destination)
      XCTAssertGreaterThan(path.count, 2)
      var exited = false
      for (a, b) in zip(path, path.dropFirst()) {
        let steps = max(1, Int(ceil(simd_distance(a,b) / 0.15)))
        for i in 0...steps {
          let p = simd_mix(a,b,SIMD2<Float>(repeating: Float(i)/Float(steps)))
          XCTAssertFalse(room.walls.contains { $0.contains(p, margin:0.28) }, "\(p)")
          XCTAssertFalse(furniture.contains { $0.contains(p, margin:0.28) }, "\(p)")
          if !room.bounds.contains(p, margin:0.28) { exited = true }
          if exited {
            XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p, margin:0.28) }, "\(p)")
          }
        }
      }
      XCTAssertTrue(exited)
    }
  }

  func testEveryRegionalHomeCanExitFromDifferentInteriorPositions() throws {
    for home in RegionalHomes.homes {
      let bounds = home.interior.bounds
      var starts = home.household
      // Include distant corners of each floor when those points are walkable.
      for x in [bounds.lower.x + 0.7, bounds.upper.x - 0.7] {
        for z in [bounds.lower.y + 0.7, bounds.upper.y - 0.7] {
          let point = SIMD2<Float>(x,z)
          if !(home.interior.walls + home.furniture).contains(where: { $0.contains(point,margin:0.32) }) {
            starts.append(point)
          }
        }
      }
      for start in starts {
        let path = try XCTUnwrap(RegionalWalkingDirections.route(from:start,to:home.outside), home.id)
        XCTAssertEqual(path.first,start,home.id)
        XCTAssertEqual(path.last,home.outside,home.id)
        for (a,b) in zip(path,path.dropFirst()) {
          let steps = max(1,Int(ceil(simd_distance(a,b)/0.15)))
          for index in 0...steps {
            let p = simd_mix(a,b,SIMD2<Float>(repeating:Float(index)/Float(steps)))
            XCTAssertFalse((home.interior.walls + home.furniture).contains { $0.contains(p,margin:0.28) },
                           "\(home.id) at \(p)")
          }
        }
      }
    }
  }

  func testInvalidAndDisconnectedDestinationsFail() throws {
    let home = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.sangam.courtyard-07" })
    let distant = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.foothill.hut-03" })
    XCTAssertNil(RegionalWalkingDirections.route(from: home.household[0], to: distant.outside))
    XCTAssertNil(RegionalWalkingDirections.route(from: [.nan,0], to: home.outside))
    XCTAssertNil(RegionalWalkingDirections.route(from: home.household[0], to: home.aisle))
  }
}
