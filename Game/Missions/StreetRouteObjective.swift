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

    public init(room: StreetInterior, marker: SIMD2<Float>) {
        self.room = room
        self.marker = marker
    }

    public mutating func advance(_ scene: SceneSnapshot) {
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

    public mutating func reset() { stage = .visitRoom }

    public var instruction: String {
        switch stage {
        case .visitRoom: "Cross east and walk through the open doorway"
        case .driveToMarker: "Find the car · Press E when close · Drive to the road markers"
        case .complete: "Route complete · R to replay"
        }
    }
}
