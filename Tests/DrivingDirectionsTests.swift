import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class DrivingDirectionsTests: XCTestCase {
  func testDriveStartsForwardAndDoesNotSendCarThroughBuildings() throws {
    let layout = try DistrictLayout.loadRegion()
    let car = QuarterSession(layout).scene.car
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    let path = try XCTUnwrap(RoadItinerary.route(from: car, to: stop))
    XCTAssertGreaterThan(path.count, 5)
    XCTAssertEqual(path.first, [0,2])
    XCTAssertEqual(path[1], [0,-63])
    XCTAssertGreaterThan(path[2].x, 0)
    XCTAssertEqual(path.last, stop.point)
    XCTAssertEqual(RoadItinerary.route(from: car, to: stop), path)
    for (a,b) in zip(path,path.dropFirst()) {
      let count = Int(ceil(simd_distance(a,b)))
      for i in 0...count {
        let p = a + (b-a) * (Float(i)/Float(count))
        XCTAssertTrue(RegionalAtlas.passable(p, radius:1.1), "\(p)")
        XCTAssertFalse(layout.buildings.contains { $0.contains(p,margin:1.1) }, "\(p)")
      }
    }
    var navigation = DrivingDirections()
    navigation.track(car, to:stop)
    XCTAssertTrue(try XCTUnwrap(navigation.hint(car)).contains("Turn right in 65 m"))
    let offset = Pose(position:[2,-57],heading:0)
    navigation.track(offset,to:stop)
    XCTAssertEqual(navigation.index, 1)
    XCTAssertTrue(try XCTUnwrap(navigation.hint(offset)).contains("Turn right here"))
    let after = Pose(position:[6,-63],heading:.pi/2)
    navigation.track(after,to:stop)
    XCTAssertEqual(navigation.index, 2)
    let missed = Pose(position:[0,-88],heading:0)
    navigation.track(missed,to:stop)
    XCTAssertEqual(navigation.points.first,missed.position)
    XCTAssertEqual(navigation.points.last,stop.point)
    let parked = Pose(position:stop.point,heading:0)
    navigation.track(parked,to:stop)
    XCTAssertTrue(try XCTUnwrap(navigation.hint(parked)).contains("Park safely"))
    navigation.track(parked,to:nil)
    XCTAssertNil(navigation.hint(parked))
  }

  func testCachedDirectionsDropOffRoadAndResumeAfterParking() throws {
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    var nav = DrivingDirections()
    let street = Pose(position:[122,-40],heading:.pi)
    nav.track(street,to:stop)
    XCTAssertGreaterThan(nav.points.count,1)
    let off = Pose(position:[129,-40],heading:.pi)
    XCTAssertNil(RoadItinerary.route(from:off,to:stop))
    nav.track(off,to:stop)
    XCTAssertTrue(nav.points.isEmpty)
    XCTAssertNil(nav.hint(off))
    nav.track(street,to:stop)
    XCTAssertEqual(nav.points.last,stop.point)
    let parked = Pose(position:stop.point,heading:0)
    for _ in 0..<90 { nav.track(parked,to:stop) }
    XCTAssertTrue(nav.points.isEmpty)
    XCTAssertTrue(try XCTUnwrap(nav.hint(parked)).contains("Park safely"))
    let departure = Pose(position:stop.point - SIMD2<Float>(14,3.6),heading:-.pi/2)
    nav.track(departure,to:stop)
    XCTAssertEqual(nav.points.last,stop.point)
    let verge = Pose(position:departure.position + SIMD2<Float>(0,7),heading:-.pi/2)
    XCTAssertNil(RoadItinerary.route(from:verge,to:stop))
    nav.track(verge,to:stop)
    XCTAssertTrue(nav.points.isEmpty)
  }

  func testRegionRoadWorksInBothDirectionsAndRejectsUnmappedApproaches() throws {
    let stops = TravelDestination.region.filter { $0.id.hasPrefix("stop/") }
    XCTAssertEqual(stops.count, 5)
    for a in stops {
      for b in stops where a != b {
        let pose = Pose(position:a.point,heading:0)
        let path = try XCTUnwrap(RoadItinerary.route(from:pose,to:b))
        XCTAssertEqual(path.first,a.point)
        XCTAssertEqual(path.last,b.point)
      }
    }
    let street = Pose(position:[0,0],heading:0)
    XCTAssertNil(RoadItinerary.route(from:street,to:TravelDestination.city[0]))
    XCTAssertNil(RoadItinerary.route(from:Pose(position:[2168,452.6],heading:0),to:stops[0]))
    XCTAssertNil(RoadItinerary.route(from:Pose(position:[.nan,0],heading:0),to:stops[0]))
  }
}
