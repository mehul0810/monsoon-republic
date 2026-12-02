import simd

/// Local bungalow simulation state. At the default rate an empty bladder
/// reaches capacity after 500 seconds at rest or walking, or 100 seconds while running.
struct BungalowHygiene {
  static let fillSeconds: Float = 500
  static let runningFillSeconds: Float = 100
  static let emergencyThreshold: Float = 0.2
  static let reliefSeconds: Float = 2
  static let maximumPuddles = 12

  struct Puddle: Equatable {
    let position: SIMD2<Float>
    /// Fraction of the maximum volume discharged at full capacity.
    let volume: Float
    var radiusScale: Float { volume.squareRoot() }
  }

  private var filled: Double
  var urge: Float { Float(filled) }
  private(set) var puddles: [Puddle] = []
  private(set) var wetItemIDs = Set<String>()

  init(urge: Float = 0, puddles: [Puddle] = []) {
    self.filled = urge.isFinite ? Double(min(1,max(0,urge))) : 0
    self.puddles = Array(puddles.filter { $0.position.x.isFinite && $0.position.y.isFinite && $0.volume > 0 && $0.volume <= 1 }.suffix(Self.maximumPuddles))
  }

  /// Returns true once when capacity is reached. Relief in progress holds the
  /// current urge until it completes or is canceled.
  mutating func advance(_ dt: Float, reliefStarted: Bool, position: SIMD2<Float>,
                        appearance: BungalowAppearance, running: Bool = false) -> Bool {
    guard dt.isFinite, dt > 0, dt <= 0.1, position.x.isFinite, position.y.isFinite,
          !reliefStarted else { return false }
    filled = min(1, filled + Double(dt) / Double(running ? Self.runningFillSeconds : Self.fillSeconds))
    guard filled >= 1 else { return false }
    for layer: BungalowAppearance.Layer in [.innerBottom,.outerBottom] where appearance.isVisible(layer) {
      wetItemIDs.insert(appearance.selectedItem(for: layer).id)
    }
    addPuddle(at:position, volume:1)
    filled = 0
    return true
  }

  mutating func completeRelief(at position: SIMD2<Float>, toilet: Bool, fraction: Float = 1) {
    guard position.x.isFinite, position.y.isFinite, fraction.isFinite, fraction > 0 else { return }
    let drained = min(1,fraction)
    let volume = Self.output(for:urge) * drained
    filled *= 1 - Double(drained)
    if !toilet && volume > 0 { addPuddle(at:position, volume:volume) }
  }

  /// No fluid output at or below half capacity; scales continuously above it.
  static func output(for urge: Float) -> Float {
    guard urge.isFinite else { return 0 }
    return min(1, max(0, (urge - 0.5) * 2))
  }

  private mutating func addPuddle(at position: SIMD2<Float>, volume: Float) {
    if puddles.count == Self.maximumPuddles { puddles.removeFirst() }
    puddles.append(Puddle(position:position,volume:volume))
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

/// Two linked masses per garment: a guided waistband and a gravity-loaded hem.
/// The bounded solver runs at gameplay rate and stops the hem at ankle level.
struct BungalowGarmentDynamics {
  struct Strand {
    var waist: Float = 0
    var hem: Float = 0
    var waistVelocity: Float = 0
    var hemVelocity: Float = 0
  }
  private var strands: [BungalowAppearance.Layer: Strand] = [:]

  mutating func advance(_ dt: Float, targets: [BungalowAppearance.Layer: Float]) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    let steps = max(1, Int(ceil(dt / (1.0 / 120.0))))
    let h = dt / Float(steps)
    for layer in BungalowAppearance.Layer.allCases {
      var state = strands[layer] ?? Strand()
      let target = min(0.72, max(0, targets[layer, default: 0] * 0.72))
      for _ in 0..<steps {
        // Hand/hip guide, elastic waist-hem coupling, gravity and damping.
        let spring = (state.waist - state.hem) * 32
        state.waistVelocity += ((target - state.waist) * 120 - state.waistVelocity * 20 - spring) * h
        state.hemVelocity += (spring + (target > 0 ? 1.4 : 0) - state.hemVelocity * 13) * h
        state.waist += state.waistVelocity * h
        state.hem += state.hemVelocity * h
        if state.waist < 0 { state.waist = 0; state.waistVelocity = 0 }
        if state.hem < 0 { state.hem = 0; state.hemVelocity = 0 }
        // Ankle/floor collision keeps detached fabric from falling through the floor.
        if state.waist > 0.72 { state.waist = 0.72; state.waistVelocity = 0 }
        if state.hem > 0.72 { state.hem = 0.72; state.hemVelocity = 0 }
      }
      strands[layer] = state
    }
  }
  func sample(_ layer: BungalowAppearance.Layer) -> Strand { strands[layer] ?? Strand() }
  mutating func reset() { strands.removeAll() }
}
