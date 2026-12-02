import AegisCore
import MonsoonWorld
import simd

extension RegionalSurvey {
  /// Use the normal follow cameras and movement integrator on the station forecourt.
  static func stationBus(_ layout: StreetLayout, sample: (QuarterSession, String) throws -> Void) throws {
    let bus = try ParkedVehicle.cityBus.load()
    let bay = bus.parkedXZ
    func lightingPair(_ pose: QuarterSession, _ name: String) throws {
      var state = pose
      state.weather = QuarterWeather()
      state.daylightSeconds = 0
      try sample(state, name + "-day")
      state.weather.advance(62)
      state.daylightSeconds = 360
      try sample(state, name + "-wet-dusk")
    }
    for driving in [false, true] {
      var state = QuarterSession(layout)
      state.scene.car = Pose(position: bay + [17, 0], heading: -.pi / 2)
      state.scene.player = Pose(position: bay + [-1,-7.6], heading: .pi)
      state.scene.driving = driving
      state.yaw = state.scene.controlledPose.heading
      if !driving {
        var corner = state
        corner.scene.player.position = bay + [9,-6.8]
        corner.yaw = atan2(-9,-6.8)
        corner.scene.player.heading = corner.yaw
        corner.input.key(13, pressed: true)
        for _ in 0..<30 { corner.advance(StreetSimulation.fixedStep) }
        try lightingPair(corner, "west-bus-front")
      }
      let name = driving ? "west-bus-drive" : "west-bus-doors"
      func clearance() -> Float {
        let pos = state.scene.controlledPose.position
        return driving ? pos.x - 2.18 - bus.footprint.upper.x : bus.footprint.lower.y - pos.y - 0.28
      }
      var captured = false
      state.input.key(13, pressed: true)
      for _ in 0..<480 {
        state.advance(StreetSimulation.fixedStep)
        if !captured && clearance() < (driving ? 6 : 4.2) {
          try lightingPair(state, name)
          captured = true
        }
      }
      guard captured, (-0.002...0.12).contains(clearance()) else {
        throw Interrupted(description: "Unexpected clearance at " + name + ": " + String(clearance()))
      }
      state.input.key(13, pressed: false)
      try sample(state, name + "-contact")
      state.input.key(1, pressed: true)
      for _ in 0..<150 { state.advance(StreetSimulation.fixedStep) }
      guard clearance() > 1 else { throw Interrupted(description: name + " retreat failed") }
    }
  }
}
