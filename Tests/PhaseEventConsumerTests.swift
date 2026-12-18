import AegisCore
import AegisPhysics
import Foundation
import MonsoonMissions
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class PhaseEventConsumerTests: XCTestCase {
    private enum ScenarioFailure: Error { case unexpectedPhysicsBatch }

    private struct ContactFixture {
        let world: PhysicsWorld
        let contact: PhysicsContact
        let playerBody: PhysicsBody
        let roomSensor: PhysicsBody
    }

    @MainActor
    private final class Sink: TeaAudioOutput {
        var queued: [@MainActor @Sendable () -> Void] = []
        var blocks: [[Int16]] = []
        var stops = 0

        func enqueue(_ block: [Int16], consumed: @escaping @MainActor @Sendable () -> Void) -> Bool {
            queued.append(consumed)
            blocks.append(block)
            return true
        }

        func play() -> Bool { true }
        func stop() { stops += 1 }
    }

    private final class Mission {
        let playerBody: PhysicsBody
        let roomSensor: PhysicsBody
        let roomEntry: SIMD2<Float>
        var session: QuarterSession
        var objective: StreetRouteObjective
        var action: UInt16?

        init(layout: StreetLayout, room: StreetInterior, playerBody: PhysicsBody,
             roomSensor: PhysicsBody) {
            self.playerBody = playerBody
            self.roomSensor = roomSensor
            roomEntry = room.bounds.lower + (room.bounds.upper - room.bounds.lower) * 0.5
            session = QuarterSession(layout)
            objective = StreetRouteObjective(room: room, marker: layout.goal)
        }

        func receive(_ contact: PhysicsContact) {
            guard case .began = contact.phase, contact.isSensor,
                  Set([contact.first, contact.second]) == Set([playerBody, roomSensor]) else {
                action = nil
                return
            }
            let previous = objective.stage
            session.scene.player.position = roomEntry
            objective.advance(session.scene)
            action = previous == objective.stage ? nil : objective.stage.rawValue
        }
    }

    @MainActor
    private final class AudioConsumer {
        let sink: Sink
        let audio: TeaAudio
        var transitions: [UInt16] = []

        init() {
            let sink = Sink()
            self.sink = sink
            audio = TeaAudio { sink }
        }

        func receive(action: UInt16?, session: QuarterSession) {
            guard let action else { return }
            transitions.append(action)
            audio.update(session, active: true)
        }

        func close() { audio.stop() }
    }

    private func physicsContactFixture(sensor: Bool = true) throws -> ContactFixture {
        let world = try PhysicsWorld(maxBodies: 2, gravity: .zero)
        try world.enableContactEvents(capacity: 8)
        let roomSensor = try world.createBox(position: .zero, halfExtent: [2, 1, 2],
                                             motion: sensor ? .queryOnly : .stationary)
        let playerBody = try world.createSphere(position: .zero, radius: 0.25, motion: .dynamic)
        try world.step(seconds: 1.0 / 60.0)
        let batch = try world.drainContactEvents()
        guard batch.discardedCount == 0, batch.events.count == 1,
              let contact = batch.events.first, case .began = contact.phase,
              contact.isSensor == sensor, Set([contact.first, contact.second]) == Set([playerBody, roomSensor]) else {
            throw ScenarioFailure.unexpectedPhysicsBatch
        }
        return ContactFixture(world: world, contact: contact, playerBody: playerBody, roomSensor: roomSensor)
    }

    @MainActor
    private func makeMission(for fixture: ContactFixture) throws -> Mission {
        let layout = try DistrictLayout.loadQuarterFixture()
        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else {
            throw ScenarioFailure.unexpectedPhysicsBatch
        }
        return Mission(layout: layout, room: room, playerBody: fixture.playerBody,
                       roomSensor: fixture.roomSensor)
    }

    @MainActor
    private func scenario() throws -> ([String], Int, Int) {
        let physics = try physicsContactFixture()
        let mission = try makeMission(for: physics)
        typealias Bus = PhaseEvents<PhysicsContact>
        let bus = try XCTUnwrap(Bus(maximumEvents: 8, maximumReceivers: 3))
        let audio = AudioConsumer()
        var trace: [String] = []
        _ = try bus.subscribe(.physics) { event in
            let phase: String
            switch event.phase {
            case .began: phase = "began"
            case .persisted: phase = "persisted"
            case .ended: phase = "ended"
            }
            trace.append("physics:\(event.step):\(phase):sensor=\(event.isSensor)")
        }
        _ = try bus.subscribe(.gameplay) { event in
            mission.receive(event)
            trace.append("game:\(mission.objective.stage):\(mission.action ?? 0)")
        }
        _ = try bus.subscribe(.presentation) { _ in
            audio.receive(action: mission.action, session: mission.session)
            trace.append(mission.action.map { "audio:started:\($0)" } ?? "audio:silent")
        }

        // Capacity rejection is atomic. The producer retains the contact and may retry it.
        XCTAssertThrowsError(try bus.enqueue(Array(repeating: physics.contact, count: 9))) { error in
            guard let failure = error as? Bus.Failure else { XCTFail("Unexpected error: \(error)"); return }
            if case .capacity = failure {} else { XCTFail("Unexpected failure: \(failure)") }
        }
        XCTAssertEqual(bus.count, 0)
        try bus.enqueue([physics.contact])
        try bus.flush()
        try bus.enqueue([physics.contact])
        try bus.flush()

        let logicalBytes = bus.logicalStorageBytes
        let audioBuffers = audio.sink.blocks.count
        XCTAssertLessThan(logicalBytes, 4_096)
        XCTAssertEqual(audio.transitions, [StreetRouteObjective.Stage.driveToMarker.rawValue])
        XCTAssertEqual(audioBuffers, TeaAudio.limit, "One room-entry transition should start the bounded game audio queue")
        try bus.close()
        audio.close()
        XCTAssertEqual(audio.sink.stops, 1)
        return (trace, logicalBytes, audioBuffers)
    }

    @MainActor
    func testPinnedPhysicsGameplayAndGameAudioAreDeterministicAndRecover() throws {
        let first = try scenario()
        let second = try scenario()
        XCTAssertEqual(first.0, second.0)
        XCTAssertEqual(first.0, [
            "physics:1:began:sensor=true", "game:driveToMarker:2", "audio:started:2",
            "physics:1:began:sensor=true", "game:driveToMarker:0", "audio:silent"
        ])
        XCTAssertEqual(first.1, second.1)
        XCTAssertEqual(first.2, second.2)
        print("Monsoon physics-to-room-objective-to-TeaAudio route logical event storage: \(first.1) bytes; audio buffers: \(first.2); event budget 4,096 bytes; audio queue budget \(TeaAudio.limit) buffers")
    }

    @MainActor
    func testMissionRejectsMismatchedSolidPersistedAndEndedContacts() throws {
        let valid = try physicsContactFixture()
        let mission = try makeMission(for: valid)
        let foreign = try physicsContactFixture()
        mission.receive(foreign.contact)
        XCTAssertEqual(mission.objective.stage, StreetRouteObjective.Stage.visitRoom, "A body pair from another physics world is not this player entering this room")

        let solid = try physicsContactFixture(sensor: false)
        let solidMission = try makeMission(for: solid)
        solidMission.receive(solid.contact)
        XCTAssertEqual(solidMission.objective.stage, StreetRouteObjective.Stage.visitRoom, "A solid contact must not stand in for a room trigger")

        try valid.world.step(seconds: 1.0 / 60.0)
        let persisted = try XCTUnwrap(valid.world.drainContactEvents().events.first)
        XCTAssertEqual(persisted.phase, .persisted)
        mission.receive(persisted)
        XCTAssertEqual(mission.objective.stage, StreetRouteObjective.Stage.visitRoom, "Persisted overlap is not a new room entry")

        try valid.world.remove(valid.playerBody)
        try valid.world.step(seconds: 1.0 / 60.0)
        let ended = try XCTUnwrap(valid.world.drainContactEvents().events.first)
        XCTAssertEqual(ended.phase, .ended)
        mission.receive(ended)
        XCTAssertEqual(mission.objective.stage, StreetRouteObjective.Stage.visitRoom, "An ended overlap cannot start the objective")
    }

    func testNoReceiverAndStaleSubscriptionRecoverAtBoundaries() throws {
        typealias Bus = PhaseEvents<UInt32>
        let bus = try XCTUnwrap(Bus(maximumEvents: 8, maximumReceivers: 1))
        XCTAssertThrowsError(try bus.enqueue([1])) { error in
            guard let failure = error as? Bus.Failure else { XCTFail("Unexpected error: \(error)"); return }
            if case .noReceiver = failure {} else { XCTFail("Unexpected failure: \(failure)") }
        }
        var received = 0
        let token = try bus.subscribe(.gameplay) { received += Int($0) }
        try bus.enqueue([1])
        try bus.flush()
        try bus.unsubscribe(token)
        XCTAssertThrowsError(try bus.unsubscribe(token))
        try bus.close()
        XCTAssertEqual(received, 1)
    }

    func testBoundedPhysicsContactDispatchP95() throws {
        let contact = try physicsContactFixture().contact
        typealias Bus = PhaseEvents<PhysicsContact>
        let bus = try XCTUnwrap(Bus(maximumEvents: 8, maximumReceivers: 3))
        var sink: UInt64 = 0
        for phase in [Bus.Phase.physics, .gameplay, .presentation] {
            _ = try bus.subscribe(phase) { sink &+= $0.step }
        }
        var durations = [UInt64]()
        durations.reserveCapacity(1_000)
        for _ in 0..<1_000 {
            try bus.enqueue([contact])
            let start = DispatchTime.now().uptimeNanoseconds
            try bus.flush()
            durations.append(DispatchTime.now().uptimeNanoseconds - start)
        }
        let p95 = durations.sorted()[949]
        print("Monsoon PhaseEvents PhysicsContact, one event, three-phase p95 \(p95) ns; logical bytes \(bus.logicalStorageBytes); budget 5,000,000 ns / 4,096 bytes")
        XCTAssertLessThan(p95, 5_000_000)
        XCTAssertLessThan(bus.logicalStorageBytes, 4_096)
        XCTAssertEqual(sink, 3_000)
        try bus.close()
    }
}
