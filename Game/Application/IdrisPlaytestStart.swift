import AegisCore
import MonsoonWorld
import simd

/// An optional fresh in-memory starting point beside the scheduled harbour worker.
enum IdrisPlaytestStart {
  enum Failure: Error { case unavailable }

  static func session(_ layout: StreetLayout,
                      phoneAvailable: Bool = PhotoCastPreview.enabled) throws -> QuarterSession {
    guard layout.footprint == RegionalAtlas.bounds else { throw Failure.unavailable }
    var state = QuarterSession(layout,phoneAvailable:phoneAvailable)
    let actor = RegionalResident.roster[0].scheduled(0)
    let forward = Pose(position:.zero,heading:actor.heading).forward
    state.scene.player.position = actor.position + forward * 1.4
    state.facing = actor.heading + .pi
    state.scene.player.heading = state.facing
    state.yaw = state.facing
    state.advance(StreetSimulation.fixedStep)
    guard case .greetRegional(0) = state.interaction else { throw Failure.unavailable }
    return state
  }
}
