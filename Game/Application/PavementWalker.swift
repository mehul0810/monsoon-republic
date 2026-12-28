import AegisCore
import simd

/// Three original residents with short routes on the two existing pavements.
struct PavementWalker {
  static let initial = [
    PavementWalker(adult: .mei, position: [7.98, -2], northbound: false, speed: 1.23),
    PavementWalker(adult: .amara, position: [8.93, 16.5], northbound: true, speed: 1.08),
    PavementWalker(adult: .ritu, position: [-8.56, -23.8], northbound: false, speed: 0.89),
  ]
  let adult: QuarterAdult
  var name: String { adult.name.lowercased() }
  var position: SIMD2<Float>
  var northbound: Bool
  let speed: Float
  var heading: Float
  var cycle: Float = 0
  var pace: Float = 0
  var wait: Float = 0
  private var crossingHold: Float = 0

  init(adult: QuarterAdult, position: SIMD2<Float>, northbound: Bool, speed: Float) {
    self.adult = adult
    self.position = position
    self.northbound = northbound
    self.speed = speed
    self.heading = northbound ? 0 : .pi
    wait = adult == .ritu ? 7 : 0
  }

  mutating func advance(
    _ dt: Float, player: SIMD2<Float>?, car: Pose, other: SIMD2<Float>,
    playerVelocity: SIMD2<Float> = .zero, cityMinute: Int = 540,
    conversation: Bool = false, giveSpace: Bool = false, planting: Bool = LivingStudy.enabled,
    shopEntrance: Bounds? = nil
  ) {
    let target: Float =
      adult == .ritu
      ? (northbound ? -23.8 : -11.8)
      : adult == .amara ? (northbound ? -6.8 : 17.8) : (northbound ? -8 : 19)
    let direction: Float = northbound ? -1 : 1
    var desired: Float = northbound ? 0 : .pi
    if conversation, let player {
      let delta = player - position
      desired = atan2(delta.x, -delta.y)
    }
    let angle = atan2(sin(desired - heading), cos(desired - heading))
    heading += min(dt * 3.8, max(-dt * 3.8, angle))
    let candidate = position + [0, direction * min(abs(target - position.y), speed * dt)]
    let delta = candidate - car.position
    let f = car.forward
    // A visitor crossing the sill can stop or back out faster than a walker
    // can clear it. Leave a short gap on both sides of that crossing, even
    // while velocity passes through zero. Never freeze someone already exiting.
    crossingHold = max(0, crossingHold - dt)
    if let p = player, let door = shopEntrance, abs(playerVelocity.x) > 0.2,
       p.x > door.lower.x - 2.4, p.x < door.upper.x + 0.3,
       p.y > door.lower.y, p.y < door.upper.y {
      crossingHold = 1.1
    }
    let blocked =
      player.map { p in
        // Reserve space before a visitor crosses the pavement, so a yielding walker
        // stops beside the crossing instead of in the visitor's path.
        if crossingHold > 0 && abs(candidate.x - p.x) < 1.3
             && abs(candidate.y - p.y) < 0.92 && (p.y - position.y) * direction > 0 {
          return true
        }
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
    let walking = clear && !conversation && wait == 0 && abs(angle) < 0.20
    pace += min(1, dt * 8) * ((walking ? 1 : 0) - pace)
    // A small lateral move stays in this resident’s own strip of pavement.
    let nearPots = planting && (-1...12).contains(position.y) && adult != .ritu
    let lane: Float = nearPots ? (adult == .mei ? 7.84 : 8.55) : adult == .mei ? 7.98 : adult == .amara ? 8.93 : -8.56
    let outward: Float = adult == .mei ? -0.30 : 0.32
    let lateral = lane + (giveSpace && !nearPots ? outward : 0) - position.x
    let next = position + SIMD2(min(dt * 0.54, max(-dt * 0.54, lateral)), 0)
    let carOffset = next - car.position
    if (player.map { simd_distance(next, $0) >= min(0.73, simd_distance(position, $0)) } ?? true)
      && (!planting || !DistrictPlanting.blocked(next,half:[0.28,0.28]))
      && simd_distance(other, next) > 0.65
      && (abs(simd_dot(carOffset, f)) > 2.47 || abs(simd_dot(carOffset, [-f.y, f.x])) > 1.20)
    {
      let sidestep = abs(next.x - position.x)
      if sidestep > 0.0001 {
        pace = max(pace, sidestep / (speed * dt))
        cycle = (cycle + sidestep / adult.walkingStrideLength).truncatingRemainder(dividingBy: 1)
      }
      position.x = next.x
    }
    if walking {
      let step = min(abs(target - position.y), speed * pace * dt)
      let forward = position + SIMD2(0,direction * step)
      if planting && DistrictPlanting.blocked(forward,half:[0.28,0.28]) {
        pace = 0
        return
      }
      position = forward
      cycle = (cycle + step / adult.walkingStrideLength).truncatingRemainder(dividingBy: 1)
      if abs(target - position.y) < 0.001 {
        northbound.toggle()
        switch adult {
        case .mei: wait = cityMinute >= 18 * 60 ? 6 : 2.4
        case .amara: wait = northbound ? 5 : (cityMinute < 13 * 60 ? 11 : 16)
        default: wait = northbound ? 14 : 22
        }
      }
    }
  }
}
