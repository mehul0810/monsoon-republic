import AegisCore
import MonsoonWorld
import simd

extension RegionalSurvey {
  static func parcelPickup(_ layout: StreetLayout,
    sample: (QuarterSession, String) throws -> Void) throws {
    let fixture = try ParkedVehicle.pickup.load()
    let bay = fixture.parkedXZ
    let bounds = fixture.footprint
    var state = QuarterSession(layout)
    let step = StreetSimulation.fixedStep
    state.scene.car = Pose(position: bay + [14,0], heading: -.pi/2)
    state.scene.player = Pose(position: state.scene.car.position + [0,-1.58], heading: -.pi/2)
    state.yaw = state.scene.car.heading

    func doorKey() {
      state.input.key(14, pressed: true)
      state.advance(step)
      state.input.key(14, pressed: false)
      for _ in 0..<300 where state.transfer != nil { state.advance(step) }
    }
    func pair(_ label: String) throws {
      var pose = state
      pose.weather = QuarterWeather()
      pose.daylightSeconds = 0
      try sample(pose, label + "-day")
      pose.weather.advance(62)
      pose.daylightSeconds = 360
      try sample(pose, label + "-wet-dusk")
    }
    func walk(to point: SIMD2<Float>) throws {
      state.input.key(13, pressed: true)
      defer { state.input.key(13, pressed: false) }
      for _ in 0..<1500 {
        let delta = point - state.scene.player.position
        if simd_length(delta) < 0.15 { return }
        let change = atan2(delta.x,-delta.y) - state.yaw
        state.look(dx: atan2(sin(change),cos(change))/0.0028, dy: 0)
        state.advance(step)
      }
      throw Interrupted(description: "Parcel exchange walk blocked at " + String(describing: state.scene.player.position))
    }
    doorKey()
    guard state.scene.driving else { throw Interrupted(description: "Hatchback entry at parcel exchange failed") }
    state.input.key(13, pressed: true)
    var sawApproach = false
    for _ in 0..<480 {
      state.advance(step)
      if !sawApproach && state.scene.car.position.x < bay.x + 11 {
        try pair("pickup-driving")
        sawApproach = true
      }
    }
    state.input.key(13, pressed: false)
    let gap = state.scene.car.position.x - 2.18 - bounds.upper.x
    guard sawApproach, (-0.002...0.12).contains(gap) else {
      throw Interrupted(description: "Parcel pickup bumper clearance " + String(gap))
    }
    state.input.key(1, pressed: true)
    for _ in 0..<480 where state.scene.car.position.x < bounds.upper.x + 4.0 { state.advance(step) }
    state.input.key(1, pressed: false)
    for _ in 0..<720 where abs(state.scene.speed) > 0.02 { state.advance(step) }
    guard state.scene.car.position.x > bounds.upper.x + 3.9, abs(state.scene.speed) < 0.03 else {
      throw Interrupted(description: "Hatchback reverse or parking failed")
    }
    doorKey()
    guard !state.scene.driving else { throw Interrupted(description: "Parcel exchange hatchback exit failed") }
    try walk(to: bay + [4,-4.4])
    try walk(to: bay + [-4.9,-4.5])
    let look = atan2(Float(4.9),Float(-4.5)) - state.yaw
    state.look(dx: atan2(sin(look),cos(look))/0.0028, dy: (0.33-state.pitch)/0.0025)
    try pair("pickup-load-bed")
    try walk(to: bay + [-1.5,-2.6])
    state.look(dx: atan2(sin(.pi-state.yaw),cos(.pi-state.yaw))/0.0028, dy: 0)
    state.input.key(13, pressed: true)
    for _ in 0..<240 { state.advance(step) }
    state.input.key(13, pressed: false)
    let footGap = bounds.lower.y - state.scene.player.position.y - 0.28
    guard (-0.002...0.08).contains(footGap) else {
      throw Interrupted(description: "Parcel pickup walking clearance " + String(footGap))
    }
    doorKey()
    guard !state.scene.driving, state.transfer == nil else { throw Interrupted(description: "Parked pickup accepted entry") }
    state.input.key(1, pressed: true)
    for _ in 0..<100 { state.advance(step) }
    guard bounds.lower.y - state.scene.player.position.y > 1 else {
      throw Interrupted(description: "Parcel pickup foot retreat failed")
    }
  }
}
