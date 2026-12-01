import AegisCore
import simd

extension QuarterMotionQA {
  /// A separate walk from the normal spawn. Route points steer the same W and E inputs.
  static func visitNeighbors(
    _ layout: StreetLayout, sample: (QuarterSession, String) throws -> Void
  ) throws {
    var s = QuarterSession(layout)
    func face(_ target: SIMD2<Float>) {
      let delta = target - s.scene.player.position
      s.look(dx: (atan2(delta.x, -delta.y) - s.yaw) / 0.0028, dy: 0)
    }
    func walk(_ target: SIMD2<Float>) throws {
      face(target)
      s.input.key(13, pressed: true)
      for _ in 0..<1400 where simd_distance(target, s.scene.player.position) > 0.06 {
        face(target)
        s.advance(StreetSimulation.fixedStep)
      }
      s.input.key(13, pressed: false)
      guard simd_distance(target, s.scene.player.position) < 0.07 else {
        throw VisitFailure.waypoint(target, s.scene.player.position)
      }
    }
    // In player-controlled follow view a straight-on greeting can line up the two heads.
    // Orbit around the same moment with ordinary mouse look to keep both silhouettes readable.
    func capture(_ name: String, offset: Float, settle: Int = 0) throws {
      var view = s
      for _ in 0..<settle { view.advance(StreetSimulation.fixedStep) }
      view.look(dx: offset / 0.0028, dy: 0)
      try sample(view, name)
    }
    func meet(_ adult: QuarterAdult) throws {
      for _ in 0..<6000 {
        if case .greet(let eligible) = s.interaction, eligible == adult {
          let p = adult == .dev ? s.dev.position : s.walkers.first { $0.adult == adult }!.position
          face(p)
          s.input.key(14, pressed: true)
          s.advance(StreetSimulation.fixedStep)
          s.input.key(14, pressed: false)
          for _ in 0..<18 { s.advance(StreetSimulation.fixedStep) }
          guard s.event.hasPrefix(adult.name + ":") else { throw VisitFailure.reply(adult) }
          let orbit: Float = adult == .amara ? -0.90 : adult == .dev ? 0.64 : 0.72
          try capture("neighbor-" + adult.name.lowercased(), offset: orbit,
                      settle: adult == .amara || adult == .dev ? 58 : 0)
          return
        }
        s.advance(StreetSimulation.fixedStep)
      }
      throw VisitFailure.missed(adult, s.scene.player.position)
    }
    try walk([7.08, 7])
    try meet(.mei)
    try walk([7.46, 6.1])
    try meet(.amara)
    try walk([10.45, 6.62])
    try meet(.dev)
    try walk([10.45, 7.34])
    try walk([6.8, 7.34])
    try walk([-8.15, 6.62])
    try walk([-8.15, -11.0])
    try meet(.ritu)
    // Continue towards the same person after the reply. A brief initial contact alone is insufficient.
    let i = QuarterAdult.ritu.rawValue
    s.input.key(13, pressed: true)
    for _ in 0..<520 where !s.encounters[i].needsSpace {
      face(s.walkers[2].position)
      s.advance(StreetSimulation.fixedStep)
    }
    s.input.key(13, pressed: false)
    guard s.encounters[i].needsSpace && s.event == QuarterAdult.ritu.spaceLine else {
      throw VisitFailure.reply(.ritu)
    }
    for _ in 0..<27 { s.advance(StreetSimulation.fixedStep) }
    try capture("neighbor-ritu-space", offset: 0.82)
    s.input.key(1, pressed: true)
    for _ in 0..<115 { s.advance(StreetSimulation.fixedStep) }
    s.input.key(1, pressed: false)
    for _ in 0..<240 { s.advance(StreetSimulation.fixedStep) }
    guard !s.encounters[i].needsSpace else { throw VisitFailure.reply(.ritu) }
    let resumedAt = s.walkers[2].position
    for _ in 0..<1800 where simd_distance(s.walkers[2].position, resumedAt) < 0.85 {
      s.advance(StreetSimulation.fixedStep)
    }
    guard simd_distance(s.walkers[2].position, resumedAt) >= 0.85 else { throw VisitFailure.reply(.ritu) }
    face(s.walkers[2].position)
    try capture("neighbor-ritu-recovered", offset: 0.33)
  }
  enum VisitFailure: Error {
    case waypoint(SIMD2<Float>, SIMD2<Float>)
    case missed(QuarterAdult, SIMD2<Float>)
    case reply(QuarterAdult)
  }
}
