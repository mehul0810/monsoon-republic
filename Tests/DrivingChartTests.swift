import AegisCore
import CoreGraphics
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class DrivingChartTests: XCTestCase {
  func testFirstTurnStaysVisibleAndMapRotatesWithTheHatch() throws {
    let car = QuarterSession(try DistrictLayout.loadRegion()).scene.car
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    var nav = DrivingDirections()
    nav.track(car,to:stop)
    let first = try XCTUnwrap(DrivingChart(car,speed:0,directions:nav))
    XCTAssertEqual(first.project(car.position),DrivingChart.anchor)
    let corner = first.project([0,-63]), next = first.project([30,-63])
    XCTAssertGreaterThan(corner.y,DrivingChart.anchor.y+65)
    XCTAssertLessThan(corner.y,DrivingChart.size.height-10)
    XCTAssertGreaterThan(next.x,corner.x)
    XCTAssertEqual(next.y,corner.y,accuracy:0.001)
    XCTAssertEqual(first.remaining.first,car.position)
    XCTAssertEqual(first.remaining.last,stop.point)
    let after = Pose(position:[10,-63],heading:.pi/2)
    nav.track(after,to:stop)
    let turned = try XCTUnwrap(DrivingChart(after,speed:13,directions:nav))
    XCTAssertEqual(turned.remaining.first,after.position)
    XCTAssertFalse(turned.remaining.contains([0,-63]))
    let ahead = turned.project([35,-63])
    XCTAssertEqual(ahead.x,DrivingChart.anchor.x,accuracy:0.001)
    XCTAssertGreaterThan(ahead.y,DrivingChart.anchor.y)
    XCTAssertLessThan(turned.scale,first.scale)
    XCTAssertLessThan(turned.project([10,-93]).x,DrivingChart.anchor.x)
  }

  func testNoInventedRouteOffRoadAndNoInvalidProjection() throws {
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    var nav = DrivingDirections()
    let car = Pose(position:[2168,452.6])
    nav.track(car,to:stop)
    let lost = try XCTUnwrap(DrivingChart(car,speed:0,directions:nav))
    XCTAssertTrue(lost.remaining.isEmpty)
    nav.track(car,to:nil)
    XCTAssertNil(DrivingChart(car,speed:0,directions:nav)?.destination)
    XCTAssertNil(DrivingChart(car,speed:.nan,directions:nav))
    XCTAssertNil(DrivingChart(Pose(position:[.nan,0]),speed:0,directions:nav))
    XCTAssertNil(DrivingChart(Pose(position:.zero,heading:.infinity),speed:0,directions:nav))
    XCTAssertNil(DrivingChart(Pose(position:[7000,0]),speed:0,directions:nav))
  }

  func testRouteStrokeRendersAndResetClearsIt() throws {
    let layout = try DistrictLayout.loadRegion()
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    let car = QuarterSession(layout).scene.car
    var nav = DrivingDirections()
    func pixels(_ route: DrivingDirections) throws -> [UInt8] {
      let map = try XCTUnwrap(DrivingChart(car,speed:0,directions:route))
      let size = DrivingChart.size
      let width = Int(size.width), height = Int(size.height)
      let g = try XCTUnwrap(CGContext(data:nil,width:width,height:height,bitsPerComponent:8,
        bytesPerRow:4*width,space:CGColorSpaceCreateDeviceRGB(),
        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
      map.draw(in:g,buildings:layout.buildings)
      let data = try XCTUnwrap(g.data).assumingMemoryBound(to:UInt8.self)
      return Array(UnsafeBufferPointer(start:data,count:width*height*4))
    }
    let free = try pixels(nav)
    nav.track(car,to:stop)
    let active = try pixels(nav)
    // A gold route must reach the right edge after the first junction.
    var yellow = 0
    for i in stride(from:0,to:active.count,by:4) {
      if active[i] > 210 && active[i+1] > 128 && active[i+1] < 215
          && active[i+2] < 116 && free[i] < 190 { yellow += 1 }
    }
    XCTAssertGreaterThan(yellow,250)
    nav.track(car,to:nil)
    XCTAssertEqual(try pixels(nav),free)
  }
}
