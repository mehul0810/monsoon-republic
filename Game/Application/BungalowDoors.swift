import AegisCore
import simd

/// Local interior and garden door leaves. One geometric definition drives drawing,
/// player collision, camera collision, and the bounded door sweep.
struct BungalowDoors {
  enum Room: Int, CaseIterable {
    case living, kitchen, bedroom, bathroom, garden
    var name: String {
      switch self {
      case .living: "living room"
      case .kitchen: "kitchen"
      case .bedroom: "bedroom"
      case .bathroom: "bathroom"
      case .garden: "garden"
      }
    }
    var hinge: SIMD2<Float> {
      switch self {
      case .living: [48.8, -5.35]
      case .kitchen: [51.2, -5.35]
      case .bedroom: [48.8, 2.05]
      case .bathroom: [51.2, 5.4]
      case .garden: [41.1, -2.95]
      }
    }
    var swing: Float { self == .kitchen ? 1 : -1 }
    var threshold: SIMD2<Float> { hinge + [0, BungalowDoors.length / 2] }
  }
  static let length: Float = 1.90
  static let halfThickness: Float = 0.045
  private static let collisionHalfThickness: Float = 0.075
  static let height: Float = 2.35
  static let duration: Float = 0.55
  private struct State {
    var progress: Float = 1
    var target: Float = 1
    var wantsOpen = true
    var blocked = false
  }
  private var states = Room.allCases.map { _ in State() }
  func progress(_ room: Room) -> Float { states[room.rawValue].progress }
  func nextActionOpens(_ room: Room) -> Bool {
    let state = states[room.rawValue]
    return state.blocked ? state.wantsOpen : !state.wantsOpen
  }
  func angle(_ room: Room) -> Float { progress(room) * (.pi / 2) * room.swing }

  // Short boxes follow the leaf closely even when it is diagonal. Keeping the
  // count fixed also bounds collision and camera work per frame.
  static let segmentCount = 16
  static func bounds(_ room: Room, progress: Float) -> [Bounds] {
    let angle = progress * (.pi / 2) * room.swing
    let direction = SIMD2(sin(angle), cos(angle))
    let pad = SIMD2<Float>(repeating: collisionHalfThickness)
    return (0..<segmentCount).map { index in
      let start = room.hinge + direction * (length * Float(index) / Float(segmentCount))
      let end = room.hinge + direction * (length * Float(index + 1) / Float(segmentCount))
      return Bounds(simd_min(start, end) - pad, simd_max(start, end) + pad)
    }
  }
  var blockers: [Bounds] { Room.allCases.flatMap { Self.bounds($0, progress: progress($0)) } }

  func candidate(player: SIMD2<Float>, facing: Float) -> Room? {
    guard player.x.isFinite, player.y.isFinite, facing.isFinite else { return nil }
    let forward = SIMD2<Float>(sin(facing), -cos(facing))
    return Room.allCases.filter { room in
      let delta = room.threshold - player
      let distance = simd_length(delta)
      return distance < 1.65 && (distance < 0.20 || simd_dot(delta / distance, forward) > 0.20)
    }.min { simd_distance_squared($0.threshold, player) < simd_distance_squared($1.threshold, player) }
  }
  mutating func toggle(_ room: Room) {
    let index = room.rawValue
    if !states[index].blocked { states[index].wantsOpen.toggle() }
    states[index].blocked = false
    states[index].target = states[index].wantsOpen ? 1 : 0
  }
  /// Each corresponding segment's endpoint union contains its quarter-turn
  /// sweep, whose coordinates are monotone over the entire permitted swing.
  mutating func advance(_ dt: Float, player: SIMD2<Float>) -> Room? {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return nil }
    var blocked: Room?
    for room in Room.allCases {
      let index = room.rawValue, old = states[index].progress, target = states[index].target
      guard old != target else { continue }
      let next = old + max(-dt / Self.duration, min(dt / Self.duration, target - old))
      let a = Self.bounds(room, progress: old), b = Self.bounds(room, progress: next)
      let intersectsPlayer = zip(a, b).contains { from, to in
        Bounds(simd_min(from.lower, to.lower), simd_max(from.upper, to.upper))
          .contains(player, margin: 0.28)
      }
      if intersectsPlayer {
        states[index].target = old
        states[index].blocked = true
        if blocked == nil { blocked = room }
      } else {
        states[index].progress = next
      }
    }
    return blocked
  }

  static func mesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    // Local origin is the hinge, +Z lies along the closed leaf.
    kit.box([0, height / 2, length / 2], [halfThickness * 2, height, length], .wood, [0.34,0.29,0.23])
    for side: Float in [-1, 1] {
      kit.box([side * (halfThickness + 0.012),1.05,length - 0.18], [0.035,0.07,0.19], .metal, [0.51,0.52,0.49])
    }
    return kit
  }
}
