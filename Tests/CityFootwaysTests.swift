import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class CityFootwaysTests: XCTestCase {
    func testEveryNamedApproachIsConnectedAndClear() throws {
        let layout = try DistrictLayout.loadQuarter()
        let network = CityFootways(layout: layout)
        XCTAssertFalse(network.walkways.isEmpty)
        for lot in CityPlan.lots {
            let end = CityFootways.approach(for: lot)
            let path = try XCTUnwrap(network.route(from: [0, 26], to: end), lot.name)
            XCTAssertEqual(path.first, [0, 26], lot.name)
            XCTAssertEqual(path.last, end, lot.name)
            let clear = zip(path, path.dropFirst()).allSatisfy { a, b in
                let steps = max(1, Int(ceil(simd_distance(a, b) / 0.2)))
                return (0...steps).allSatisfy { i in
                    let p = simd_mix(a, b, SIMD2<Float>(repeating: Float(i) / Float(steps)))
                    return !layout.pedestrianObstacles.contains { $0.contains(p, margin: 0.28) }
                }
            }
            XCTAssertTrue(clear, lot.name)
        }
    }

    func testRouteCanBeFollowedWithNormalMovement() throws {
        let layout = try DistrictLayout.loadQuarter()
        let network = CityFootways(layout: layout)
        var session = QuarterSession(layout)
        let path = try XCTUnwrap(network.route(from: session.scene.player.position, to: [0, 26]))
        for goal in path.dropFirst() {
            // Walk each component separately, matching the native controller's
            // axis-aligned collision motion and allowing for fixed-step timing.
            for axis in 0..<2 {
                let delta = goal[axis] - session.scene.player.position[axis]
                if abs(delta) < 0.08 { continue }
                let direction: Float = delta > 0 ? 1 : -1
                let key: UInt16 = axis == 0 ? (direction > 0 ? 13 : 1) : (direction > 0 ? 2 : 0)
                session.input.key(key, pressed: true)
                for _ in 0..<5000 where direction * (goal[axis] - session.scene.player.position[axis]) > 0.08 {
                    session.advance(StreetSimulation.fixedStep)
                }
                session.input.key(key, pressed: false)
                XCTAssertLessThan(abs(goal[axis] - session.scene.player.position[axis]), 0.14)
            }
        }
        XCTAssertLessThan(simd_distance(session.scene.player.position, [0, 26]), 0.2)
    }

    func testTamarindToSchoolWithNormalMovement() throws {
        let layout = try DistrictLayout.loadQuarter()
        let network = CityFootways(layout: layout)
        let home = try XCTUnwrap(CityPlan.lots.first { $0.name == "Tamarind court" })
        let school = try XCTUnwrap(CityPlan.lots.first { $0.name == "Municipal school" })
        var session = QuarterSession(layout)
        session.scene.player.position = CityFootways.approach(for: home)
        let target = CityFootways.approach(for: school)
        let path = try XCTUnwrap(network.route(from: session.scene.player.position, to: target))
        for goal in path.dropFirst() {
            for axis in 0..<2 {
                let delta = goal[axis] - session.scene.player.position[axis]
                if abs(delta) < 0.08 { continue }
                let direction: Float = delta > 0 ? 1 : -1
                let key: UInt16 = axis == 0 ? (direction > 0 ? 13 : 1) : (direction > 0 ? 2 : 0)
                session.input.key(key, pressed: true)
                for _ in 0..<5000 where direction * (goal[axis] - session.scene.player.position[axis]) > 0.08 {
                    session.advance(StreetSimulation.fixedStep)
                }
                session.input.key(key, pressed: false)
                XCTAssertLessThan(abs(goal[axis] - session.scene.player.position[axis]), 0.14)
            }
        }
        XCTAssertLessThan(simd_distance(session.scene.player.position, target), 0.2)
    }

    func testKnownCommuteAndInvalidEndpoints() throws {
        let layout = try DistrictLayout.loadQuarter()
        let network = CityFootways(layout: layout)
        let home = try XCTUnwrap(CityPlan.lots.first { $0.name == "Tamarind court" })
        let school = try XCTUnwrap(CityPlan.lots.first { $0.name == "Municipal school" })
        let shop = try XCTUnwrap(CityPlan.lots.first { $0.name == "Dispensary" })
        let first = try XCTUnwrap(network.route(from: CityFootways.approach(for: home), to: CityFootways.approach(for: school)))
        let second = try XCTUnwrap(network.route(from: CityFootways.approach(for: school), to: CityFootways.approach(for: shop)))
        func length(_ path: [SIMD2<Float>]) -> Float {
            zip(path, path.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        }
        var tiles = Set<SIMD2<Int>>()
        for segment in network.walkways {
            let b = SIMD2(Int(segment.end.x), Int(segment.end.y))
            var p = SIMD2(Int(segment.start.x), Int(segment.start.y))
            let d = SIMD2((b.x - p.x).signum(), (b.y - p.y).signum())
            while true { tiles.insert(p); if p == b { break }; p &+= d }
        }
        print("City footway tiles: \(tiles.count)")
        print("City footway strips: \(network.walkways.count); home-school: \(length(first)) m, school-retail: \(length(second)) m")
        XCTAssertLessThan(length(first), 180)
        XCTAssertLessThan(length(second), 180)
        XCTAssertNil(network.route(from: [.nan, 0], to: [0, 26]))
        XCTAssertNil(network.route(from: [0, 26], to: [251, 0]))
        XCTAssertNil(network.route(from: [0, 26], to: (home.bounds.lower + home.bounds.upper) / 2))
        XCTAssertEqual(network.route(from: [0, 26], to: [0, 26]), [[0, 26]])
    }
}
