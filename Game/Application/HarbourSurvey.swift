import AegisCore
import simd

extension RegionalSurvey {
  /// A separate quayside arrival using the hatchback, normal chase camera and E handoff.
  /// Both light conditions use the very same simulation state at each stop.
  static func harbourArrival(_ layout: StreetLayout,
    sample: (QuarterSession, String) throws -> Void) throws {
    var state = QuarterSession(layout)
    let origin = SIMD2<Float>(2175, 369)
    state.scene.car = Pose(position: origin, heading: .pi)
    state.scene.player = Pose(position: origin + [-1.65, 0], heading: .pi)
    state.yaw = .pi
    func tapDoor() {
      state.input.key(14, pressed: true)
      state.advance(StreetSimulation.fixedStep)
      state.input.key(14, pressed: false)
      for _ in 0..<360 where state.transfer != nil { state.advance(StreetSimulation.fixedStep) }
    }
    func capture(_ name: String, _ pose: QuarterSession) throws {
      var view = pose
      view.daylightSeconds = 0
      view.weather = QuarterWeather()
      try sample(view, name + "-day")
      view.daylightSeconds = 360
      view.weather.advance(62)
      try sample(view, name + "-wet-dusk")
    }
    tapDoor()
    guard state.scene.driving else { throw Interrupted(description: "berth car entry failed") }
    state.input.key(13, pressed: true)
    var recorded = false, crossedSector = false
    for _ in 0..<900 {
      let previous = state
      state.advance(StreetSimulation.fixedStep)
      if !crossedSector && state.scene.car.position.y >= 400 {
        try capture("quay-sector-before", previous)
        try capture("quay-sector-after", state)
        crossedSector = true
      }
      if !recorded && state.scene.car.position.y >= 383 {
        try capture("quay-driving", state)
        recorded = true
      }
      if state.scene.car.position.y >= 405 { break }
    }
    state.input.key(13, pressed: false)
    state.input.key(1, pressed: true)
    for _ in 0..<300 where state.scene.speed > 0.1 { state.advance(StreetSimulation.fixedStep) }
    state.input.key(1, pressed: false)
    guard recorded, crossedSector, (405...433).contains(state.scene.car.position.y) else {
      throw Interrupted(description: "berth brake approach failed at \(state.scene.car.position)")
    }
    tapDoor()
    guard !state.scene.driving else { throw Interrupted(description: "berth car exit failed") }
    let destination = SIMD2<Float>(2178, 436)
    state.input.key(13, pressed: true)
    for _ in 0..<1800 {
      let delta = destination - state.scene.player.position
      if simd_length(delta) < 0.16 { break }
      let angle = atan2(delta.x, -delta.y) - state.yaw
      state.look(dx: atan2(sin(angle), cos(angle)) / 0.0028, dy: 0)
      state.advance(StreetSimulation.fixedStep)
    }
    state.input.key(13, pressed: false)
    guard simd_distance(state.scene.player.position, destination) < 0.2 else {
      throw Interrupted(description: "berth walking approach failed at \(state.scene.player.position)")
    }
    let angle: Float = -2.24
    state.look(dx: atan2(sin(angle-state.yaw),cos(angle-state.yaw))/0.0028,
               dy: (0.12-state.pitch)/0.0025)
    try capture("quay-on-foot", state)
    state.input.key(8, pressed:true)
    for _ in 0..<45 { state.advance(StreetSimulation.fixedStep) }
    state.look(dx:0,dy:(0.28-state.pitch)/0.0025)
    try capture("quay-low",state)
  }
}
