import AegisCore
import AegisPhysics
import simd

/// A bounded local experiment. QuarterSession copies this owner on mutation.
final class QuarterPhysicsWorld {
  enum Failure: Error {
    case unsupportedVerticalContact
    case correctionBlocked
    case fixtureBoundary
    case carContact
  }

  static func correctionIsClear(from start: SIMD2<Float>, to end: SIMD2<Float>,
                                clear: (SIMD2<Float>) -> Bool) -> Bool {
    let delta = end - start
    let distance = simd_length(delta)
    // Bound both the correction and the number of tests before inspecting a path.
    guard distance.isFinite, distance <= 0.15 else { return false }
    guard clear(start) else { return false }
    let segments = max(1, Int(ceil(distance / 0.01)))
    for index in 1...segments {
      let point = start + delta * (Float(index) / Float(segments))
      if !clear(point) { return false }
    }
    return true
  }

  let layout: StreetLayout
  let world: PhysicsWorld
  let crate: PhysicsBody
  private(set) var walker: PhysicsBody?

  init(layout: StreetLayout, player: SIMD2<Float>) throws {
    self.layout = layout
    let initial = QuarterPhysicsCrate()
    let center = QuarterPhysicsCrate.startingPoint
    let nearby = layout.pedestrianObstacles.filter {
      $0.contains(center, margin: 12)
    }
    // Leave capacity for the floor, crate, walker and future fixture bodies.
    guard nearby.count <= 120 else { throw PhysicsError.capacityReached }
    world = try PhysicsWorld(maxBodies: 128)
    _ = try world.createBox(
      position: [center.x, QuarterSession.floor(at: center) - 0.25, center.y],
      halfExtent: [12, 0.25, 12], motion: .stationary)
    for wall in nearby {
      let midpoint = (wall.lower + wall.upper) / 2
      let half = (wall.upper - wall.lower) / 2
      _ = try world.createBox(
        position: [midpoint.x, QuarterSession.floor(at: midpoint) + 1.5, midpoint.y],
        halfExtent: [max(0.05, half.x), 1.5, max(0.05, half.y)], motion: .stationary)
    }
    crate = try world.createBox(position: initial.position,
                                halfExtent: QuarterPhysicsCrate.halfExtent,
                                motion: .dynamic, mass: 8)
    walker = try world.createBox(position: Self.walkerPosition(player, layout:layout),
                                 halfExtent: [0.28, 0.75, 0.28], motion: .queryOnly)
  }

  private init(layout: StreetLayout, world: PhysicsWorld, crate: PhysicsBody, walker: PhysicsBody?) {
    self.layout = layout
    self.world = world
    self.crate = crate
    self.walker = walker
  }

  func clone() throws -> QuarterPhysicsWorld {
    let clone = try world.clone()
    guard let body = clone.bodies[crate] else { throw PhysicsError.simulationFailed }
    let walkerCopy: PhysicsBody?
    if let walker {
      guard let mapped = clone.bodies[walker] else { throw PhysicsError.simulationFailed }
      walkerCopy = mapped
    } else {
      walkerCopy = nil
    }
    return QuarterPhysicsWorld(layout:layout, world: clone.world, crate: body, walker: walkerCopy)
  }

  static func walkerPosition(_ point: SIMD2<Float>, jumpHeight: Float = 0,
                             layout: StreetLayout? = nil) -> SIMD3<Float> {
    let ground = layout.map { QuarterSession.floor(at:point,layout:$0) } ?? QuarterSession.floor(at:point)
    return [point.x, ground + 0.75 + jumpHeight, point.y]
  }

  func movement(_ displacement: SIMD2<Float>, velocity: SIMD2<Float>) throws
    -> (displacement: SIMD2<Float>, impulse: SIMD3<Float>) {
    guard let walker else { throw PhysicsError.invalidBody }
    guard let hit = try world.castDynamic(walker, displacement: [displacement.x, 0, displacement.y])
    else { return (displacement, .zero) }
    let horizontal = SIMD2(hit.normal.x, hit.normal.z)
    let length = simd_length(horizontal)
    guard length > 1e-5 else { return (.zero, .zero) }
    let normal = horizontal / length
    let toward = max(0, -simd_dot(displacement, normal))
    if toward <= 1e-6 { return (displacement, .zero) }
    let fraction = max(0, min(1, hit.fraction - 0.001))
    let speed = max(0, -simd_dot(velocity, normal))
    let magnitude = hit.body == crate ? min(1.2, speed * 2) : 0
    let impulse = SIMD3<Float>(-normal.x * magnitude, 0, -normal.y * magnitude)
    // Keep tangential motion along the contact plane, including a glancing hit.
    return (displacement - normal * simd_dot(displacement, normal) * (1 - fraction), impulse)
  }

  func push(_ impulse: SIMD3<Float>) throws {
    if impulse != .zero { try world.applyImpulse(impulse, to: crate) }
  }

  func overlap() throws -> PhysicsOverlap? {
    guard let walker else { throw PhysicsError.invalidBody }
    return try world.overlapDynamic(walker)
  }

  func repositionWalker(_ point: SIMD2<Float>, jumpHeight: Float) throws {
    if let walker { try world.remove(walker) }
    walker = try world.createBox(position: Self.walkerPosition(point, jumpHeight: jumpHeight, layout:layout),
                                 halfExtent: [0.28, 0.75, 0.28], motion: .queryOnly)
  }

  func step(player: SIMD2<Float>, driving: Bool, jumpHeight: Float = 0,
            seconds: Float) throws -> PhysicsTransform {
    if driving {
      if let walker {
        try world.remove(walker)
        self.walker = nil
      }
    } else if let walker {
      try world.moveKinematic(walker, to: Self.walkerPosition(player, jumpHeight: jumpHeight, layout:layout), seconds: seconds)
    } else {
      walker = try world.createBox(position: Self.walkerPosition(player, jumpHeight: jumpHeight, layout:layout),
                                   halfExtent: [0.28, 0.75, 0.28], motion: .queryOnly)
    }
    try world.step(seconds: seconds)
    let result = try world.transform(of: crate)
    let offset = SIMD2(result.position.x, result.position.z) - QuarterPhysicsCrate.startingPoint
    // The authored test floor covers a 24 m square. Stop before a moving
    // object reaches its edge instead of simulating outside the loaded patch.
    guard abs(offset.x) <= 11, abs(offset.y) <= 11 else { throw Failure.fixtureBoundary }
    return result
  }
}
