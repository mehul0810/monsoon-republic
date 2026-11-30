import AegisCore
@testable import MonsoonApplication
import simd
import XCTest

final class ProxyCoverageTests: XCTestCase {
    func testProjectionReportsUnclippedAndClippedBounds() throws {
        let proxy = try XCTUnwrap(CameraVisibilityProxy(lower: [-0.5, -0.5, 0.2], upper: [0.5, 0.5, 0.8]))
        let box = try XCTUnwrap(ProxyCoverage.project(matrix: matrix_identity_float4x4, anchor: .zero,
                                                       proxy: proxy, width: 512, height: 288))
        XCTAssertEqual(box.left, 128, accuracy: 0.001)
        XCTAssertEqual(box.right, 384, accuracy: 0.001)
        XCTAssertEqual(box.top, 72, accuracy: 0.001)
        XCTAssertEqual(box.bottom, 216, accuracy: 0.001)
        XCTAssertEqual(box.visibleRectangleFraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(box.borderMarginFraction, 0.25, accuracy: 0.0001)
        let clipped = try XCTUnwrap(ProxyCoverage.project(matrix: matrix_identity_float4x4, anchor: [0.8, 0, 0],
                                                           proxy: proxy, width: 512, height: 288))
        XCTAssertLessThan(clipped.borderMarginFraction, 0)
        XCTAssertEqual(clipped.visibleRectangleFraction, 0.175, accuracy: 0.0001)
        XCTAssertNil(ProxyCoverage.project(matrix: matrix_identity_float4x4, anchor: [0, 0, -1],
                                            proxy: proxy, width: 512, height: 288))
        XCTAssertNil(ProxyCoverage.project(matrix: matrix_identity_float4x4, anchor: .zero,
                                            proxy: proxy, width: 0, height: 288))
        XCTAssertNil(ProxyCoverage.project(matrix: matrix_identity_float4x4, anchor: [.nan, 0, 0],
                                            proxy: proxy, width: 512, height: 288))
    }

    func testSelectedSamplesCoverPhasesAndExcludeReset() {
        XCTAssertTrue(CameraMatrixQA.coverageSample(phase: "pivot", step: 30))
        XCTAssertTrue(CameraMatrixQA.coverageSample(phase: "exit", step: 150))
        XCTAssertTrue(CameraMatrixQA.coverageSample(phase: "approach", step: 12))
        XCTAssertFalse(CameraMatrixQA.coverageSample(phase: "pivot", step: 31))
        XCTAssertFalse(CameraMatrixQA.coverageSample(phase: "reset", step: 0))
    }
}
