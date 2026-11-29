import AegisCore
import simd

/// Game-owned prototype route. No story, reward or phase rules live in AEGIS.
public struct StreetRouteObjective {
    public enum Stage: Equatable {
        case visitRoom, driveToMarker, complete
    }

    private let room: StreetInterior
    private let marker: SIMD2<Float>
    public private(set) var stage: Stage = .visitRoom
    private var playerIsDriving = false

    public init(room: StreetInterior, marker: SIMD2<Float>) {
        self.room = room
        self.marker = marker
    }

    public mutating func advance(_ scene: SceneSnapshot) {
        playerIsDriving = scene.driving
        switch stage {
        case .visitRoom:
            if !scene.driving, room.bounds.contains(scene.player.position, margin: -0.6) {
                stage = .driveToMarker
            }
        case .driveToMarker:
            if scene.driving, simd_distance_squared(scene.car.position, marker) < 9 {
                stage = .complete
            }
        case .complete:
            break
        }
    }

    public mutating func reset() {
        stage = .visitRoom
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
