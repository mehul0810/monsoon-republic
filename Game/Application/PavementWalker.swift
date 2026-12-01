import AegisCore
import simd

/// Two shopfront errands on opposite sides of the existing pavement.
struct PavementWalker {
  static let initial = [
    PavementWalker(name: "mei", position: [7.98, -2], northbound: false, speed: 1.23),
    PavementWalker(name: "amara", position: [8.93, 16.5], northbound: true, speed: 1.08),
  ]
  let name: String
  var position: SIMD2<Float>
  var northbound: Bool
  let speed: Float
  var heading: Float
  var cycle: Float = 0
  var pace: Float = 0
  var wait: Float = 0

  init(name: String, position: SIMD2<Float>, northbound: Bool, speed: Float) {
    self.name = name
    self.position = position
    self.northbound = northbound
    self.speed = speed
    self.heading = northbound ? 0 : .pi
  }

  mutating func advance(
    _ dt: Float, player: SIMD2<Float>?, car: Pose, other: SIMD2<Float>,
    playerVelocity: SIMD2<Float> = .zero
  ) {
    let target: Float = northbound ? -8 : 19
    let direction: Float = northbound ? -1 : 1
    let desired: Float = northbound ? 0 : .pi
    let angle = atan2(sin(desired - heading), cos(desired - heading))
    heading += min(dt * 3.8, max(-dt * 3.8, angle))
    let candidate = position + [0, direction * min(abs(target - position.y), speed * dt)]
    let delta = candidate - car.position
    let f = car.forward
    let blocked =
      player.map { p in
        // Reserve space before a visitor crosses the pavement, so a yielding walker
        // stops beside the crossing instead of in the visitor's path.
        let lookAhead = playerVelocity * 1.25
        let t = min(
          1,
          max(0, simd_dot(candidate - p, lookAhead) / max(0.0001, simd_length_squared(lookAhead))))
        return simd_distance(candidate, p + t * lookAhead) < 0.73
      } ?? false
    let clear =
      !blocked && simd_distance(other, candidate) > 0.65
      && (abs(simd_dot(f, delta)) > 2.47 || abs(simd_dot(SIMD2(-f.y, f.x), delta)) > 1.20)
    wait = max(0, wait - dt)
    let walking = clear && wait == 0 && abs(angle) < 0.20
    pace += min(1, dt * 8) * ((walking ? 1 : 0) - pace)
    if walking {
      let step = min(abs(target - position.y), speed * pace * dt)
      position.y += direction * step
      cycle = (cycle + step / 1.32).truncatingRemainder(dividingBy: 1)
      if abs(target - position.y) < 0.001 {
        northbound.toggle()
        wait = 2.4
      }
    }
  }
}
