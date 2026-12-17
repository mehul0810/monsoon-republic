import AegisCore
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class OwnedJobTests: XCTestCase {
    func testSaturationCancellationDrainAndRouteRecovery() async throws {
        let jobs = try BootstrapSmoke.makeQueue()
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let started = AsyncStream<Void>.makeStream()
        let blocker = try jobs.submit {
            started.continuation.finish()
            for await _ in gate.stream {}
        }
        for await _ in started.stream {}
        let cancelled = try BootstrapSmoke.decode(on: jobs)
        let retained = try BootstrapSmoke.decode(on: jobs)
        XCTAssertThrowsError(try BootstrapSmoke.decode(on: jobs)) {
            XCTAssertEqual($0 as? EngineJobSystemError, .queueFull(limit: 2))
        }
        XCTAssertGreaterThan(jobs.metrics.reservedMemoryBytes, 0)
        cancelled.cancel()
        gate.continuation.finish()
        try await blocker.value()
        do {
            _ = try await cancelled.value()
            XCTFail("Queued decode ran after cancellation")
        } catch is CancellationError {}
        let mesh = try await retained.value()
        let drained = await jobs.drain(timeout: 5)
        XCTAssertEqual(drained, .drained)
        _ = await jobs.shutdown()
        XCTAssertEqual(jobs.metrics.cancelledCount, 1)
        XCTAssertEqual(jobs.metrics.reservedMemoryBytes, 0)
        XCTAssertEqual(jobs.metrics.runningJobCount, 0)
        XCTAssertEqual(jobs.metrics.queuedJobCount, 0)
        XCTAssertThrowsError(try BootstrapSmoke.decode(on: jobs)) {
            XCTAssertEqual($0 as? EngineJobSystemError, .alreadyShutDown)
        }

        let layout = try DistrictLayout.loadBootstrap()
        let prepared = try await BootstrapSmoke.prepare(layout: layout)
        XCTAssertEqual(mesh, try DistrictDecoration.routeDecoration(textured: false))
        XCTAssertEqual(prepared.flat, mesh)
        var simulation = StreetSimulation(layout: layout)
        XCTAssertEqual(prepared.scenes.count, 286)
        XCTAssertEqual(prepared.scenes.first, simulation.snapshot)
        for (tick, scene) in prepared.scenes.dropFirst().enumerated() {
            simulation.advance(elapsed: StreetSimulation.fixedStep,
                               controls: tick < 45 ? Controls(steer: 1) : Controls(throttle: 1))
            XCTAssertEqual(scene, simulation.snapshot)
        }
    }
}
