import AegisCore
import Foundation
import simd

/// The same twelve-minute cycle drives the light, public clock and local schedules.
struct QuarterCityClock {
  let minute: Int
  init(seconds: Float) { minute = (540 + Int(seconds / 0.5)) % 1440 }
  var display: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

enum QuarterAdult: Int, CaseIterable {
  case dev, mei, amara, ritu, kavya

  var name: String {
    switch self {
    case .dev: "Dev"
    case .mei: "Mei"
    case .amara: "Amara"
    case .ritu: "Ritu"
    case .kavya: RegionalLead.kavya.rawValue
    }
  }
  /// Standing pupil centers in the first idle poses, measured from the sole.
  var eyeHeight: Float {
    switch self {
    case .dev: 1.699
    case .mei: 1.449
    case .amara: 1.627
    case .ritu: 1.518
    case .kavya: 1.534
    }
  }
  /// Two fore-aft foot excursions per cycle in the bundled pedestrian clips.
  var walkingStrideLength: Float { self == .dev ? 1.72 : 0.98 * eyeHeight }

  var routine: String {
    switch self {
    case .dev: "Tend Varsha Tea and rest on the stool"
    case .mei: "Deliver orders along the east pavement"
    case .amara: "Walk to the tea frontage and take a break"
    case .ritu: "Wait by City Tickets and check the queue"
    case .kavya: "Visit the tea counter and drive the marked route"
    }
  }
  var patience: Float {
    switch self {
    case .mei: 1.8
    case .ritu: 2.2
    case .amara: 2.9
    default: 3.6
    }
  }
  var spaceLine: String {
    switch self {
    case .mei: "Mei: Let me through with this delivery, please."
    case .amara: "Amara: A little room, please. I’ll catch you later."
    case .ritu: "Ritu: Could you leave a little space in the queue?"
    case .dev: "Dev: Give me a little room to get back to the counter."
    case .kavya: ""
    }
  }
}

/// Short-lived observations belong to one resident. No global reputation or saved history.
struct NeighborEncounter {
  var cooldown: Float = 0
  var pause: Float = 0
  private var footstepTime: Float = 0
  private var glance: Float = 0

  mutating func listenBehind(_ dt: Float, footsteps: Bool) -> Bool {
    glance = max(0, glance - dt)
    footstepTime = max(0, footstepTime + (footsteps ? dt : -2 * dt))
    if footstepTime >= 1.5 {
      glance = 1.6
      footstepTime = 0
    }
    return glance > 0
  }
  private(set) var pressure: Float = 0
  private(set) var needsSpace = false
  private var clearTime: Float = 0
  private var spaceLineCooldown: Float = 0
  private var noticedApproach: Float = 0

  mutating func observe(
    _ dt: Float, adult: QuarterAdult, visible: Bool, offset: SIMD2<Float>,
    velocity: SIMD2<Float>, walkingToward: Bool, heading: Float
  ) -> Bool {
    cooldown = max(0, cooldown - dt)
    spaceLineCooldown = max(0, spaceLineCooldown - dt)
    pause = max(0, pause - dt)
    noticedApproach = max(0, noticedApproach - dt)
    let distance = simd_length(offset)
    if needsSpace {
      clearTime = !visible || distance > 2.7 ? clearTime + dt : 0
      if clearTime > 2 {
        needsSpace = false
        pressure = 0
        clearTime = 0
      }
      return false
    }
    guard visible && distance > 0.001 else {
      pressure = max(0, pressure - dt)
      noticedApproach = 0
      return false
    }
    let direction = offset / distance  // resident to player
    if distance < 1.35 && simd_dot(velocity, -direction) > 0.35 { noticedApproach = 0.55 }
    let forward = SIMD2(sin(heading), -cos(heading))
    let walkingAlongside = distance < 1.35 && simd_dot(velocity, forward) > 0.55
    let crowding = distance < 1.02 && (noticedApproach > 0 || walkingToward)
    pressure = min(
      adult.patience, max(0, pressure + dt * (crowding ? 1 : walkingAlongside ? 0.34 : -0.42)))
    if pressure >= adult.patience {
      needsSpace = true
      pause = 0
      cooldown = 8
      if spaceLineCooldown == 0 {
        spaceLineCooldown = 15
        return true
      }
    }
    return false
  }
}
