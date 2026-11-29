import AegisCore
import MonsoonAssets
import MonsoonWorld
import simd
@testable import MonsoonApplication
import XCTest

final class MaterialQATests: XCTestCase {
    func testSnapshotsUseDistrictAndExposeTheLegacySunHighlight() throws {
        let layout = try DistrictLayout.loadBootstrap()
        let shots = MaterialQA.shots(layout: layout)
        XCTAssertEqual(shots.map(\.name), ["car-highlight.png", "wall-grain.png"])
        XCTAssertTrue(shots.allSatisfy { !$0.scene.driving && !$0.scene.goalReached })
        for shot in shots {
            XCTAssertTrue(layout.footprint.contains(shot.scene.player.position))
            XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(shot.scene.player.position) })
        }
        let car = shots[0].scene
        XCTAssertFalse(layout.buildings.contains { $0.contains(car.car.position) })
        // The pinned legacy sun and box roof should form a visible specular lobe from this eye.
        // This geometry check complements, but cannot replace, inspecting the rendered pixels.
        let forward = car.player.forward
        let arm = FollowCamera.clearDistance(from: car.player.position,
                                             toward: car.player.position - forward * 4.7,
                                             blockers: layout.pedestrianObstacles)
        let position = car.player.position - forward * arm
        let eye = SIMD3<Float>(position.x, 2.75, position.y)
        let roof = SIMD3<Float>(car.car.position.x, 1.38, car.car.position.y + 0.30)
        let sun = simd_normalize(SIMD3<Float>(-0.64, 0.74, 0.33))
        let halfVector = simd_normalize(sun + simd_normalize(eye - roof))
        XCTAssertGreaterThan(pow(max(0, halfVector.y), 34), 0.20)
        let wall = shots[1].scene.player
        XCTAssertGreaterThan(wall.forward.x, 0.99)
        XCTAssertTrue(layout.buildings.contains { wall.position.y >= $0.lower.y && wall.position.y <= $0.upper.y
            && wall.position.x < $0.lower.x && $0.lower.x - wall.position.x < 3 })
    }
}
