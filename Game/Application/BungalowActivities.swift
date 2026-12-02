import AegisCore
import MonsoonWorld
import simd

/// Everyday objects in the home scene. Reach targets sit on the accessible
/// side of each fixture, and the room walls and door leaves block the ray.
struct BungalowActivities {
  enum Fixture: CaseIterable {
    case television, kitchenTap, cooktop, bed, wardrobe, basin, toilet, shower
    case livingLight, kitchenLight, bedroomLight, bathroomLight

    var point: SIMD2<Float> {
      switch self {
      case .television: [47.9, -0.803]
      case .kitchenTap: [53.7, -6.64]
      case .cooktop: [54.70, -4.25]
      case .bed: [44.30, 5.75]
      case .wardrobe: [44.5, 3.80]
      case .basin: [53.65, 7.00]
      case .toilet: [57.18, 5.80]
      case .shower: [58.44, 4.45]
      case .livingLight: [48.66, -3.14]
      case .kitchenLight: [51.34, -3.14]
      case .bedroomLight: [48.66, 4.26]
      case .bathroomLight: [51.34, 4.26]
      }
    }

    func isInReach(of player: SIMD2<Float>, looking forward: SIMD2<Float>) -> Bool {
      let target = point
      // The room partition lies between the room's two inside floor edges.
      guard KavyaBungalow.house.contains(player, margin: -0.18),
            (target.x < 50 ? player.x < 48.7 : player.x > 51.3),
            (target.y < 0 ? player.y < -0.1 : player.y > 0.1)
      else { return false }
      switch self {
      case .kitchenTap, .wardrobe: guard player.y > target.y else { return false }
      case .television, .basin, .toilet: guard player.y < target.y else { return false }
      case .shower: guard player.x < target.x else { return false }
      case .bed: guard player.y < target.y else { return false }
      default: break
      }
      let direction = target - player
      let distance = simd_length(direction)
      return distance > 0.05 && distance <= 1.55 && simd_dot(direction, forward) > distance * 0.52
    }

    /// The target fixture itself is allowed on the ray. Other furniture can
    /// interrupt reach even in the correct room.
    var footprint: Bounds? {
      switch self {
      case .television: KavyaBungalow.televisionConsole
      case .kitchenTap: KavyaBungalow.kitchenCounter
      case .cooktop: KavyaBungalow.kitchenIsland
      case .bed: KavyaBungalow.bed
      case .wardrobe: KavyaBungalow.wardrobe
      case .basin: KavyaBungalow.washbasin
      case .toilet: KavyaBungalow.toilet
      default: nil
      }
    }

    var lightIndex: Int? {
      switch self {
      case .livingLight: 0
      case .kitchenLight: 1
      case .bedroomLight: 2
      case .bathroomLight: 3
      default: nil
      }
    }
  }

  enum Cooking: Equatable { case ready, heating, cooked }

  private(set) var televisionOn = false
  private(set) var kitchenTapOn = false
  private(set) var showerOn = false
  private(set) var bedMade = true
  private(set) var wardrobePanelShifted = false
  private(set) var wardrobeSlide: Float = 0
  private(set) var cooking: Cooking = .ready
  private(set) var cookSeconds: Float = 0
  private(set) var washSeconds: Float = 0
  private(set) var flushSeconds: Float = 0
  private(set) var lights = SIMD4<Float>(repeating: 1)

  static func candidate(player: SIMD2<Float>, yaw: Float, doors: BungalowDoors) -> Fixture? {
    guard player.x.isFinite, player.y.isFinite, yaw.isFinite else { return nil }
    let view = SIMD2(sin(yaw), -cos(yaw))
    let nearby = Fixture.allCases.filter { $0.isInReach(of: player, looking: view) }
    guard !nearby.isEmpty else { return nil }
    let solid = KavyaBungalow.walls + doors.blockers
    return nearby.filter { fixture in
      let blockers = solid + KavyaBungalow.furniture.filter { $0 != fixture.footprint }
      let distance = simd_distance(player, fixture.point)
      return FollowCamera.clearDistance(from: player, toward: fixture.point,
        blockers: blockers, padding: 0) >= distance - 0.001
    }.min { simd_distance_squared(player, $0.point) < simd_distance_squared(player, $1.point) }
  }

  func action(for fixture: Fixture) -> String? {
    if let index = fixture.lightIndex { return lights[index] == 0 ? "Turn on room light" : "Turn off room light" }
    return switch fixture {
    case .television: televisionOn ? "Turn off TV" : "Turn on TV"
    case .kitchenTap: kitchenTapOn ? "Turn off kitchen tap" : "Run kitchen tap"
    case .cooktop: cooking == .heating ? "Turn off cooktop" : cooking == .cooked ? "Clear pan" : "Fry an egg"
    case .bed: bedMade ? "Fold back the bed runner" : "Lay out the bed runner"
    case .wardrobe: wardrobePanelShifted ? "Slide wardrobe panel right" : "Slide wardrobe panel left"
    case .basin: washSeconds == 0 ? "Wash hands" : nil
    case .toilet: flushSeconds == 0 ? "Flush toilet" : nil
    case .shower: showerOn ? "Turn off shower" : "Run shower"
    default: nil
    }
  }

  mutating func use(_ fixture: Fixture) {
    if let index = fixture.lightIndex {
      lights[index] = 1 - lights[index]
      return
    }
    switch fixture {
    case .television: televisionOn.toggle()
    case .kitchenTap: kitchenTapOn.toggle()
    case .shower: showerOn.toggle()
    case .bed: bedMade.toggle()
    case .wardrobe: wardrobePanelShifted.toggle()
    case .basin:
      if washSeconds == 0 { washSeconds = 3 }
    case .toilet:
      if flushSeconds == 0 { flushSeconds = 1.8 }
    case .cooktop:
      if cooking == .ready {
        cooking = .heating
        cookSeconds = 5
      } else {
        cooking = .ready
        cookSeconds = 0
      }
    default: break
    }
  }

  mutating func consumeCookedFood() {
    if cooking == .cooked { cooking = .ready; cookSeconds = 0 }
  }

  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    washSeconds = max(0, washSeconds - dt)
    flushSeconds = max(0, flushSeconds - dt)
    if cooking == .heating {
      cookSeconds = max(0, cookSeconds - dt)
      if cookSeconds == 0 { cooking = .cooked }
    }
    let target: Float = wardrobePanelShifted ? 1 : 0
    let step = dt / 0.6
    wardrobeSlide += min(step, max(-step, target - wardrobeSlide))
  }
}
