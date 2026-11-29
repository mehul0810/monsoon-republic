@testable import MonsoonApplication
import XCTest

final class DoorwayQATests: XCTestCase {
    func testDifferenceAndDeliberateCuts() throws {
        XCTAssertEqual(try XCTUnwrap(DoorwayFrameComparison.difference([0xff000000], [0xffffffff])), 1, accuracy: 0.000001)
        XCTAssertEqual(try XCTUnwrap(DoorwayFrameComparison.difference([0xff112233], [0x00112233])), 0, accuracy: 0.000001)
        XCTAssertNil(DoorwayFrameComparison.difference([], []))
        XCTAssertNil(DoorwayFrameComparison.difference([0], [0, 0]))
        XCTAssertEqual(DoorwayFrameComparison.event(previousDriving: false, driving: false, reset: false), .continuous)
        XCTAssertEqual(DoorwayFrameComparison.event(previousDriving: false, driving: true, reset: false), .vehicleTransition)
        XCTAssertEqual(DoorwayFrameComparison.event(previousDriving: true, driving: false, reset: true), .reset)
        XCTAssertEqual(DoorwayFrameComparison.event(previousDriving: false, driving: false, reset: true), .reset)
    }
}
