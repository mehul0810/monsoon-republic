import AegisCore
import MonsoonWorld
import simd

extension QuarterSession {
  /// Look from the character's front when possible, sweeping around nearby
  /// furniture and doors so a wardrobe against a wall remains usable.
  func homeAppearanceView(_ tab: BungalowHUDTab, viewportWidth: Float = 0,
                          viewportHeight: Float = 0, panelWidth: Float = 0) -> QuarterViewpoint? {
    guard tab != .activities, canStyleAtHome else { return nil }
    let position = scene.player.position
    let forward = Pose(position: .zero, heading: facing).forward
    let right = SIMD2<Float>(-forward.y, forward.x)
    let directions = [forward, simd_normalize(forward * 0.55 + right * 0.84),
                      simd_normalize(forward * 0.55 - right * 0.84), right, -right]
    let distance: Float = tab == .face ? 1.10 : 2.65
    let blockers = layout.pedestrianObstacles + bungalowDoors.blockers
    var choice = forward
    var bestScore: Float = -.infinity
    var bestDistance: Float = 0
    for direction in directions {
      let clear = FollowCamera.clearDistance(from: position, toward: position + direction * distance,
                                             blockers: blockers, padding: 0.10)
      let score = clear / distance + 0.20 * simd_dot(direction, forward)
      if score > bestScore { choice = direction; bestScore = score; bestDistance = clear }
    }
    guard bestDistance >= (tab == .face ? 0.38 : 0.55) else { return nil }
    let floor = QuarterSession.floor(at: position)
    let targetHeight: Float = tab == .face ? 1.53 : 0.99
    let eyeHeight: Float = tab == .face ? 1.55 : 1.18
    var target = V3(position.x, floor + targetHeight, position.y)
    let eye = V3(position.x + choice.x * bestDistance, floor + eyeHeight, position.y + choice.y * bestDistance)
    if viewportWidth.isFinite, viewportHeight.isFinite, panelWidth.isFinite,
       viewportWidth > panelWidth, viewportHeight > 0, panelWidth > 0 {
      let shift = bestDistance * tan(0.50) * panelWidth / viewportHeight
      target += V3(choice.y * shift, 0, -choice.x * shift)
    }
    return QuarterViewpoint(eye: eye, target: target, playerFacing: atan2(choice.x, -choice.y))
  }
}
