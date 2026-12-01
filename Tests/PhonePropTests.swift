import XCTest
import simd
@testable import MonsoonApplication

final class PhonePropTests: XCTestCase {
  func testHandsetHasReadableScreenAndBoundedGeometry() {
    let mesh = PhoneProp.mesh()
    let body = mesh.batches[.painted,default:[]]
    let screen = mesh.batches[.phoneScreen,default:[]]
    XCTAssertGreaterThan(body.count,100)
    XCTAssertLessThan(body.count,500)
    XCTAssertEqual(screen.count,48)
    XCTAssertEqual(PhoneProp.bodySize.x,0.073,accuracy:0.0001)
    XCTAssertEqual(PhoneProp.bodySize.y,0.146,accuracy:0.0001)
    XCTAssertGreaterThan(PhoneProp.screenSize.x,0.06)
    XCTAssertGreaterThan(PhoneProp.screenSize.y,0.12)
    XCTAssertTrue(screen.allSatisfy { $0.n.z > 0.99 && $0.p.z > PhoneProp.center.z })
    XCTAssertTrue(screen.allSatisfy { (0...1).contains($0.uv.x) })
    XCTAssertTrue(screen.allSatisfy { (0...1).contains($0.uv.y) })
    let upperRight = screen.max { ($0.p.x + $0.p.y) < ($1.p.x + $1.p.y) }!
    let lowerLeft = screen.min { ($0.p.x + $0.p.y) < ($1.p.x + $1.p.y) }!
    XCTAssertLessThan(upperRight.uv.x,lowerLeft.uv.x)
    XCTAssertLessThan(upperRight.uv.y,lowerLeft.uv.y)
    XCTAssertTrue((body+screen).allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
  }
}
