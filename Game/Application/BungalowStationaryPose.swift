import simd

/// Reversible, stationary poses. Movement requests first return to standing.
struct BungalowStationaryPose {
  enum Kind: String, CaseIterable {
    case bendForward, bendBackward, handsKnees
    var key: UInt16 {
      switch self { case .bendForward: 22; case .bendBackward: 26; case .handsKnees: 28 }
    }
    var clip: BungalowCharacterPerformance.Clip {
      switch self { case .bendForward: .bendForward; case .bendBackward: .bendBackward; case .handsKnees: .handsKnees }
    }
  }
  static let duration: Float = 1.5
  static var clipIDs: Set<String> { Set(Kind.allCases.map(\.rawValue)) }
  private(set) var active: Kind?
  private var desired: Kind?
  private(set) var progress: Float = 0
  var isNeutral: Bool { active == nil }

  mutating func toggle(_ next: Kind) {
    desired = desired == next ? nil : next
    if active == nil, let desired { active = desired }
  }
  mutating func returnToStanding() { desired = nil }
  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0, dt <= 0.1, let current = active else { return }
    if current == desired {
      progress = min(1,progress + dt / Self.duration)
    } else {
      progress = max(0,progress - dt / Self.duration)
      if progress == 0 { active = desired }
    }
  }
}
