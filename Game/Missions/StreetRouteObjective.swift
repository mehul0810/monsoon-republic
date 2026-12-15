import AegisCore
import simd

/// Game-owned prototype route. No story, reward or phase rules live in AEGIS.
public struct StreetRouteObjective {
    public enum Stage: UInt16, CaseIterable {
        case visitRoom = 1, driveToMarker, complete
    }

    private enum Trigger: UInt16 { case enteredRoom = 1, reachedMarker }

    // The graph is a game constant. Compile it once and copy its initial state
    // for each playthrough, including replay branches and restarts.
    private static let initial: GameplayRules = {
        func rule(_ from: Stage, _ trigger: Trigger, _ to: Stage) -> GameplayRules.Rule {
            .init(from: from.rawValue, input: trigger.rawValue, to: to.rawValue, action: to.rawValue)
        }
        do {
            return try GameplayRules(version: 1, states: Stage.allCases.map(\.rawValue),
                                     start: Stage.visitRoom.rawValue, rules: [
                rule(.visitRoom, .enteredRoom, .driveToMarker),
                rule(.driveToMarker, .reachedMarker, .complete),
            ])
        } catch {
            preconditionFailure("Invalid built-in street objective: \(error)")
        }
    }()

    private var rules = Self.initial
    public var stage: Stage {
        // Every state in the validated graph came from Stage.allCases.
        Stage(rawValue: rules.state)!
    }

    private let room: StreetInterior
    private let marker: SIMD2<Float>
    private var playerIsDriving = false

    public init(room: StreetInterior, marker: SIMD2<Float>) {
        self.room = room
        self.marker = marker
    }

    public mutating func advance(_ scene: SceneSnapshot) {
        playerIsDriving = scene.driving
        let trigger: Trigger
        if scene.driving {
            guard stage == .driveToMarker, simd_distance_squared(scene.car.position, marker) < 9 else { return }
            trigger = .reachedMarker
        } else {
            guard stage == .visitRoom, room.bounds.contains(scene.player.position, margin: -0.6) else { return }
            trigger = .enteredRoom
        }
        do {
            _ = try rules.advance(input: trigger.rawValue)
        } catch {
            preconditionFailure("Missing built-in street transition: \(error)")
        }
    }

    public mutating func reset() {
        rules = Self.initial
        playerIsDriving = false
    }

    public var instruction: String {
        switch stage {
        case .visitRoom:
            playerIsDriving ? "Stop the car · Press E to exit · Walk through the doorway"
                            : "Cross east and walk through the open doorway"
        case .driveToMarker:
            playerIsDriving ? "Drive toward the road markers" : "Find the car · Press E when close"
        case .complete: "Route complete · R to replay"
        }
    }
}
