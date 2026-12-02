import AegisCore
import MonsoonWorld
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

  /// Two short approaches from the open loading lane, using the normal follow cameras.
  static func serviceBay(_ layout: StreetLayout, vehicle: HarbourVehicle = .ambulance,
    sample: (QuarterSession, String) throws -> Void) throws {
    let catalog = try vehicle.load()
    let fromEast: Float = vehicle == .ambulance ? 1 : -1
    let label = vehicle == .ambulance ? "ambulance-" : "freight-"
    for driving in [false, true] {
      var state = QuarterSession(layout)
      let bay = catalog.parkedXZ
      let heading = -fromEast * Float.pi / 2
      state.scene.car = Pose(position: bay + [fromEast * 13, 0], heading: heading)
      state.scene.player = Pose(position: bay + [fromEast * 8, 0], heading: heading)
      state.scene.driving = driving
      state.yaw = heading
      if vehicle == .freight && !driving {
        // Standing on the lane edge, looking past the cab toward the container.
        var viewer = state
        viewer.scene.player.position = bay + [-7, -9]
        viewer.yaw = atan2(7, -8)
        viewer.scene.player.heading = viewer.yaw
        try sample(viewer, "freight-cab-day")
        viewer.daylightSeconds = 360
        viewer.weather.advance(62)
        try sample(viewer, "freight-cab-wet-dusk")
      }
      let mode = driving ? "drive" : "walk"
      let edge = fromEast > 0 ? catalog.footprint.upper.x : catalog.footprint.lower.x
      let extent: Float = driving ? 2.18 : 0.28
      func gap() -> Float { fromEast * (state.scene.controlledPose.position.x - edge) - extent }
      state.input.key(13, pressed: true)
      var sawApproach = false
      for _ in 0..<540 {
        state.advance(StreetSimulation.fixedStep)
        if !sawApproach && gap() < (driving ? 5 : 4) {
          try sample(state, label + mode + "-day")
          var wet = state
          wet.daylightSeconds = 360
          wet.weather.advance(62)
          try sample(wet, label + mode + "-wet-dusk")
          sawApproach = true
        }
      }
      guard sawApproach, (-0.002...0.12).contains(gap()) else {
        throw Interrupted(description: label + mode + " clearance: " + String(gap()) + " m")
      }
      state.input.key(13, pressed: false)
      try sample(state, label + mode + "-contact")
      state.input.key(1, pressed: true)
      for _ in 0..<240 { state.advance(StreetSimulation.fixedStep) }
      guard gap() > 1 else { throw Interrupted(description: "Could not back away from " + vehicle.rawValue) }
    }
  }
}
