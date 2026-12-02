import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class QuarterPhysicsWorldTests: XCTestCase {
  private func layout(wall: Bool = false) -> StreetLayout {
    StreetLayout(footprint: Bounds([-30, -30], [30, 30]),
                 buildings: wall ? [Bounds([4.62, 9.4], [4.82, 10.6])] : [],
                 playerStart: [2.5, 10], carStart: [-4, 0], goal: [-5, -5])
  }

  func testPresentationSnapshotsDoNotRetainPhysicsWorlds() throws {
    var session = QuarterSession(layout(), phoneAvailable: false, experimentalPhysics: true)
    let original = ObjectIdentifier(try XCTUnwrap(session.physicsWorld))
    var frames: [QuarterSession] = []
    for _ in 0..<120 {
      session.advance(StreetSimulation.fixedStep)
      frames.append(session.presentationSnapshot())
      XCTAssertEqual(ObjectIdentifier(try XCTUnwrap(session.physicsWorld)), original,
                     "A retained render frame must not trigger a physics clone")
    }
    XCTAssertEqual(frames.count, 120)
    XCTAssertTrue(frames.allSatisfy { $0.physicsWorld == nil && $0.physicsCrateVisible })
    XCTAssertEqual(frames.last?.physicsCrate.position, session.physicsCrate.position)
  }

  func testFrozenCrateBlocksEntryAndPermitsOverlapEscape() {
    let crate = QuarterPhysicsCrate()
    XCTAssertFalse(QuarterSession.frozenCrateAllowsWalk(from: [3.3, 10], to: [3.5, 10], crate: crate, radius: 0.28))
    XCTAssertTrue(QuarterSession.frozenCrateAllowsWalk(from: [4, 10], to: [4.1, 10], crate: crate, radius: 0.28))
    XCTAssertFalse(QuarterSession.frozenCrateAllowsWalk(from: [4.1, 10], to: [4, 10], crate: crate, radius: 0.28))
    XCTAssertTrue(QuarterSession.frozenCrateAllowsWalk(from: [4.6, 10], to: [4.8, 10], crate: crate, radius: 0.28))
  }

  func testCrateSweepDetectsCarAcrossLargeStepAndAllowsClearPath() {
    var old = QuarterPhysicsCrate(), next = old
    old.position = [0, 0.3, 0]
    next.position = [10, 0.3, 0]
    let car = Pose(position: [5, 0], heading: 0)
    XCTAssertTrue(QuarterSession.crateSweepTouchesCar(from: old, to: next, car: car))
    next.position.z = 6
    old.position.z = 6
    XCTAssertFalse(QuarterSession.crateSweepTouchesCar(from: old, to: next, car: car))
  }

  func testCrateSweepBoundsIntermediateRotation() {
    var old = QuarterPhysicsCrate(), next = old
    old.position = [0, 0.3, 0]
    next.position = old.position
    next.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
    let car = Pose(position: [1.3, 0], heading: 0)
    // At 0° and 90° the projected half-width is 0.3 m, leaving a 0.1 m gap.
    // Halfway through the rotation it is sqrt(2) * 0.3 m, intersecting the car.
    XCTAssertGreaterThan(1.3, 0.90 + QuarterPhysicsCrate.halfExtent.x)
    XCTAssertLessThan(1.3, 0.90 + sqrt(2) * QuarterPhysicsCrate.halfExtent.x)
    XCTAssertTrue(QuarterSession.crateSweepTouchesCar(from: old, to: next, car: car))
  }

  func testCrateCannotPassThroughStationaryCar() throws {
    let area = StreetLayout(footprint: Bounds([-30, -30], [30, 30]), buildings: [],
                            playerStart: [2.5, 10], carStart: [7, 10], goal: [-5, -5])
    var session = QuarterSession(area, phoneAvailable: false, experimentalPhysics: true)
    let physics = try XCTUnwrap(session.physicsWorld)
    try physics.world.applyImpulse([80, 0, 0], to: physics.crate)
    for _ in 0..<180 where session.physicsFailure == nil { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.physicsFailure?.contains("carContact") == true)
    XCTAssertTrue(session.physicsCrateVisible)
    XCTAssertNil(session.physicsWorld)
    XCTAssertLessThan(session.physicsCrate.position.x, 5.8)
  }

  func testPhysicsCopiesCanAdvanceIndependently() throws {
    let layout = layout()
    let original = try QuarterPhysicsWorld(layout: layout, player: layout.playerStart)
    for _ in 0..<20 { _ = try original.step(player: layout.playerStart, driving: false, seconds: 1 / 60) }
    let duplicate = try original.clone()
    let originalBefore = try original.world.transform(of: original.crate)
    try duplicate.world.applyImpulse([4, 0, 0], to: duplicate.crate)
    for _ in 0..<30 { _ = try duplicate.step(player: layout.playerStart, driving: false, seconds: 1 / 60) }
    let originalAfter = try original.world.transform(of: original.crate)
    let duplicateAfter = try duplicate.world.transform(of: duplicate.crate)
    XCTAssertEqual(originalBefore, originalAfter)
    XCTAssertGreaterThan(duplicateAfter.position.x, originalAfter.position.x + 0.05)
  }

  func testRotatedCrateNearWallRejectsPushWithoutImpulse() throws {
    let layout = StreetLayout(footprint: Bounds([-30, -30], [30, 30]),
      buildings: [Bounds([4.65, 10.05], [4.85, 10.6]),
                  Bounds([3.40, 9.4], [3.479, 10.6])],
      playerStart: [2.5, 10], carStart: [-4, 0], goal: [-5, -5])
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    let physics = try XCTUnwrap(session.physicsWorld)
    try physics.world.applyImpulse([20, 0, 0], to: physics.crate)
    for _ in 0..<180 {
      _ = try physics.step(player: layout.playerStart, driving: false, seconds: 1 / 60)
    }
    let rotated = try physics.world.transform(of: physics.crate)
    XCTAssertGreaterThan(abs(rotated.rotation.y), 0.002)
    session.physicsCrate.position = rotated.position
    session.physicsCrate.orientation = simd_quatf(vector: rotated.rotation)
    session.scene.player.position = [3.764, 10]
    try physics.repositionWalker(session.scene.player.position, jumpHeight: 0)
    session.input.key(13, pressed: true)
    for _ in 0..<30 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.physicsFailure)
    let after = try XCTUnwrap(session.physicsWorld).world.transform(of: try XCTUnwrap(session.physicsWorld).crate)
    XCTAssertLessThan(simd_distance(after.position, rotated.position), 0.005)
    XCTAssertLessThan(session.scene.player.position.x, 3.766)
  }

  func testPlayerTrappedByRotatedCrateAndWallFailsWithoutTeleporting() throws {
    let layout = StreetLayout(footprint: Bounds([-30, -30], [30, 30]),
      buildings: [Bounds([4.65, 10.05], [4.85, 10.6]),
                  Bounds([3.40, 9.4], [3.485, 10.6])],
      playerStart: [2.5, 10], carStart: [-4, 0], goal: [-5, -5])
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    let physics = try XCTUnwrap(session.physicsWorld)
    try physics.world.applyImpulse([20, 0, 0], to: physics.crate)
    for _ in 0..<180 {
      _ = try physics.step(player: layout.playerStart, driving: false, seconds: 1 / 60)
    }
    let rotated = try physics.world.transform(of: physics.crate)
    XCTAssertGreaterThan(abs(rotated.rotation.y), 0.002)
    session.physicsCrate.position = rotated.position
    session.physicsCrate.orientation = simd_quatf(vector: rotated.rotation)
    session.scene.player.position = [3.77, 10]
    try physics.repositionWalker(session.scene.player.position, jumpHeight: 0)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertTrue(session.physicsFailure?.contains("correctionBlocked") == true)
    XCTAssertGreaterThan(session.eventTime, 0)
    XCTAssertNil(session.physicsWorld)
    XCTAssertTrue(session.physicsCrateVisible)
    XCTAssertEqual(session.scene.player.position.x, 3.77, accuracy: 0.0001)
    XCTAssertEqual(session.scene.player.position.y, 10, accuracy: 0.0001)
  }

  func testCrateRestsOnTheFloor() throws {
    let layout = layout()
    let physics = try QuarterPhysicsWorld(layout: layout, player: layout.playerStart)
    for _ in 0..<180 { _ = try physics.step(player: layout.playerStart, driving: false, seconds: 1 / 60) }
    let transform = try physics.world.transform(of: physics.crate)
    let expected = QuarterSession.floor(at: QuarterPhysicsCrate.startingPoint)
      + QuarterPhysicsCrate.halfExtent.y
    XCTAssertEqual(transform.position.y, expected, accuracy: 0.03)
  }

  func testWalkingNearCrateWithoutContactDoesNotMoveIt() {
    let layout = StreetLayout(footprint: Bounds([-30, -30], [30, 30]), buildings: [],
                              playerStart: [2.5, 11.4], carStart: [-4, 0], goal: [-5, -5])
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    session.input.key(13, pressed: true)
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.physicsFailure)
    XCTAssertGreaterThan(session.scene.player.position.x, 4.5)
    XCTAssertEqual(session.physicsCrate.position.x, 4, accuracy: 0.005)
    XCTAssertEqual(session.physicsCrate.position.z, 10, accuracy: 0.005)
  }

  func testPlayerPushesFreeCrateAndItSettles() {
    let layout = layout()
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    session.input.key(13, pressed: true)
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.physicsFailure)
    XCTAssertGreaterThan(session.physicsCrate.position.x, 4.3)
    XCTAssertLessThan(session.scene.player.position.x, session.physicsCrate.position.x - 0.52)
    session.input.key(13, pressed: false)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    let settled = session.physicsCrate.position
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(simd_distance(session.physicsCrate.position, settled), 0.01)
  }

  func testCrateCannotSilentlyLeaveLoadedFloor() throws {
    let layout = layout()
    let physics = try QuarterPhysicsWorld(layout: layout, player: layout.playerStart)
    try physics.world.applyImpulse([1000, 0, 0], to: physics.crate)
    var rejected = false
    for _ in 0..<60 {
      do {
        _ = try physics.step(player: layout.playerStart, driving: false, seconds: 1 / 60)
      } catch QuarterPhysicsWorld.Failure.fixtureBoundary {
        rejected = true
        break
      }
    }
    XCTAssertTrue(rejected, "An unsupported exit from the local floor must be reported")
  }

  func testGlancingAndSeparatingMovementPreservesClearDirection() throws {
    let layout = layout()
    let physics = try QuarterPhysicsWorld(layout: layout, player: [3.39, 10])
    let glancing = try physics.movement([0.08, 0.06], velocity: [1, 1]).displacement
    XCTAssertLessThan(glancing.x, 0.07)
    XCTAssertEqual(glancing.y, 0.06, accuracy: 0.002)
    let separating = try physics.movement([-0.08, 0], velocity: [-1, 0]).displacement
    XCTAssertEqual(separating.x, -0.08, accuracy: 0.001)
  }

  func testCorrectionCannotCrossThinWallOrTakeLongJump() {
    let wall = Bounds([3.80, -1], [3.90, 1])
    let start = SIMD2<Float>(4.20, 0)
    let end = SIMD2<Float>(3.498, 0)
    XCTAssertFalse(wall.contains(start, margin: 0.28))
    XCTAssertFalse(wall.contains(end, margin: 0.28))
    XCTAssertFalse(QuarterPhysicsWorld.correctionIsClear(from: start, to: end) {
      !wall.contains($0, margin: 0.28)
    })
    XCTAssertFalse(QuarterPhysicsWorld.correctionIsClear(from: [0, 0], to: [0.12, 0]) {
      !($0.x >= 0.055 && $0.x <= 0.075)
    })
    XCTAssertTrue(QuarterPhysicsWorld.correctionIsClear(from: [0, 0], to: [0.12, 0]) { _ in true })
  }

  func testOverlapOnTopOfCrateIsReportedUnsupported() throws {
    let layout = layout()
    let physics = try QuarterPhysicsWorld(layout: layout, player: [4, 10])
    _ = try physics.step(player: [4, 10], driving: false, jumpHeight: 1, seconds: 1 / 60)
    for index in 0..<40 {
      let jumpHeight = 1 - Float(index) * 0.015
      _ = try physics.step(player: [4, 10], driving: false, jumpHeight: jumpHeight, seconds: 1 / 60)
      if let overlap = try physics.overlap() {
        XCTAssertGreaterThan(overlap.normal.y, 0.8)
        return
      }
    }
    XCTFail("Expected an overhead landing overlap")
  }

  func testLandingOnCrateReportsUnsupportedContact() throws {
    let layout = StreetLayout(footprint: Bounds([-30, -30], [30, 30]), buildings: [],
                              playerStart: [4, 10], carStart: [-4, 0], goal: [-5, -5])
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    session.jumpHeight = 1
    try XCTUnwrap(session.physicsWorld).repositionWalker(layout.playerStart, jumpHeight: 1)
    for _ in 0..<90 {
      session.advance(StreetSimulation.fixedStep)
      if session.physicsFailure != nil { break }
    }
    XCTAssertTrue(session.physicsFailure?.contains("unsupportedVerticalContact") == true)
    XCTAssertGreaterThan(session.eventTime, 0)
    XCTAssertNil(session.physicsWorld)
    XCTAssertTrue(session.physicsCrateVisible)
    // The frozen crate stays solid, but the player may escape an overlap.
    session.input.key(13, pressed: true)
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(session.scene.player.position.x, 4.6)
    session.input.key(13, pressed: false)
    session.input.key(1, pressed: true)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThanOrEqual(session.scene.player.position.x, 4.57)
    session.input.key(1, pressed: false)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertNil(session.physicsFailure)
    XCTAssertNotNil(session.physicsWorld)
    XCTAssertTrue(session.physicsCrateVisible)
  }

  func testAirborneWalkerProxyClearsGroundedCrate() throws {
    let layout = layout()
    let physics = try QuarterPhysicsWorld(layout: layout, player: [3.2, 10])
    _ = try physics.step(player: [3.2, 10], driving: false, jumpHeight: 1,
                         seconds: 1 / 60)
    let allowed = try physics.movement([1, 0], velocity: [1, 0]).displacement
    XCTAssertEqual(allowed.x, 1, accuracy: 0.001)
  }

  func testUserCanEnterAndExitCarWithoutDisablingPhysics() {
    let layout = StreetLayout(footprint: Bounds([-30, -30], [30, 30]), buildings: [],
                              playerStart: [1.48, 0], carStart: [0, 0], goal: [-5, -5])
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(14, pressed: false)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertTrue(session.scene.driving)
    XCTAssertNil(session.physicsFailure)
    XCTAssertNotNil(session.physicsWorld)
    XCTAssertNil(session.physicsWorld?.walker)
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(14, pressed: false)
    for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertFalse(session.scene.driving)
    XCTAssertNil(session.physicsFailure)
    XCTAssertNotNil(session.physicsWorld?.walker)
  }

  func testPlayerPushesWithoutCrossingPinnedCrateAndResetRestoresIt() throws {
    let layout = layout(wall: true)
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: true)
    XCTAssertNil(session.physicsFailure)
    let original = session
    let initialWorld = try XCTUnwrap(original.physicsWorld)
    let initialTransform = try initialWorld.world.transform(of: initialWorld.crate)
    session.input.key(13, pressed: true)
    for _ in 0..<240 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNil(session.physicsFailure)
    XCTAssertGreaterThan(session.physicsCrate.position.x, original.physicsCrate.position.x + 0.05)
    XCTAssertLessThan(session.physicsCrate.position.x, 4.38)
    XCTAssertLessThan(session.scene.player.position.x, session.physicsCrate.position.x - 0.52)
    XCTAssertEqual(original.physicsCrate.position, QuarterPhysicsCrate().position)
    XCTAssertEqual(try initialWorld.world.transform(of: initialWorld.crate), initialTransform)
    let contactPosition = session.scene.player.position.x
    session.input.key(13, pressed: false)
    session.input.key(1, pressed: true)
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(session.scene.player.position.x, contactPosition - 0.2)
    session.input.key(1, pressed: false)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.physicsCrate.position, original.physicsCrate.position)
    XCTAssertNotNil(session.physicsWorld)
  }
}
