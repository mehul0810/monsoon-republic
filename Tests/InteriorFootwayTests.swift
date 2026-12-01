import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class InteriorFootwayTests: XCTestCase {
  func testInteriorEgressAvoidsFurnitureAndExternalBuildingFootprints() throws {
    let layout = try DistrictLayout.loadQuarter()
    let network = CityFootways(layout: layout)
    let landmarks = QuarterLandmarks.furniture + QuarterSession.benchLegs
      + [TeaResident.stool, QuarterSession.serviceCounter]
    let rooms = CityInteriors.rooms + CityInteriors.galleryRooms
    for room in rooms {
      let starts = room.household + [room.seller, room.shopper].compactMap { $0 }
      for start in starts {
        let path = try XCTUnwrap(network.route(from: start, to: [0, 26], interiorObstacles: landmarks), room.id)
        XCTAssertEqual(path.first, start, room.id)
        XCTAssertEqual(path.last, [0, 26], room.id)
        var exited = false
        for (a,b) in zip(path,path.dropFirst()) {
          let steps = max(1, Int(ceil(simd_distance(a,b) / 0.2)))
          for i in 0...steps {
            let p = simd_mix(a,b,SIMD2<Float>(repeating:Float(i)/Float(steps)))
            XCTAssertFalse(room.furniture.contains { $0.contains(p, margin: 0.28) }, room.id)
            XCTAssertFalse(room.interior.walls.contains { $0.contains(p, margin: 0.28) }, room.id)
            if !room.interior.bounds.contains(p, margin: 0.28) { exited = true }
            if exited {
              XCTAssertFalse(layout.buildings.contains { $0.contains(p, margin: 0.28) }, room.id)
            }
          }
        }
        XCTAssertTrue(exited, room.id)
      }
    }
  }

  func testExteriorRouteNeverCutsThroughOpenedBuildings() throws {
    let layout = try DistrictLayout.loadQuarter()
    let network = CityFootways(layout: layout)
    for lot in CityPlan.lots {
      let path = try XCTUnwrap(network.route(from: [0,26], to: CityFootways.approach(for: lot)), lot.name)
      for (a,b) in zip(path,path.dropFirst()) {
        let steps = max(1,Int(ceil(simd_distance(a,b)/0.2)))
        for i in 0...steps {
          let p = simd_mix(a,b,SIMD2<Float>(repeating:Float(i)/Float(steps)))
          XCTAssertFalse(layout.buildings.contains { $0.contains(p, margin: 0.28) }, lot.name)
        }
      }
    }
  }
  func testIndoorGuidanceDoesNotSkipNearbyTurns() throws {
    let target = try XCTUnwrap(TravelDestination.city.first)
    var guide = TravelGuidance(destination: target,
      path: [[0,0], [1,0], [1,1], [4,1]], preciseThrough: 2)
    guide.update(at: [0,0])
    XCTAssertEqual(guide.index, 1)
    guide.update(at: [0.7,0])
    XCTAssertEqual(guide.index, 2)
    guide.update(at: [1,0.2])
    XCTAssertEqual(guide.index, 2)
    guide.update(at: [1,0.8])
    XCTAssertEqual(guide.index, 3)
  }

  func testLandmarkRoomsCanRouteOutAroundTheirFurniture() throws {
    let layout = try DistrictLayout.loadQuarter()
    let network = CityFootways(layout: layout)
    let extras = QuarterLandmarks.furniture + QuarterSession.benchLegs
      + [TeaResident.stool, QuarterSession.serviceCounter]
    let galleryIndices = Set(CityInteriors.galleryRooms.compactMap(\.coreBuildingIndex))
    let landmarks = layout.interiors.filter { $0.key < 26 && !galleryIndices.contains($0.key) }
    XCTAssertGreaterThanOrEqual(landmarks.count, 3)
    for (index, room) in landmarks {
      let door = (room.doorway.lower + room.doorway.upper) / 2
      let inward: SIMD2<Float>
      switch room.facing {
      case .lowX: inward = [1,0]
      case .highX: inward = [-1,0]
      case .lowZ: inward = [0,1]
      case .highZ: inward = [0,-1]
      }
      let start = door + inward * 1.2
      let path = try XCTUnwrap(network.route(from: start, to: [0,26], interiorObstacles: extras), "landmark \(index)")
      XCTAssertEqual(path.first, start)
      for (a,b) in zip(path,path.dropFirst()) {
        let steps = max(1,Int(ceil(simd_distance(a,b)/0.2)))
        for i in 0...steps {
          let p = simd_mix(a,b,SIMD2<Float>(repeating:Float(i)/Float(steps)))
          XCTAssertFalse(extras.contains { $0.contains(p, margin: 0.28) }, "landmark \(index)")
          XCTAssertFalse(room.walls.contains { $0.contains(p, margin: 0.28) }, "landmark \(index)")
        }
      }
    }
  }

}
