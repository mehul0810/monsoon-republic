import AegisCore
import MonsoonMissions
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class QuarterTests: XCTestCase {
    func testPerimeterReachedWithWalkingInputFromSpawn() throws {
        let layout = try DistrictLayout.loadQuarter()
        XCTAssertEqual(layout.footprint.upper - layout.footprint.lower, [250, 250])
        var sim = StreetSimulation(layout: layout)
        func walk(_ steps: Int, _ controls: Controls) {
            for _ in 0..<steps { sim.advance(elapsed: StreetSimulation.fixedStep, controls: controls) }
        }
        // Turn exactly 90 degrees over 45 fixed updates, using ordinary analog input.
        let quarterTurn = Float.pi / 2 / (45 * 2.1 * Float(StreetSimulation.fixedStep))
        walk(2400, Controls(throttle: -1))
        XCTAssertEqual(sim.snapshot.player.position.y, 124.65, accuracy: 0.02)
        walk(45, Controls(steer: quarterTurn))
        walk(2500, Controls(throttle: 1))
        XCTAssertEqual(sim.snapshot.player.position.x, 124.65, accuracy: 0.02)
        walk(45, Controls(steer: -quarterTurn))
        walk(4700, Controls(throttle: 1))
        XCTAssertEqual(sim.snapshot.player.position.y, -124.65, accuracy: 0.02)
        walk(45, Controls(steer: -quarterTurn))
        walk(4700, Controls(throttle: 1))
        XCTAssertEqual(sim.snapshot.player.position.x, -124.65, accuracy: 0.02)
        let route = try DistrictBenchmark.route(layout: layout)
        XCTAssertTrue(try XCTUnwrap(route.last).goalReached)
    }

    func testReturnFromMarkerToShopAndRestart() throws {
        let layout = try DistrictLayout.loadQuarter()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        var sim = StreetSimulation(layout: layout)
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        func move(_ frames: Int, _ controls: Controls) {
            for _ in 0..<frames {
                sim.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                objective.advance(sim.snapshot)
            }
        }
        move(45, Controls(steer: 1))
        move(235, Controls(throttle: 1))
        XCTAssertEqual(objective.stage, .driveToMarker)
        move(235, Controls(throttle: -1))
        move(45, Controls(steer: -1))
        move(45, Controls(throttle: 1))
        move(1, Controls(interact: true))
        for _ in 0..<320 where objective.stage != .complete { move(1, Controls(throttle: 1)) }
        XCTAssertEqual(objective.stage, .complete)
        move(145, Controls())
        move(1, Controls(interact: true))
        XCTAssertFalse(sim.snapshot.driving)
        move(1, Controls())
        move(1, Controls(interact: true))
        XCTAssertTrue(sim.snapshot.driving)
        for _ in 0..<1200 where sim.snapshot.car.position.y < 5.7 { move(1, Controls(throttle: -1)) }
        move(60, Controls())
        move(1, Controls(interact: true))
        XCTAssertFalse(sim.snapshot.driving)
        XCTAssertEqual(sim.snapshot.player.position.y, 7, accuracy: 0.2)
        move(45, Controls(steer: 1))
        move(220, Controls(throttle: 1))
        XCTAssertTrue(room.bounds.contains(sim.snapshot.player.position, margin: -0.6))
        sim = StreetSimulation(layout: layout)
        objective.reset()
        XCTAssertEqual(sim.snapshot.player.position, layout.playerStart)
        XCTAssertFalse(sim.snapshot.goalReached)
        XCTAssertEqual(objective.stage, .visitRoom)
    }

    func testPackagedQuarterArtAndLinearChannels() throws {
        let art = try DistrictDecoration.quarterArt()
        XCTAssertLessThanOrEqual(art.indices.count, SceneMesh.indexLimit)
        XCTAssertGreaterThan(art.materials.count, 5)
        let look = try QuarterAppearance()
        let rgba = look.frontage.metallicRoughnessMap.rgba
        XCTAssertTrue(stride(from: 0, to: rgba.count, by: 4).allSatisfy {
            rgba[$0] == 255 && (208...243).contains(rgba[$0+1]) && rgba[$0+2] == 0 && rgba[$0+3] == 255
        })
    }

    func testTeaCounterAssetsFitTheExistingInteraction() throws {
        let layout = try DistrictLayout.loadQuarter()
        let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
        let counter = try DistrictDecoration.authoredMesh("tea-counter")
        let urn = try DistrictDecoration.authoredMesh("tea-urn")
        let serviceCounter = QuarterSession.serviceCounter
        let rearFace = room.bounds.upper.x - StreetInterior.wallThickness
        let positions = counter.vertices.map(\.position)
        let worktop = positions.filter { abs($0.y - 1.005) < 0.0001 && $0.x < rearFace - 0.32 }
        XCTAssertEqual(try XCTUnwrap(worktop.map(\.x).min()), serviceCounter.lower.x - 0.035, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(worktop.map(\.x).max()), serviceCounter.upper.x + 0.035, accuracy: 0.0001)
        XCTAssertTrue(positions.allSatisfy { position in
            if position.x < rearFace - 0.32 {
                return serviceCounter.contains([position.x, position.z], margin: 0.036)
            }
            return position.x <= rearFace + 0.005 && rearFace - position.x <= 0.286
        })
        let nozzle = urn.vertices.filter {
            abs($0.position.y - 1.121) < 0.0001 && $0.normal.y < -0.8
        }.map(\.position)
        // The installed nozzle sits inward of the reach point and above the existing cup.
        let nozzleX = QuarterSession.tap.x + 0.066
        XCTAssertEqual(try XCTUnwrap(nozzle.map(\.x).min()), nozzleX - 0.017, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(nozzle.map(\.x).max()), nozzleX + 0.017, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(nozzle.map(\.z).min()), QuarterSession.tap.y - 0.017, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(nozzle.map(\.z).max()), QuarterSession.tap.y + 0.017, accuracy: 0.0001)
        XCTAssertEqual(counter.materials.compactMap(\.baseColor).count, 3)
        XCTAssertEqual(urn.materials.compactMap(\.baseColor).count, 1)
    }
}
