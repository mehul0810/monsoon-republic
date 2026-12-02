import AegisCore
import MonsoonWorld
import simd

/// One book with a persistent place on the coffee table. A transition only
/// changes ownership at contact; interruption keeps the last completed state.
struct BungalowPickup {
  static let book = SIMD2<Float>(45.15, -5.05)
  static let stance = SIMD2<Float>(45.70, -5.05)
  static let duration: Float = 1.8
  static let contact: Float = 0.9
  private(set) var held = false
  private(set) var elapsed: Float = 0
  private(set) var changing = false
  private(set) var placing = false
  private(set) var approaching = false

  func reachable(player: SIMD2<Float>, yaw: Float) -> Bool {
    guard player.x.isFinite, player.y.isFinite, yaw.isFinite,
          simd_distance(player, Self.stance) <= 0.22 else { return false }
    let forward = SIMD2<Float>(sin(yaw), -cos(yaw))
    let toBook = Self.book - player
    return simd_dot(toBook, forward) > simd_length(toBook) * 0.85
  }

  mutating func begin(player: SIMD2<Float>) {
    guard !changing else { return }
    elapsed = 0
    placing = held
    changing = true
    approaching = simd_distance(player, Self.stance) > 0.001
  }
  mutating func arrived() { approaching = false }
  mutating func cancel() { changing = false; approaching = false }
  mutating func advance(_ dt: Float, interrupted: Bool) {
    guard changing else { return }
    if interrupted { cancel(); return }
    guard !approaching else { return }
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    elapsed = min(Self.duration, elapsed + dt)
    if elapsed >= Self.contact { held = !placing }
    if elapsed >= Self.duration { changing = false }
  }
  var clipTime: Float { placing ? Self.duration - elapsed : elapsed }
}
