import MonsoonWorld
import simd

enum BungalowPreview { case wardrobe, face }

struct BungalowKeyControls {
  enum Command: Equatable {
    case routine(HomeAction)
    case fixture
    case wardrobe
    case cleanWetSpot
    case changeWetClothes
    case inviteNeighbor(Int)
  }

  struct Prompt: Equatable {
    let key: UInt16
    let label: String
    let command: Command

    var keycap: String {
      switch key {
      case 14: "E"
      case 12: "Q"
      case BungalowKeyControls.emergencyKey: "T"
      case BungalowKeyControls.cleanupKey: "K"
      case BungalowKeyControls.dryClothesKey: "Y"
      case BungalowKeyControls.inviteKey: "I"
      default: "G"
      }
    }
  }

  let clips: Set<String>
  let layers: [BungalowAppearance.Layer]
  let expressions: Set<BungalowAppearance.Expression>
  private(set) var preview: BungalowPreview?
  private(set) var layerIndex = 0
  private(set) var showsHelp = false
  static let emergencyKey: UInt16 = 17
  static let cleanupKey: UInt16 = 40
  static let dryClothesKey: UInt16 = 16
  static let inviteKey: UInt16 = 34
  static let numberKeys: [UInt16] = [18,19,20,21,23]

  func prompts(in session: QuarterSession) -> [Prompt] {
    guard KavyaBungalow.isLayout(session.layout), session.physicsFailure == nil else { return [] }

    let available = session.homeActions.filter { option in
      guard option.enabled else { return false }
      // Hygiene still needs a way to resolve urgency with the bundled avatar.
      if option.id == .useToilet || option.id == .emergencyRelief { return true }
      return option.id.clip.map { clips.contains($0.rawValue) } ?? true
    }
    if session.activeHomeAction != nil {
      return available.map { Prompt(key:$0.id == .emergencyRelief ? Self.emergencyKey : 14,label:$0.title,command:.routine($0.id)) }
    }

    let emergency = available.first { $0.id == .emergencyRelief }
    let actions = available.filter { $0.id != .emergencyRelief }
    let primary = actions.filter { $0.id != .sitSofaRelaxed && $0.id != .sleepBed }.min {
      simd_distance_squared($0.id.stance,session.scene.player.position)
        < simd_distance_squared($1.id.stance,session.scene.player.position)
    }
    var fixtureLabel: String?
    switch session.interaction {
    case .bungalowDoor(let room, let opening): fixtureLabel = "\(opening ? "Open" : "Close") \(room.name) door"
    case .bungalowFixture(_, let action): fixtureLabel = action
    case .bungalowNeighbor(_, let name, _): fixtureLabel = "Talk to \(name)"
    default: break
    }
    var prompts: [Prompt] = []
    if case .bungalowNeighbor(let index, let name, let canInvite) = session.interaction {
      prompts.append(Prompt(key:14,label:"Talk to \(name)",command:.fixture))
      if canInvite { prompts.append(Prompt(key:Self.inviteKey,label:"Invite \(name) inside",command:.inviteNeighbor(index))) }
      fixtureLabel = nil
    }
    if prompts.isEmpty, !layers.isEmpty, session.atDressingRail, session.canStyleAtHome {
      prompts.append(Prompt(key:14,label:"Change clothes",command:.wardrobe))
    } else if prompts.isEmpty, let primary {
      prompts.append(Prompt(key:14,label:primary.title,command:.routine(primary.id)))
      let paired: HomeAction? = primary.id == .sitBed ? .sleepBed : primary.id == .sitSofa ? .sitSofaRelaxed : nil
      let secondary = actions.first { $0.id == paired }
        ?? actions.first { $0.id != primary.id }
      if let secondary {
        prompts.append(Prompt(key:12,label:secondary.title,command:.routine(secondary.id)))
      }
    } else if prompts.isEmpty, let alternative = actions.first {
      prompts.append(Prompt(key:14,label:alternative.title,command:.routine(alternative.id)))
    }
    if let fixtureLabel {
      prompts.append(Prompt(key:prompts.isEmpty ? 14 : 5,label:fixtureLabel,command:.fixture))
    }
    if let emergency {
      prompts.append(Prompt(key:Self.emergencyKey,label:emergency.title,command:.routine(emergency.id)))
    }
    if session.canCleanNearestPuddle {
      prompts.append(Prompt(key:Self.cleanupKey,label:"Clean wet spot",command:.cleanWetSpot))
    }
    if layers.isEmpty, session.canRefreshWetClothes {
      prompts.append(Prompt(key:Self.dryClothesKey,label:"Change into dry clothes",command:.changeWetClothes))
    }
    return prompts
  }

