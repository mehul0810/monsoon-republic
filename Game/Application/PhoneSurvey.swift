import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Run actual hold/release and movement inputs. The two profiled shots share
/// clock, idle phase, camera, lighting and region contents.
enum PhoneSurvey {
  static func run(_ layout: StreetLayout,
                  sample: (QuarterSession, String, QuarterViewpoint?) throws -> Void) throws {
    guard PhotoCastPreview.isEnabled(in: layout) else {
      throw HouseholdSurvey.Failure(description: "Phone survey requires the photo cast")
    }
    let p = SIMD2<Float>(-1, 34)
    var state = QuarterSession(layout)
    state.scene.player = Pose(position: p, heading: .pi)
    state.facing = .pi
    state.yaw = .pi
    func tick(_ session: inout QuarterSession, _ steps: Int = 1) {
      for _ in 0..<steps { session.advance(StreetSimulation.fixedStep) }
    }
    tick(&state, 30)
    let floor = QuarterSession.floor(at: p)
    func world(_ local: SIMD3<Float>) -> SIMD3<Float> { local + [p.x, floor, p.y] }
    let profile = QuarterViewpoint(eye: world([-1.3, 1.55, 1.48]), target: world([0, 1.12, 0.1]))
    let shoulder = QuarterViewpoint(eye: world([-0.50, 1.62, -0.28]), target: world([-0.16, 1.22, 0.29]))
    let side = QuarterViewpoint(eye: world([-1.10, 1.32, 0.08]), target: world([-0.10, 1.20, 0.14]))
    func motionFrame(_ session: QuarterSession, _ frame: Int) throws {
      guard frame.isMultiple(of: 3) else { return }
      try sample(session, String(format: "phone-motion-%03d", frame), profile)
      try sample(session, String(format: "phone-shoulder-%03d", frame), nil)
    }
    var idle = state
    tick(&idle, 84)
    try sample(idle, "phone-idle", profile)

    state.input.key(35, pressed: true)
    for frame in 1...84 {
      tick(&state)
      try motionFrame(state, frame)
    }
    guard state.phoneIsHeld, state.phonePoseWeight > 0.98 else {
      throw HouseholdSurvey.Failure(description: "Kavya did not finish raising the phone")
    }
    try sample(state, "phone-held", profile)
    try sample(state, "phone-player-camera", nil)
    try sample(state, "phone-screen", shoulder)
    try sample(state, "phone-side", side)

    var rainy = state
    rainy.weather.advance(49)
    tick(&rainy, 15)
    try sample(rainy, "phone-rain", shoulder)
    var night = state
    // Starting at 09:00, 361.5 seconds later is 21:03 on the game clock.
    night.daylightSeconds = 361.5
    try sample(night, "phone-night", shoulder)
    state.input.key(35, pressed: false)
    for frame in 85...132 {
      tick(&state)
      try motionFrame(state, frame)
    }
    guard state.phonePoseWeight == 0, !state.phoneIsHeld, simd_distance(state.scene.player.position, p) < 0.01 else {
      throw HouseholdSurvey.Failure(description: "Releasing the phone did not return Kavya to standing")
    }
    try sample(state, "phone-stowed", profile)
    state.input.key(13, pressed: true)
    tick(&state, 45)
    guard simd_distance(state.scene.player.position, p) > 0.4, state.phonePoseWeight == 0 else {
      throw HouseholdSurvey.Failure(description: "The phone prevented normal walking after stow")
    }
    try sample(state, "phone-walk-away", nil)
  }
}
