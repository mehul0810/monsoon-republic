import AegisCore
import Foundation
import MonsoonMissions
import MonsoonWorld

/// Game-state context for exported scripted frames; sequence indices are not presentation times.
struct RouteFrameManifest: Encodable {
    enum Event: String, Encodable { case initial, continuous, vehicleTransition, reset }

    struct Point: Encodable {
        let x: Float
        let z: Float

        init(_ value: SIMD2<Float>) { x = value.x; z = value.y }
    }

    struct Landmarks: Encodable {
        let playerStart: Point
        let vehicleStart: Point
        let doorwayCenter: Point?
        let goal: Point

        init(layout: StreetLayout) {
            playerStart = Point(layout.playerStart)
            vehicleStart = Point(layout.carStart)
            goal = Point(layout.goal)
            doorwayCenter = layout.interiors[DistrictLayout.bootstrapRoomIndex].map {
                Point(($0.doorway.lower + $0.doorway.upper) * 0.5)
            }
        }
    }

    struct Pose: Encodable {
        let x: Float
        let z: Float
        let headingRadians: Float

        init(_ pose: AegisCore.Pose) {
            x = pose.position.x; z = pose.position.y; headingRadians = pose.heading
        }
    }

    struct Frame: Encodable {
        let file: String
        let route: String
        let phase: String
        let phaseStep: Int
        let sequenceIndex: Int
        let event: Event
        let objective: String
        let player: Pose
        let vehicle: Pose
        let driving: Bool
        let vehicleSpeed: Float
        let goalReached: Bool

        init(file: String, route: String, phase: String, phaseStep: Int, sequenceIndex: Int,
             event: Event, objective: StreetRouteObjective.Stage, scene: SceneSnapshot) {
            self.file = file; self.route = route; self.phase = phase; self.phaseStep = phaseStep
            self.sequenceIndex = sequenceIndex; self.event = event
            switch objective {
            case .visitRoom: self.objective = "visitRoom"
            case .driveToMarker: self.objective = "driveToMarker"
            case .complete: self.objective = "complete"
            }
            player = Pose(scene.player); vehicle = Pose(scene.car)
            driving = scene.driving; vehicleSpeed = scene.speed; goalReached = scene.goalReached
        }
    }

    let version = 1
    let fixedStepSeconds = Double(StreetSimulation.fixedStep)
    let landmarks: Landmarks
    let frames: [Frame]

    init(layout: StreetLayout, frames: [Frame]) {
        landmarks = Landmarks(layout: layout)
        self.frames = frames
    }

    static func event(phase: String, reset: Bool, modeChanged: Bool) -> Event {
        if reset { return phase == "initial" ? .initial : .reset }
        return modeChanged ? .vehicleTransition : .continuous
    }

    func write(to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: directory.appendingPathComponent("route-frames.json"), options: .withoutOverwriting)
    }
}