  mutating func closePreview() { preview = nil }

  mutating func refresh(_ session: QuarterSession) {
    guard preview != nil else { return }
    if !session.canStyleAtHome || (preview == .wardrobe && !session.atDressingRail) {
      closePreview()
    }
  }

  /// Called by the live game and the offscreen route. Context is resolved from
  /// the current simulation state at key-down, before an interaction can start.
  @discardableResult mutating func press(_ key: UInt16, repeated: Bool = false,
                                         in session: inout QuarterSession) -> Bool {
    guard KavyaBungalow.isLayout(session.layout) else { return false }
    refresh(session)
    if key == 4 {
      if !repeated { showsHelp.toggle() }
      return true
    }
    if key == Self.emergencyKey {
      if !repeated, prompts(in:session).contains(where:{ $0.key == key }) {
        closePreview()
        session.performHomeAction(.emergencyRelief)
      }
      return true
    }
    if let preview {
      if key == 53 || (preview == .wardrobe && key == 14) || (preview == .face && key == 3) {
        if !repeated { closePreview() }
        return true
      }
      if [0,1,2,13,49,8,6,15].contains(key) {
        closePreview()
        return false
      }
      if !repeated { changeAppearance(with:key,preview:preview,in:&session) }
      return true
    }
    if key == 3, expressions.contains(where: { $0 != .neutral }), session.canStyleAtHome {
      if !repeated {
        session.input.clear(keepingModifiers:true)
        preview = .face
      }
      return true
    }
    guard [14,12,5,Self.cleanupKey,Self.dryClothesKey,Self.inviteKey].contains(key) else { return false }
    guard let prompt = prompts(in:session).first(where: { $0.key == key }) else {
      // Q still turns the camera when there is no alternate action in reach.
      return key != 12
    }
    guard !repeated else { return true }
    switch prompt.command {
    case .fixture:
      session.input.key(14,pressed:true)
      session.input.key(14,pressed:false)
    case .routine(let action):
      session.performHomeAction(action)
    case .cleanWetSpot:
      session.cleanNearestPuddle()
    case .changeWetClothes:
      session.refreshWetClothes()
    case .inviteNeighbor(let index):
      session.inviteBungalowNeighbor(index)
    case .wardrobe:
      session.input.clear(keepingModifiers:true)
      preview = .wardrobe
    }
    return true
  }

  private mutating func changeAppearance(with key: UInt16, preview: BungalowPreview,
                                         in session: inout QuarterSession) {
    let number = Self.numberKeys.firstIndex(of:key)
    switch preview {
    case .wardrobe:
      if key == Self.dryClothesKey {
        session.refreshWetClothes()
      } else if let number, layers.indices.contains(number) {
        layerIndex = number
        session.homeAppearance.perform(.toggle(layers[number]),atWardrobe:true,standing:true)
      } else if key == 125 || key == 126 {
        layerIndex = (layerIndex + layers.count + (key == 125 ? 1 : -1)) % layers.count
      } else if key == 123 || key == 124 {
        let layer = layers[layerIndex]
        let items = BungalowAppearance.items(for:layer)
        let worn = session.homeAppearance.selectedItem(for:layer)
        if let index = items.firstIndex(where: { $0.id == worn.id }) {
          let next = (index + items.count + (key == 124 ? 1 : -1)) % items.count
          session.homeAppearance.perform(.wear(items[next].id),atWardrobe:true,standing:true)
        }
      }
    case .face:
      let options = BungalowAppearance.Expression.allCases
      if let number, options.indices.contains(number), expressions.contains(options[number]) {
        session.homeAppearance.perform(.expression(options[number]),atWardrobe:false,standing:true,now:session.time)
      }
    }
  }
}

extension QuarterSession {
  var canStyleAtHome: Bool {
    KavyaBungalow.isLayout(layout) && activeHomeAction == nil && homePerformance.clip == .idle &&
      !scene.driving && jumpHeight == 0 && crouch < 0.05 && squat < 0.05 && !input.crouch && !input.squat
  }

  var atDressingRail: Bool {
    BungalowActivities.candidate(player:scene.player.position,yaw:yaw,doors:bungalowDoors) == .wardrobe
  }
}
