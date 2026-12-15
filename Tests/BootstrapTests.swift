import AegisCore
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class BootstrapTests: XCTestCase {
    func testGameOwnedDistrictAndWalkDriveRoute() throws {
        let district = try DistrictLayout.loadBootstrap()
        XCTAssertNotEqual(district, .testStreet)
        XCTAssertEqual(district.buildings.count, 5)
        var sim = StreetSimulation(layout: district)
        for _ in 0..<45 {
            sim.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(throttle: 1))
        }
        sim.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(interact: true))
        XCTAssertTrue(sim.snapshot.driving)
        for _ in 0..<360 {
            sim.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(throttle: 1))
        }
        XCTAssertTrue(sim.snapshot.goalReached)
    }
    func testIndependentDistrictDoorAndAdjacentWall() throws {
        let district = try DistrictLayout.loadBootstrap()
        let room = try XCTUnwrap(district.interiors[DistrictLayout.bootstrapRoomIndex])
        func move(_ scene: inout StreetSimulation, _ ticks: Int, _ controls: Controls) {
            for _ in 0..<ticks { scene.advance(elapsed: StreetSimulation.fixedStep, controls: controls) }
        }
        var walk = StreetSimulation(layout: district)
        move(&walk, 45, Controls(steer: 1))
        move(&walk, 235, Controls(throttle: 1))
        XCTAssertTrue(room.bounds.contains(walk.snapshot.player.position, margin: -0.4))
        move(&walk, 110, Controls(throttle: -1))
        XCTAssertFalse(room.bounds.contains(walk.snapshot.player.position))
        move(&walk, 110, Controls(throttle: 1))
        XCTAssertTrue(room.bounds.contains(walk.snapshot.player.position, margin: -0.4))

        var blocked = StreetSimulation(layout: StreetLayout(footprint: district.footprint,
            buildings: district.buildings, playerStart: [-1, 10], carStart: district.carStart,
            goal: district.goal, interiors: district.interiors))
        move(&blocked, 45, Controls(steer: 1))
        move(&blocked, 235, Controls(throttle: 1))
        XCTAssertEqual(blocked.snapshot.player.position.x, room.bounds.lower.x - 0.35, accuracy: 0.06)
    }
    func testVarshaObjectiveBranchesAndMarkerBoundary() throws {
        let layout = try DistrictLayout.loadQuarterFixture()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        var scene = StreetSimulation(layout: layout).snapshot
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        scene.player.position = (room.bounds.lower + room.bounds.upper) * 0.5
        scene.car.position = layout.goal
        scene.driving = true
        objective.advance(scene)
        XCTAssertEqual(objective.stage, .visitRoom)

        scene.driving = false
        objective.advance(scene)
        objective.advance(scene)
        XCTAssertEqual(objective.stage, .driveToMarker)
        var branch = objective
        scene.driving = true
        scene.car.position = layout.goal + SIMD2<Float>(3, 0)
        branch.advance(scene)
        XCTAssertEqual(branch.stage, .driveToMarker)
        scene.car.position = layout.goal + SIMD2<Float>(2.99, 0)
        branch.advance(scene)
        branch.advance(scene)
        XCTAssertEqual(branch.stage, .complete)
        XCTAssertEqual(objective.stage, .driveToMarker)
        branch.reset()
        XCTAssertEqual(branch.stage, .visitRoom)
        XCTAssertEqual(branch.instruction, "Cross east and walk through the open doorway")
        XCTAssertEqual(objective.stage, .driveToMarker)
    }

    func testMonsoonObjectiveRespectsOrderAndCanReplay() throws {
        let layout = try DistrictLayout.loadBootstrap()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        var sim = StreetSimulation(layout: layout)
        func step(_ frames: Int, _ control: Controls) {
            for _ in 0..<frames {
                sim.advance(elapsed: StreetSimulation.fixedStep, controls: control)
                objective.advance(sim.snapshot)
            }
        }
        func takeCarToDestination() {
            step(45, Controls(throttle: 1))
            step(1, Controls(interact: true))
            step(320, Controls(throttle: 1))
        }

        XCTAssertEqual(objective.instruction, "Cross east and walk through the open doorway")
        takeCarToDestination()
        XCTAssertTrue(sim.snapshot.goalReached)
        XCTAssertEqual(objective.stage, .visitRoom, "Driving to the marker early cannot complete this objective.")
        XCTAssertEqual(objective.instruction, "Stop the car · Press E to exit · Walk through the doorway")
        sim = StreetSimulation(layout: layout)

        for _ in 0..<2 {
            step(45, Controls(steer: 1))
            step(235, Controls(throttle: 1))
            XCTAssertEqual(objective.stage, .driveToMarker)
            XCTAssertEqual(objective.instruction, "Find the car · Press E when close")
            let positionInRoom = sim.snapshot.player.position
            step(1, Controls(interact: true))
            XCTAssertFalse(sim.snapshot.driving, "Interacting from inside the room must not enter the distant car.")
            XCTAssertEqual(sim.snapshot.player.position, positionInRoom)
            XCTAssertEqual(objective.stage, .driveToMarker)
            XCTAssertEqual(objective.instruction, "Find the car · Press E when close")
            step(1, Controls()) // Release the one-shot interaction before approaching the car.
            step(235, Controls(throttle: -1))
            step(45, Controls(steer: -1))
            step(45, Controls(throttle: 1))
            XCTAssertFalse(sim.snapshot.driving)
            XCTAssertEqual(objective.instruction, "Find the car · Press E when close")
            step(1, Controls(interact: true))
            XCTAssertTrue(sim.snapshot.driving)
            XCTAssertEqual(objective.instruction, "Drive toward the road markers")
            step(1, Controls())
            step(1, Controls(interact: true))
            XCTAssertFalse(sim.snapshot.driving)
            XCTAssertEqual(objective.instruction, "Find the car · Press E when close")
            step(1, Controls())
            step(1, Controls(interact: true))
            XCTAssertTrue(sim.snapshot.driving)
            XCTAssertEqual(objective.instruction, "Drive toward the road markers")
            step(320, Controls(throttle: 1))
            XCTAssertTrue(sim.snapshot.goalReached)
            XCTAssertEqual(objective.stage, .complete)
            XCTAssertEqual(objective.instruction, "Route complete · R to replay")
            objective.reset()
            sim = StreetSimulation(layout: layout)
            XCTAssertEqual(objective.stage, .visitRoom)
            XCTAssertEqual(objective.instruction, "Cross east and walk through the open doorway")
        }
    }
    func testRoomObjectiveAdvancesOnlyAfterWalkingInside() throws {
        let layout = try DistrictLayout.loadBootstrap()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        var sim = StreetSimulation(layout: layout)
        func step(_ controls: Controls) {
            sim.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
            objective.advance(sim.snapshot)
        }

        for _ in 0..<45 { step(Controls(steer: 1)) }
        XCTAssertEqual(objective.stage, .visitRoom)
        var crossedDoorway = false
        var reachedInterior = false
        for _ in 0..<235 {
            step(Controls(throttle: 1))
            XCTAssertFalse(sim.snapshot.driving)
            let position = sim.snapshot.player.position
            if room.bounds.contains(position, margin: -0.6) {
                XCTAssertEqual(objective.stage, .driveToMarker)
                reachedInterior = true
                break
            }
            if room.bounds.contains(position) { crossedDoorway = true }
            XCTAssertEqual(objective.stage, .visitRoom, "The objective must not advance at the doorway.")
        }
        XCTAssertTrue(crossedDoorway, "The walk must pass through the doorway before reaching the interior.")
        XCTAssertTrue(reachedInterior, "The bounded walk must reach the interior objective.")
    }
    func testCannotExitMovingCarButCanExitAfterStopping() throws {
        let layout = try DistrictLayout.loadBootstrap()
        var sim = StreetSimulation(layout: layout)
        func step(_ frames: Int, _ controls: Controls) {
            for _ in 0..<frames {
                sim.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
            }
        }

        step(45, Controls(throttle: 1))
        step(1, Controls(interact: true))
        XCTAssertTrue(sim.snapshot.driving)
        step(60, Controls(throttle: 1))
        XCTAssertGreaterThan(sim.snapshot.speed, 0.7)
        step(1, Controls(throttle: 1, interact: true))
        XCTAssertTrue(sim.snapshot.driving, "A moving car must reject an exit request.")

        step(150, Controls())
        XCTAssertEqual(sim.snapshot.speed, 0, accuracy: 0.001)
        step(1, Controls(interact: true))
        XCTAssertFalse(sim.snapshot.driving, "A stopped car with a clear side must allow exit.")
    }
    func testAuthoredAwningIsBundledAndDecoded() throws {
        let mesh = try DistrictDecoration.roomAwning()
        XCTAssertEqual(mesh.vertices.count, 628)
        XCTAssertEqual(mesh.indices.count, 3036)
        XCTAssertEqual(mesh.linearColor, [0.055, 0.29, 0.32])
        XCTAssertEqual(mesh.baseColor?.width, 64)
        XCTAssertEqual(mesh.baseColor?.rgba.count, 16384)
        let untextured = try DistrictDecoration.roomAwning(textured: false)
        XCTAssertNil(untextured.baseColor)
        XCTAssertEqual(mesh.vertices.map(\.position), untextured.vertices.map(\.position))
        XCTAssertEqual(mesh.vertices.map(\.normal), untextured.vertices.map(\.normal))
        XCTAssertEqual(mesh.indices, untextured.indices)
    }
    func testRouteDecorationPreservesAwningAndKeepsRouteClear() throws {
        let awning = try DistrictDecoration.roomAwning()
        let combined = try DistrictDecoration.routeDecoration()
        let untextured = try DistrictDecoration.routeDecoration(textured: false)
        XCTAssertGreaterThan(combined.vertices.count, awning.vertices.count)
        XCTAssertEqual(combined.vertices.map(\.position), untextured.vertices.map(\.position))
        XCTAssertEqual(combined.vertices.map(\.normal), untextured.vertices.map(\.normal))
        XCTAssertEqual(combined.indices, untextured.indices)
        XCTAssertNil(untextured.baseColor)
        XCTAssertEqual(Array(combined.indices.prefix(awning.indices.count)), awning.indices)
        for (original, copied) in zip(awning.vertices, combined.vertices) {
            XCTAssertEqual(original.position, copied.position)
            XCTAssertEqual(original.normal, copied.normal)
            XCTAssertEqual(copied.uv.x, original.uv.x * 0.5, accuracy: 0.000001)
            XCTAssertEqual(copied.uv.y, original.uv.y, accuracy: 0.000001)
        }
        let original = try XCTUnwrap(awning.baseColor)
        let atlas = try XCTUnwrap(combined.baseColor)
        XCTAssertEqual(atlas.width, original.width * 2)
        XCTAssertEqual(atlas.height, original.height)
        for y in 0..<original.height {
            let src = y * original.width * 4
            let dst = y * atlas.width * 4
            XCTAssertTrue(atlas.rgba[dst..<(dst + original.width * 4)]
                .elementsEqual(original.rgba[src..<(src + original.width * 4)]))
        }
        let added = combined.vertices.dropFirst(awning.vertices.count)
        let prop = added.filter { $0.position.x < 9.4 }
        let xMin = try XCTUnwrap(prop.map { $0.position.x }.min())
        let xMax = try XCTUnwrap(prop.map { $0.position.x }.max())
        let zMin = try XCTUnwrap(prop.map { $0.position.z }.min())
        let zMax = try XCTUnwrap(prop.map { $0.position.z }.max())
        let yMin = try XCTUnwrap(prop.map { $0.position.y }.min())
        XCTAssertEqual(yMin, 0.345, accuracy: 0.0001)
        XCTAssertGreaterThan(xMin, 7.55)
        XCTAssertLessThan(xMax, 9.45)
        XCTAssertGreaterThan(zMin, 9.2)
        // Every generated trim triangle lies beside, above, or below the
        // traversable opening, including its interior wall face.
        let trim = added.filter { $0.position.x >= 9.4 }
        XCTAssertEqual(trim.count, 144)
        let layout = try DistrictLayout.loadBootstrap()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        for start in stride(from: 0, to: trim.count, by: 3) {
            let triangle = trim[start..<(start + 3)].map(\.position)
            let zMin = try XCTUnwrap(triangle.map(\.z).min())
            let zMax = try XCTUnwrap(triangle.map(\.z).max())
            let yMin = try XCTUnwrap(triangle.map(\.y).min())
            let yMax = try XCTUnwrap(triangle.map(\.y).max())
            XCTAssertTrue(zMax <= room.doorway.lower.y || zMin >= room.doorway.upper.y ||
                          yMax <= 0.05 || yMin >= 2.85)
            XCTAssertLessThan(try XCTUnwrap(triangle.map(\.x).max()), room.doorway.upper.x)
        }
        let volume = try DistrictDecoration.roomAwningCameraVolume(for: awning)
        XCTAssertEqual(volume.lower, SIMD3<Float>(7.98, 2.04, 5.5))
        XCTAssertEqual(volume.upper, SIMD3<Float>(9.48, 2.8, 8.5))
        for frame in try DistrictBenchmark.route(layout: DistrictLayout.loadBootstrap()) {
            let p = frame.driving ? frame.car.position : frame.player.position
            XCTAssertTrue(p.x < xMin - 0.35 || p.x > xMax + 0.35 ||
                          p.y < zMin - 0.35 || p.y > zMax + 0.35)
        }
    }

    func testAwningCameraVolumeIsTightAndDoesNotAffectStreetCamera() throws {
        let mesh = try DistrictDecoration.roomAwning()
        let volume = try DistrictDecoration.roomAwningCameraVolume(for: mesh)
        XCTAssertEqual(volume.lower, SIMD3<Float>(7.98, 2.04, 5.5))
        XCTAssertEqual(volume.upper, SIMD3<Float>(9.48, 2.8, 8.5))
        let occluders = try DistrictDecoration.roomAwningCameraOccluders(for: mesh)
        let layout = try DistrictLayout.loadBootstrap()
        var sim = StreetSimulation(layout: layout)
        let pose = sim.snapshot.player
        let forward = pose.forward
        let target = SIMD3<Float>(pose.position.x + forward.x * 6, 1.53, pose.position.y + forward.y * 6)
        let eye = SIMD3<Float>(pose.position.x - forward.x * 4.7, 2.75, pose.position.y - forward.y * 4.7)
        XCTAssertEqual(FollowCamera.clearEye(anchor: pose.position, target: target, eye: eye,
                                             blockers: layout.pedestrianObstacles, occluders: occluders), eye)

        for _ in 0..<45 { sim.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(steer: 1)) }
        for _ in 0..<240 { sim.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(throttle: 1)) }
        let inside = sim.snapshot.player
        XCTAssertEqual(inside.position.x, 12.199862, accuracy: 0.001)
        XCTAssertEqual(inside.position.y, 7.055504, accuracy: 0.001)
        let facing = inside.forward
        let roomTarget = SIMD3<Float>(inside.position.x + facing.x * 6, 1.53, inside.position.y + facing.y * 6)
        let roomEye = SIMD3<Float>(inside.position.x - facing.x * 4.7, 2.75, inside.position.y - facing.y * 4.7)
        let adjusted = FollowCamera.clearEye(anchor: inside.position, target: roomTarget, eye: roomEye,
                                             blockers: layout.pedestrianObstacles, occluders: occluders)
        XCTAssertGreaterThan(adjusted.x, roomEye.x, "The camera must move past the awning at the seeded pose.")
    }
    func testOffscreenBenchmarkFollowsBoundedDistrictRoute() throws {
        let frames = try DistrictBenchmark.route(layout: DistrictLayout.loadBootstrap())
        XCTAssertEqual(frames.count, 926)
        XCTAssertEqual(frames.count / 2, 463)
        XCTAssertTrue(frames.contains { $0.driving })
        XCTAssertEqual(frames.last?.goalReached, true)
    }
    func testRoomLightIsGameOwnedAndConfined() throws {
        let layout = try DistrictLayout.loadBootstrap()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        let light = try XCTUnwrap(DistrictLayout.bootstrapPointLight(in: layout))
        XCTAssertEqual(light.region, room.bounds)
        XCTAssertFalse(light.region.contains(layout.playerStart))
        XCTAssertGreaterThan(light.linearColor.x, light.linearColor.z)
    }
}
