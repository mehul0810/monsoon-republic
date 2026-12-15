import Foundation
@testable import MonsoonApplication
import XCTest

final class GameArgumentsTests: XCTestCase {
    func testVarshaRouteExportIsExplicit() throws {
        let route = "--varsha-quarter-250m"
        XCTAssertEqual(try GameArguments.parse([route]), .varsha250m)
        XCTAssertEqual(try GameArguments.parse([route, "--output-dir", "frames"]),
                       .varshaCapture("frames", .ordinary))
        XCTAssertEqual(try GameArguments.parse([route, "--output-dir", "a", "--save-replay"]), .varshaCapture("a", .save))
        XCTAssertEqual(try GameArguments.parse([route, "--output-dir", "b", "--resume-replay", "a"]),
                       .varshaCapture("b", .resume("a")))
        XCTAssertThrowsError(try GameArguments.parse([route, "--output-dir", "b", "--resume-replay"]))
        XCTAssertThrowsError(try GameArguments.parse([route, "--output-dir", "b", "--resume-replay", ""]))
        for bad in [[route, "--output-dir"], [route, "--output-dir", ""], [route, "--output-dir", "frames", "extra"]] {
            XCTAssertThrowsError(try GameArguments.parse(bad))
        }
    }

    func testDefaultsAndMalformedArguments() throws {
        XCTAssertEqual(try GameArguments.parse(["--regional-survey", "--output-dir", "frames"]),
                       .regionalSurvey(outputDirectory: "frames"))
        XCTAssertEqual(try GameArguments.parse(["--regional-survey", "--output-dir", "frames", "--capture-pass-motion"]),
                       .regionalSurvey(outputDirectory: "frames", capturePassMotion: true))
        for args in [["--capture-pass-motion"], ["--regional-survey", "--capture-pass-motion"],
                     ["--regional-survey", "--output-dir", "", "--capture-pass-motion"],
                     ["--regional-survey", "--output-dir", "frames", "--capture-pass-motion", "--capture-pass-motion"],
                     ["--district-frames", "--output-dir", "frames", "--capture-pass-motion"]] {
            XCTAssertThrowsError(try GameArguments.parse(args))
        }
        XCTAssertEqual(try GameArguments.parse([]), .play(intervalsURL: nil))
        XCTAssertEqual(try GameArguments.parse(["--meet-idris"]), .meetIdris)
        XCTAssertEqual(try GameArguments.parse(["--full-world"]), .fullWorld)
        XCTAssertEqual(try GameArguments.parse(["--bungalow-frames", "--output-dir", "frames"]), .bungalowFrames(outputDirectory:"frames"))
        XCTAssertEqual(try GameArguments.parse(["--bungalow-4k", "--output-dir", "frames"]), .bungalowFrames(outputDirectory:"frames", fullResolution:true))
        XCTAssertThrowsError(try GameArguments.parse(["--bungalow-frames", "--output-dir", ""]))
        XCTAssertThrowsError(try GameArguments.parse(["--meet-idris", "--record-presentation", "capture.txt"]))
        XCTAssertEqual(try GameArguments.parse(["--smoke"]), .smoke(outputDirectory: nil))
        XCTAssertEqual(try GameArguments.parse(["--doorway-qa"]), .doorwayQA(outputDirectory: nil))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix"]), .cameraMatrix(outputDirectory: nil, trace: false, coverage: false))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix", "--trace"]), .cameraMatrix(outputDirectory: nil, trace: true, coverage: false))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix", "--trace", "--output-dir", "frames"]), .cameraMatrix(outputDirectory: "frames", trace: true, coverage: false))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix", "--coverage"]), .cameraMatrix(outputDirectory: nil, trace: false, coverage: true))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix", "--coverage", "--output-dir", "frames"]), .cameraMatrix(outputDirectory: "frames", trace: false, coverage: true))
        XCTAssertThrowsError(try GameArguments.parse(["--camera-matrix", "--trace", "--coverage"]))
        XCTAssertThrowsError(try GameArguments.parse(["--camera-matrix", "--coverage", "--output-dir", ""]))
        XCTAssertThrowsError(try GameArguments.parse(["--trace"]))
        XCTAssertThrowsError(try GameArguments.parse(["--camera-matrix", "--trace", "--output-dir", ""]))
        XCTAssertEqual(try GameArguments.parse(["--material-qa", "--output-dir", "frames"]), .materialQA(outputDirectory: "frames"))
        XCTAssertEqual(try GameArguments.parse(["--locomotion-frames", "--output-dir", "frames"]),
                       .districtFrames(outputDirectory: "frames", study: .locomotion))
        XCTAssertThrowsError(try GameArguments.parse(["--locomotion-frames", "--output-dir", ""]))
        XCTAssertEqual(try GameArguments.parse(["--hand-motion-frames", "--output-dir", "frames"]),
                       .districtFrames(outputDirectory: "frames", study: .hands))
        XCTAssertThrowsError(try GameArguments.parse(["--hand-motion-frames", "--output-dir", ""]))
        XCTAssertEqual(try GameArguments.parse(["--camera-matrix", "--output-dir", "frames"]), .cameraMatrix(outputDirectory: "frames", trace: false, coverage: false))
        XCTAssertEqual(try GameArguments.parse(["--doorway-qa", "--output-dir", "frames"]), .doorwayQA(outputDirectory: "frames"))
        XCTAssertEqual(try GameArguments.parse(["--benchmark-offscreen", "3840", "2160"]), .benchmark(width: 3840, height: 2160))
        XCTAssertEqual(try GameArguments.parse(["--benchmark-offscreen", "3840", "2160", "--profile-render-passes"]),
                       .benchmark(width: 3840, height: 2160, profileRenderPasses: true))
        XCTAssertThrowsError(try GameArguments.parse(["--benchmark-offscreen", "3840", "2160", "--profile"]))
        XCTAssertThrowsError(try GameArguments.parse(["--profile-render-passes"]))
        XCTAssertEqual(try GameArguments.parse(["--compare-spatial-4k"]), .spatialComparison(outputDirectory: nil))
        XCTAssertEqual(try GameArguments.parse(["--compare-spatial-4k", "--output-dir", "frames"]),
                       .spatialComparison(outputDirectory: "frames"))
        XCTAssertThrowsError(try GameArguments.parse(["--compare-spatial-4k", "--output-dir", ""]))
        XCTAssertEqual(try GameArguments.parse(["--window-smoke"]), .windowSmoke(intervalsURL: nil))
        XCTAssertEqual(try GameArguments.parse(["--smoke", "--output-dir", "frames"]), .smoke(outputDirectory: "frames"))
        for args in [["--material-qa"], ["--material-qa", "--output-dir", ""], ["--material-qa", "extra"], ["--camera-matrix", "--output-dir", ""], ["--doorway-qa", "--output-dir", ""], ["--doorway-qa", "extra"],
                     ["--benchmark-offscreen", "3841", "2160"], ["--benchmark-offscreen", "320", "nope"], ["--record-presentation"], ["--record-presentation", ""],
                     ["--smoke", "--record-presentation", "capture.txt"],
                     ["--replay-presentation-4k"], ["--replay-presentation-4k", ""],
                     ["--replay-presentation-4k", "capture.txt", "extra"],
                     ["--window-smoke", "--record-presentation", "capture.txt", "extra"]] {
            XCTAssertThrowsError(try GameArguments.parse(args))
        }
    }

    func testRecordingDestinationMustBeNewAndParentExist() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: parent) }
        let output = parent.appendingPathComponent("capture.txt")
        XCTAssertEqual(try GameArguments.parse(["--record-presentation", output.path]), .play(intervalsURL: output))
        XCTAssertEqual(try GameArguments.parse(["--replay-presentation-4k", output.path]),
                       .presentationReplay(intervalsURL: output))
        XCTAssertEqual(try GameArguments.parse(["--replay-presentation-4k", output.path, "--visit-dev"]),
                       .presentationReplay(intervalsURL: output, visitDev: true))
        XCTAssertThrowsError(try GameArguments.parse(["--replay-presentation-4k", output.path, "--unknown"]))
        XCTAssertThrowsError(try GameArguments.parse(["--replay-presentation-4k", "--visit-dev"]))
        XCTAssertEqual(try GameArguments.parse(["--window-smoke", "--record-presentation", output.path]),
                       .windowSmoke(intervalsURL: output))
        XCTAssertFalse(fm.fileExists(atPath: output.path))
        XCTAssertThrowsError(try PresentationOutput.validate(parent.appendingPathComponent("missing/capture").path))
        XCTAssertThrowsError(try PresentationOutput.validate(parent.path + "/"))
        try Data("keep".utf8).write(to: output)
        XCTAssertThrowsError(try PresentationOutput.validate(output.path))
        XCTAssertThrowsError(try GameArguments.parse(["--replay-presentation-4k", output.path]))
        let link = parent.appendingPathComponent("dangling")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: parent.appendingPathComponent("absent").path)
        XCTAssertThrowsError(try PresentationOutput.validate(link.path))
        XCTAssertEqual(try Data(contentsOf: output), Data("keep".utf8))
    }
}
