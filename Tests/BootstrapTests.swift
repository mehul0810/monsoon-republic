import AegisCore
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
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

        takeCarToDestination()
        XCTAssertTrue(sim.snapshot.goalReached)
        XCTAssertEqual(objective.stage, .visitRoom, "Driving to the marker early cannot complete this objective.")
        sim = StreetSimulation(layout: layout)

        for _ in 0..<2 {
            step(45, Controls(steer: 1))
            step(235, Controls(throttle: 1))
            XCTAssertEqual(objective.stage, .driveToMarker)
            step(235, Controls(throttle: -1))
            step(45, Controls(steer: -1))
            takeCarToDestination()
            XCTAssertTrue(sim.snapshot.goalReached)
            XCTAssertEqual(objective.stage, .complete)
            objective.reset()
            sim = StreetSimulation(layout: layout)
            XCTAssertEqual(objective.stage, .visitRoom)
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
        XCTAssertEqual(mesh.vertices.count, 14)
        XCTAssertEqual(mesh.indices.count, 18)
        XCTAssertEqual(mesh.linearColor, [0.055, 0.29, 0.32])
        XCTAssertEqual(mesh.baseColor?.width, 32)
        XCTAssertEqual(mesh.baseColor?.rgba.count, 4096)
        XCTAssertNil(try DistrictDecoration.roomAwning(textured: false).baseColor)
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
