import simd

/// Local bungalow simulation state. At the default rate an empty bladder
/// reaches capacity after eight real minutes of fixed-step gameplay.
struct BungalowHygiene {
  static let fillSeconds: Float = 480
  static let emergencyThreshold: Float = 0.8
  static let reliefSeconds: Float = 2
  static let maximumPuddles = 12

  private(set) var urge: Float
  private(set) var puddles: [SIMD2<Float>] = []
  private(set) var wetItemIDs = Set<String>()

  init(urge: Float = 0) {
    self.urge = urge.isFinite ? min(1,max(0,urge)) : 0
  }

  /// Returns true once when capacity is reached. Relief in progress holds the
  /// current urge until it completes or is canceled.
  mutating func advance(_ dt: Float, reliefStarted: Bool, position: SIMD2<Float>,
                        appearance: BungalowAppearance) -> Bool {
    guard dt.isFinite, dt > 0, dt <= 0.1, position.x.isFinite, position.y.isFinite,
          !reliefStarted else { return false }
    urge = min(1, urge + dt / Self.fillSeconds)
    guard urge >= 1 else { return false }
    for layer: BungalowAppearance.Layer in [.innerBottom,.outerBottom] where appearance.isVisible(layer) {
      wetItemIDs.insert(appearance.selectedItem(for: layer).id)
    }
    addPuddle(at: position)
    urge = 0
    return true
  }

  mutating func completeRelief(at position: SIMD2<Float>, toilet: Bool) {
    guard position.x.isFinite, position.y.isFinite else { return }
    urge = 0
    if !toilet { addPuddle(at: position) }
  }

  private mutating func addPuddle(at position: SIMD2<Float>) {
    if puddles.count == Self.maximumPuddles { puddles.removeFirst() }
    puddles.append(position)
  }

  mutating func removePuddle(at index: Int) {
    guard puddles.indices.contains(index) else { return }
    puddles.remove(at: index)
  }

  func isWornWet(_ appearance: BungalowAppearance) -> Bool {
    [BungalowAppearance.Layer.innerBottom,.outerBottom].contains {
      appearance.isVisible($0) && wetItemIDs.contains(appearance.selectedItem(for: $0).id)
    }
  }

  mutating func refreshWornClothes(_ appearance: BungalowAppearance) {
    for layer: BungalowAppearance.Layer in [.innerBottom,.outerBottom] where appearance.isVisible(layer) {
      wetItemIDs.remove(appearance.selectedItem(for: layer).id)
    }
  }
}
