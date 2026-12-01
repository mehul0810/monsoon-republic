import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class PassMotionCaptureTests: XCTestCase {
    func testSurveyCaptureFollowsOneBoundedContinuousSequence() throws {
        var frames: [Int] = []
        var names: Set<String> = []
        try RegionalSurvey.drive(DistrictLayout.loadRegion(), capturePassMotion: { _, frame in
            frames.append(frame)
        }) { _, name in
            names.insert(name)
        }
        XCTAssertGreaterThan(frames.count, 60)
        XCTAssertLessThanOrEqual(frames.count, 210)
        XCTAssertEqual(frames, Array(0..<frames.count))
        XCTAssertTrue(names.contains("pass-outcrop-contact"))
        XCTAssertTrue(names.contains("pass-outcrop-retreat"))
        XCTAssertTrue(names.contains("pass-on-foot"))
    }
}
