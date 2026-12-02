import AegisCore
import MonsoonWorld
import simd

enum QuarterPhysicsSurvey {
  static func run(_ layout: StreetLayout,
                  sample: (QuarterSession, String, QuarterViewpoint) throws -> Void) throws {
    let start = SIMD2<Float>(2.5, 10)
    let local = StreetLayout(footprint: layout.footprint, buildings: layout.buildings,
                             playerStart: start, carStart: layout.carStart,
                             goal: layout.goal, interiors: layout.interiors)
    var session = QuarterSession(local, experimentalPhysics: true)
    guard session.physicsWorld != nil else { throw QuarterMotionQA.Failure.route }
    let floor = QuarterSession.floor(at: start)
    let view = QuarterViewpoint(eye: [1.0, floor + 2.0, 13.3],
                                target: [4.1, floor + 0.7, 10])
    try sample(session, "physics-before", view)
    session.input.key(13, pressed: true)
    for frame in 0..<150 {
      session.advance(StreetSimulation.fixedStep)
      guard session.physicsFailure == nil else { throw QuarterMotionQA.Failure.route }
      if frame.isMultiple(of: 3) {
        try sample(session, String(format: "physics-push-%03d", frame), view)
      }
    }
    session.input.key(13, pressed: false)
    guard session.physicsCrate.position.x > 4.3 else { throw QuarterMotionQA.Failure.route }
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    guard session.physicsFailure == nil else { throw QuarterMotionQA.Failure.route }
    try sample(session, "physics-rest", view)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    guard session.physicsCrate.position == QuarterPhysicsCrate().position,
          session.physicsFailure == nil else { throw QuarterMotionQA.Failure.route }
    try sample(session, "physics-reset", view)
  }
}
