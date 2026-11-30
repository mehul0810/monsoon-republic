import AegisCore
@testable import MonsoonApplication
import MonsoonWorld
import XCTest

final class RouteFrameManifestTests: XCTestCase {
    func testScriptedFramesDescribeObjectiveVehicleTransitionAndReset() throws {
        let layout = try DistrictLayout.loadBootstrap()
        var entries: [RouteFrameManifest.Frame] = []
        var previousDriving: Bool?
        var sequence = 0
        try CameraMatrixQA.traverse(.turnExitObjective, layout: layout) { scene, objective, phase, step, reset in
            let changed = previousDriving != nil && previousDriving != scene.driving
            let event = RouteFrameManifest.event(phase: phase, reset: reset, modeChanged: changed)
            previousDriving = scene.driving
            if (phase == "entry" && step == 205) || phase == "vehicle" || phase == "reset" {
                entries.append(.init(file: "\(phase)-\(step).png", route: "turnExitObjective", phase: phase,
                                     phaseStep: step, sequenceIndex: sequence, event: event,
                                     objective: objective, scene: scene))
            }
            sequence += 1
        }
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.map(\.event), [.continuous, .vehicleTransition, .reset])
        XCTAssertEqual(entries.map(\.objective), ["driveToMarker", "driveToMarker", "visitRoom"])
        XCTAssertFalse(entries[0].driving)
        XCTAssertTrue(entries[1].driving)
        XCTAssertFalse(entries[2].driving)
        XCTAssertEqual(entries[2].player.x, layout.playerStart.x)
        XCTAssertEqual(entries[2].player.z, layout.playerStart.y)
        XCTAssertLessThan(entries[0].sequenceIndex, entries[1].sequenceIndex)
        XCTAssertLessThan(entries[1].sequenceIndex, entries[2].sequenceIndex)
        XCTAssertEqual(RouteFrameManifest.event(phase: "initial", reset: true, modeChanged: false), .initial)
        XCTAssertEqual(RouteFrameManifest.event(phase: "reset", reset: true, modeChanged: true), .reset)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = RouteFrameManifest(layout: layout, frames: entries)
        try manifest.write(to: directory)
        let url = directory.appendingPathComponent("route-frames.json")
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["version"] as? Int, 1)
        XCTAssertEqual(try XCTUnwrap(json["fixedStepSeconds"] as? Double), Double(StreetSimulation.fixedStep), accuracy: 1e-12)
        let landmarks = try XCTUnwrap(json["landmarks"] as? [String: [String: Double]])
        XCTAssertEqual(try XCTUnwrap(landmarks["goal"]?["x"]), Double(layout.goal.x), accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(landmarks["goal"]?["z"]), Double(layout.goal.y), accuracy: 1e-6)
        let doorway = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex]?.doorway)
        XCTAssertEqual(try XCTUnwrap(landmarks["doorwayCenter"]?["x"]), Double((doorway.lower.x + doorway.upper.x) / 2), accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(landmarks["doorwayCenter"]?["z"]), Double((doorway.lower.y + doorway.upper.y) / 2), accuracy: 1e-6)
        let frames = try XCTUnwrap(json["frames"] as? [[String: Any]])
        XCTAssertEqual(frames.count, 3)
        XCTAssertEqual(frames[1]["file"] as? String, "vehicle-1.png")
        XCTAssertEqual(frames[1]["event"] as? String, "vehicleTransition")
        XCTAssertEqual(frames[2]["event"] as? String, "reset")
        XCTAssertThrowsError(try manifest.write(to: directory))
        XCTAssertEqual(try Data(contentsOf: url), data)
    }
}
