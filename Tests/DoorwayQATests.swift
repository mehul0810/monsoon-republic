import AegisCore
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
@testable import MonsoonApplication
import simd
import XCTest

final class DoorwayQATests: XCTestCase {
    func testBlockedPhaseSamplesKeepGapsAndPositionsSeparate() throws {
        var summary = CameraMatrixQA.BlockedPhases()
        summary.record(phase: "exit", step: 1, position: [10, 7])
        summary.record(phase: "pivot", step: 30, position: [10.3, 7])
        summary.record(phase: "exit", step: 9, position: [9, 7])
        let exit = try XCTUnwrap(summary.phases["exit"])
        XCTAssertEqual(exit.count, 2)
        XCTAssertEqual(exit.first, 1)
        XCTAssertEqual(exit.last, 9)
        XCTAssertEqual(exit.start, SIMD2<Float>(10, 7))
        XCTAssertEqual(exit.end, SIMD2<Float>(9, 7))
        XCTAssertEqual(summary.phases["pivot"]?.count, 1)
        XCTAssertNil(summary.phases["entry"])
    }
    func testContinuityUsesFullRotatingPlayerBounds() throws {
        let options = try MonsoonCamera.continuity()
        let proxy = options.proxy
        XCTAssertEqual(proxy.lower, SIMD3<Float>(-0.325, 0, -0.325))
        XCTAssertEqual(proxy.upper, SIMD3<Float>(0.325, 1.815, 0.325))
        XCTAssertGreaterThan(proxy.upper.x * proxy.upper.x, 0.275 * 0.275 + 0.17 * 0.17)
        XCTAssertEqual(options.anticipation, 6.5)
        XCTAssertEqual(options.speed, 6)
        XCTAssertFalse(options.diagnosticsEnabled)
    }

    func testFullProxyTracksDistrictDoorwayWithoutEyeJumps() throws {
        let layout = try DistrictLayout.loadBootstrap()
        let awning = try DistrictDecoration.roomAwning()
        let occluders = try DistrictDecoration.roomAwningCameraOccluders(for: awning)
        let options = try MonsoonCamera.continuity()
        var solver = try XCTUnwrap(CameraContinuity(proxy: options.proxy, walls: layout.pedestrianObstacles,
                                                     occluders: occluders, anticipation: options.anticipation,
                                                     speed: options.speed))
        var simulation = StreetSimulation(layout: layout)
        func cameraInputs() -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
            let pose = simulation.snapshot.player
            let forward = pose.forward
            let wanted = pose.position - forward * 4.7
            let arm = FollowCamera.clearDistance(from: pose.position, toward: wanted, blockers: layout.pedestrianObstacles)
            let position = pose.position - forward * arm
            return (SIMD3(pose.position.x, 0, pose.position.y),
                    SIMD3(pose.position.x + forward.x * 6, 1.53, pose.position.y + forward.y * 6),
                    SIMD3(position.x, 2.75, position.y))
        }
        let (anchor, target, initialEye) = cameraInputs()
        let seedEye = FollowCamera.clearEye(anchor: simulation.snapshot.player.position, target: target, eye: initialEye,
                                            blockers: layout.pedestrianObstacles, occluders: occluders)
        guard case .tracking(let seeded) = solver.seed(eye: seedEye, anchor: anchor, target: target, aspect: 16 / 9)
        else { return XCTFail("The initial camera seed must be visible.") }
        var previous = seeded
        for (count, controls) in [(45, Controls(steer: 1)), (235, Controls(throttle: 1)),
                                  (235, Controls(throttle: -1))] {
            for _ in 0..<count {
                simulation.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                let (anchor, target, wanted) = cameraInputs()
                let outcome = solver.update(anchor: anchor, target: target, preferredEye: wanted,
                                            aspect: 16 / 9, elapsed: Float(StreetSimulation.fixedStep))
                guard case .tracking(let eye) = outcome else { return XCTFail("Unexpected camera state: \(outcome)") }
                XCTAssertLessThanOrEqual(simd_distance(previous, eye), 0.1001)
                previous = eye
            }
        }
        solver.reset()
        simulation = StreetSimulation(layout: layout)
        let (resetAnchor, resetTarget, resetEye) = cameraInputs()
        guard case .tracking(let afterReset) = solver.seed(eye: resetEye, anchor: resetAnchor,
                                                           target: resetTarget, aspect: 16 / 9)
        else { return XCTFail("The reset camera must reseed successfully.") }
        XCTAssertEqual(afterReset, seeded)
    }

    func testCameraMatrixRoutesReachCarAndReset() throws {
        let layout = try DistrictLayout.loadBootstrap()
        XCTAssertEqual(CameraMatrixQA.Route.allCases.count, 5)
        for route in CameraMatrixQA.Route.allCases {
            var sawVehicle = false, sawReset = false
            try CameraMatrixQA.traverse(route, layout: layout) { scene, _, phase, _, reset in
                if phase == "vehicle" { sawVehicle = scene.driving }
                if phase == "reset" { sawReset = reset && !scene.driving && scene.player.position == layout.playerStart }
            }
            XCTAssertTrue(sawVehicle, "\(route) must reach and enter the car")
            XCTAssertTrue(sawReset, "\(route) must restore the starting state")
        }
    }

    func testDeepPivotRouteAdvancesObjectiveBeforeTurningAndResets() throws {
        let layout = try DistrictLayout.loadBootstrap()
        var sawShallowEntry = false, sawAdvance = false, sawPivot = false
        var sawExit = false, sawVehicle = false, sawReset = false
        try CameraMatrixQA.traverse(.turnExitObjective, layout: layout) { scene, stage, phase, step, reset in
            if phase == "entry" && step == 200 {
                XCTAssertEqual(stage, .visitRoom)
                sawShallowEntry = true
            }
            if phase == "entry" && step == 205 {
                XCTAssertFalse(scene.driving)
                XCTAssertEqual(stage, .driveToMarker)
                sawAdvance = true
            }
            if phase == "pivot" {
                XCTAssertEqual(stage, .driveToMarker)
                sawPivot = true
            }
            if phase == "exit" && step == 205 {
                XCTAssertEqual(stage, .driveToMarker)
                sawExit = true
            }
            if phase == "vehicle" {
                XCTAssertTrue(scene.driving)
                XCTAssertEqual(stage, .driveToMarker)
                sawVehicle = true
            }
            if phase == "drive" { XCTAssertEqual(stage, .driveToMarker) }
            if phase == "reset" {
                XCTAssertTrue(reset)
                XCTAssertFalse(scene.driving)
                XCTAssertEqual(stage, .visitRoom)
                XCTAssertEqual(scene.player.position, layout.playerStart)
                sawReset = true
            }
        }
        XCTAssertTrue(sawShallowEntry && sawAdvance && sawPivot && sawExit && sawVehicle && sawReset)
    }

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
