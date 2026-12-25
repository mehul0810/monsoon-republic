import AegisCore
import simd

/// Dev works the doorway lane beside the player aisle. The stool sits behind his feet.
struct TeaResident {
  enum Phase { case seated, rising, approaching, waiting, greeting, returning, sitting }
  static let home = SIMD2<Float>(12.75, 7.69)
  static let threshold = SIMD2<Float>(9.75, home.y)
  static let stool = Bounds(home + [0.235, -0.245], home + [0.64, 0.245])
  static let seatHeight: Float = 0.484
  private(set) var position = home
  private(set) var heading: Float = -.pi / 2
  private(set) var phase = Phase.seated
  private(set) var seated: Float = 1
  private(set) var stride: Float = 0
  private(set) var cycle: Float = 0
  private(set) var gesture: Float = 0
  private(set) var acknowledged = false
  private var phaseTime: Float = 0
  private var ready = true
  private var walkVelocity: Float = 0

  func canGreet(_ player: SIMD2<Float>) -> Bool {
    (phase == .approaching || phase == .waiting) && simd_distance(player, position) < 1.85
  }
  mutating func makeRoom() {
    if phase == .approaching || phase == .waiting || phase == .greeting { change(to: .returning) }
  }
  mutating func greet() {
    acknowledged = true
    change(to: .greeting)
  }
  private mutating func change(to next: Phase) {
    phase = next
    phaseTime = 0
    walkVelocity = 0
  }
  private mutating func face(_ desired: Float, dt: Float) -> Bool {
    let delta = atan2(sin(desired - heading), cos(desired - heading))
    heading += min(dt * 3.4, max(-dt * 3.4, delta))
    return abs(delta) < 0.12
  }
  mutating func advance(
    _ dt: Float, player: SIMD2<Float>, onFoot: Bool, checkDoor: Bool = false,
    bodyPresent: Bool? = nil, smoothLocomotion: Bool = false
  ) {
    phaseTime += dt
    let nearby =
      onFoot && simd_distance(player, Self.home) < 3.25
      && abs(player.y - Self.threshold.y) < 2
    if !onFoot || simd_distance(player, Self.home) > 9 { ready = true }
    var moved: Float = 0
    var welcome: Float = 0
    switch phase {
    case .seated:
      if (ready && nearby) || checkDoor {
        ready = false
        acknowledged = false
        change(to: .rising)
      }
    case .rising, .sitting:
      let t = min(1, phaseTime / 1.1)
      let eased = t * t * (3 - 2 * t)
      seated = phase == .rising ? 1 - eased : eased
      if t == 1 { change(to: phase == .rising ? .approaching : .seated) }
    case .approaching, .returning:
      let outward = phase == .approaching
      let target = outward ? Self.threshold : Self.home
      let remaining = abs(target.x - position.x)
      // Face the aisle before backing the last half step up to the stool.
      let backing = !outward && remaining < 0.53
      let aligned = face(outward || backing ? -.pi / 2 : .pi / 2, dt: dt)
      let pace = backing ? Float(0.58) : 1.12
      if aligned {
        if smoothLocomotion {
          let target = min(pace, sqrt(2 * 4.0 * remaining))
          walkVelocity = PlanarVelocity.advance(current: [walkVelocity, 0], target: [target, 0],
            acceleration: 4.0, duration: dt)?.x ?? 0
        } else { walkVelocity = pace }
        let distance = min(remaining, walkVelocity * dt)
        let next = position + SIMD2(outward ? -distance : distance, 0)
        if !(bodyPresent ?? onFoot) || simd_distance(next, player) >= 0.59 {
          position = next
          moved = distance
          cycle = (cycle + distance / QuarterAdult.dev.walkingStrideLength * (backing ? -1 : 1)).remainder(dividingBy: 1)
        } else {
          walkVelocity = 0
          if outward { change(to: .waiting) }
        }
      }
      if !aligned { walkVelocity = 0 }
      if aligned && remaining < 0.001 { change(to: outward ? .waiting : .sitting) }
    case .waiting, .greeting:
      let offset = player - position
      if onFoot && simd_length(offset) < 3.4 {
        _ = face(atan2(offset.x, -offset.y), dt: dt)
      }
      if phase == .greeting { welcome = 1 }
      if phaseTime > (phase == .greeting ? 2.3 : 6.5) { change(to: .returning) }
    }
    stride += (min(1, moved / (1.12 * dt)) - stride) * min(1, dt * 11)
    gesture += max(-dt * 3, min(dt * 2.5, welcome - gesture))
  }
}
