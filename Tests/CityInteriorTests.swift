import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class CityInteriorTests: XCTestCase {
  func testRoomsAndGroundedAnchorsMatchAddresses() throws {
    let layout = try DistrictLayout.loadQuarter()
    XCTAssertEqual(CityInteriors.rooms.count, CityPlan.lots.count)
    XCTAssertEqual(CityInteriors.galleryRooms.count, 2)
    for room in CityInteriors.rooms + CityInteriors.galleryRooms {
      let index = try room.lotIndex.map { try XCTUnwrap(layout.buildings.firstIndex(of: CityPlan.lots[$0].bounds)) }
        ?? XCTUnwrap(room.coreBuildingIndex)
      XCTAssertEqual(layout.interiors[index], room.interior, room.id)
      XCTAssertEqual(CityInteriors.room(at: room.aisle)?.id, room.id)
      let anchors = [room.entry, room.aisle] + room.household + [room.seller, room.shopper].compactMap { $0 }
      for p in anchors {
        XCTAssertTrue(room.interior.bounds.contains(p, margin: -0.28), room.id)
        XCTAssertFalse(room.interior.walls.contains { $0.contains(p, margin: 0.28) }, room.id)
        XCTAssertFalse(room.furniture.contains { $0.contains(p, margin: 0.28) }, room.id)
      }
      if room.kind == .home {
        XCTAssertEqual(room.household.count, 4, room.id)
        XCTAssertEqual(room.householdPaths.count, 4, room.id)
        for i in room.household.indices { for j in room.household.indices where j > i {
          XCTAssertGreaterThanOrEqual(simd_distance(room.household[i], room.household[j]), 0.8, room.id)
        }}
      }
      if room.kind == .shop || room.kind == .health {
        XCTAssertNotNil(room.seller, room.id)
        XCTAssertNotNil(room.shopper, room.id)
        XCTAssertEqual(room.sellerPath.last, room.seller, room.id)
      }
      for path in room.householdPaths + (room.sellerPath.isEmpty ? [] : [room.sellerPath]) {
        for (a,b) in zip(path,path.dropFirst()) {
          let count = max(1,Int(ceil(simd_distance(a,b)*10)))
          for i in 0...count {
            let p = a + (b-a)*Float(i)/Float(count)
            XCTAssertFalse(room.furniture.contains { $0.contains(p, margin: 0.28) }, "\(room.id) path at \(p)")
            XCTAssertFalse(room.interior.walls.contains { $0.contains(p, margin: 0.28) }, "\(room.id) path at \(p)")
          }
        }
      }
      let scenery = QuarterStreetscape.cityRoom(room)
      let vertices = scenery.batches.values.reduce(0) { $0 + $1.count }
      XCTAssertGreaterThan(vertices, 0, room.id)
      XCTAssertLessThan(vertices, 2000, room.id)
    }
  }

  func testEveryEntryCanBeCrossedWithPlayerControlsBothWays() throws {
    let layout = try DistrictLayout.loadQuarter()
    for room in CityInteriors.rooms + CityInteriors.galleryRooms {
      let address = try XCTUnwrap(CityAddresses.all.first { $0.id == room.id })
      var session = QuarterSession(layout)
      session.scene.player.position = address.approach
      for target in [room.aisle, address.approach] {
        session.input.key(13, pressed: true)
        for _ in 0..<600 {
          let delta = target - session.scene.player.position
          if simd_length(delta) < 0.13 { break }
          let yaw = atan2(delta.x, -delta.y)
          session.look(dx: atan2(sin(yaw-session.yaw),cos(yaw-session.yaw))/0.0028,dy:0)
          session.advance(StreetSimulation.fixedStep)
        }
        session.input.key(13, pressed: false)
        XCTAssertLessThan(simd_distance(session.scene.player.position, target), 0.18,
                          "\(room.id) blocked at \(session.scene.player.position)")
      }
    }
  }
  func testOpaqueFrontMeshesMatchCollisionAndLeaveDoorOpen() throws {
    let layout = try DistrictLayout.loadQuarter()
    let city = QuarterStreetscape(layout)
    for room in CityInteriors.rooms + CityInteriors.galleryRooms {
      let mesh: QuarterStreetscape
      if let index = room.lotIndex {
        var one = QuarterStreetscape()
        one.frontage(CityPlan.lots[index], index: index)
        mesh = one
      } else { mesh = city }
      let facingX = room.interior.facing == .highX
      let plane = facingX ? room.interior.bounds.upper.x : room.interior.bounds.upper.y
      let doorLow = facingX ? room.interior.doorway.lower.y : room.interior.doorway.lower.x
      let doorHigh = facingX ? room.interior.doorway.upper.y : room.interior.doorway.upper.x
      var foundSide = [false, false]
      for finish: QuarterStreetscape.Finish in [.plaster, .limeRender, .castConcrete, .firedBrick] {
        let vertices = mesh.batches[finish, default: []]
        for i in stride(from: 0, to: vertices.count, by: 3) {
          let p = [vertices[i].p, vertices[i + 1].p, vertices[i + 2].p]
          guard p.allSatisfy({ abs((facingX ? $0.x : $0.z) - plane) < 0.001 }),
                p.map(\.y).max()! > 0.25, p.map(\.y).min()! < 2.20 else { continue }
          let tangent = p.map { facingX ? $0.z : $0.x }
          let lo = tangent.min()!, hi = tangent.max()!
          // Exclude neighboring façades when checking both original galleries.
          let boundsLow = facingX ? room.interior.bounds.lower.y : room.interior.bounds.lower.x
          let boundsHigh = facingX ? room.interior.bounds.upper.y : room.interior.bounds.upper.x
          guard hi > boundsLow + 0.01, lo < boundsHigh - 0.01 else { continue }
          XCTAssertFalse(hi > doorLow + 0.01 && lo < doorHigh - 0.01,
                         "opaque triangle crosses \(room.id) entrance")
          if hi <= doorLow + 0.01 { foundSide[0] = true }
          if lo >= doorHigh - 0.01 { foundSide[1] = true }
        }
      }
      XCTAssertEqual(foundSide, [true, true], "missing collision-plane façade on \(room.id)")
    }
  }

}
