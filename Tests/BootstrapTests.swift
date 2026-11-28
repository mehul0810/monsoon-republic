import AegisCore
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
}
