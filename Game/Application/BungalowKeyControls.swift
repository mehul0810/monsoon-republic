import MonsoonWorld
import simd

enum BungalowPreview { case wardrobe, face }

struct BungalowKeyControls {
  enum Command: Equatable {
    case routine(HomeAction)
    case fixture
    case tea
    case putAwayTea
    case skipVisit
    case book
    case wardrobe
    case cleanWetSpot
    case changeWetClothes
    case inviteNeighbor(Int)
    case conversation(Int)
    case evening
    case pullBack
    case skipIntimate
  }

  struct Prompt: Equatable {
    let key: UInt16
    let label: String
    let command: Command

    var keycap: String {
      switch key {
      case 14: "E"
      case 12: "Q"
      case BungalowKeyControls.teaKey: "B"
      case BungalowKeyControls.bookKey: "M"
      case BungalowKeyControls.putAwayKey: "U"
      case 49: "Space"
      case 53: "Esc"
      case BungalowKeyControls.emergencyKey: "T"
      case BungalowKeyControls.cleanupKey: "K"
      case BungalowKeyControls.dryClothesKey: "Y"
      case BungalowKeyControls.inviteKey: "I"
      case BungalowKeyControls.conversationKey: "N"
      case BungalowKeyControls.eveningKey: "O"
      default: "G"
      }
    }
  }

  let clips: Set<String>
  let layers: [BungalowAppearance.Layer]
  let expressions: Set<BungalowAppearance.Expression>
  let variants: Set<String>
  private(set) var preview: BungalowPreview?
  private(set) var layerIndex = 0
  private(set) var showsHelp = false
  static let emergencyKey: UInt16 = 17
  static let cleanupKey: UInt16 = 40
  static let dryClothesKey: UInt16 = 16
  private(set) var skippedWith: UInt16? = nil
  static let putAwayKey: UInt16 = 32
  static let teaKey: UInt16 = 11
  static let bookKey: UInt16 = 46
  static let inviteKey: UInt16 = 34
  static let conversationKey: UInt16 = 45
  static let eveningKey: UInt16 = 31
  private(set) var wantsEvening = false
  private var conversationTarget: Int? = nil
  static let numberKeys: [UInt16] = [18,19,20,21,23]

  init(clips: Set<String>, layers: [BungalowAppearance.Layer],
       expressions: Set<BungalowAppearance.Expression>, variants: Set<String> = []) {
    self.clips = clips
    self.layers = layers
    self.expressions = expressions
    self.variants = variants
  }

  func prompts(in session: QuarterSession) -> [Prompt] {
    guard KavyaBungalow.isLayout(session.layout), session.physicsFailure == nil else { return [] }

    let available = session.homeActions.filter { option in
      guard option.enabled else { return false }
      // Hygiene still needs a way to resolve urgency with the bundled avatar.
      if option.id == .useToilet || option.id == .emergencyRelief { return true }
      return option.id.clip.map { clips.contains($0.rawValue) } ?? true
    }
    if session.visitShot != nil {
      var choices = [Prompt(key:49,label:"Skip scene",command:.skipVisit)]
      if let relief = available.first(where: { $0.id == .emergencyRelief }) {
        choices.append(Prompt(key:Self.emergencyKey,label:relief.title,command:.routine(relief.id)))
      }
      return choices
    }
    let evening = Prompt(key:Self.eveningKey,label:"Activities here",command:.evening)
    if let scene = session.bungalowIntimate.scene {
      var choices: [Prompt] = [Prompt(key:53,label:"Pull back",command:.pullBack), evening]
      if scene.phase == .story {
        choices.append(Prompt(key:49,label:"Skip story scene",command:.skipIntimate))
      }
      return choices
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
      prompts.append(Prompt(key:Self.conversationKey,label:"Say something to \(name)",command:.conversation(index)))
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
    if let action = session.visitTeaCommand {
      if case .cancel = action {
        prompts.append(Prompt(key:Self.putAwayKey,label:action.label,command:.putAwayTea))
      } else {
        prompts.append(Prompt(key:Self.teaKey,label:action.label,command:.tea))
      }
    }
    if clips.contains("bookReach"), session.canHandleBook {
      prompts.append(Prompt(key:Self.bookKey,label:session.bungalowPickup.held ? "Put book down" : "Pick up book",command:.book))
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
    if !session.bungalowEveningChoices().isEmpty { prompts.append(evening) }
    return prompts
  }

  mutating func takeConversationTarget() -> Int? {
    defer { conversationTarget = nil }
    return conversationTarget
  }

  mutating func takeEveningRequest() -> Bool {
    defer { wantsEvening = false }
    return wantsEvening
  }

  mutating func release(_ key: UInt16) {
    if skippedWith == key { skippedWith = nil }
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
    if skippedWith == key {
      if repeated { return true }
      skippedWith = nil
    }
    if session.visitShot != nil {
      switch key {
      case 49, 53:
        if !repeated { session.skipVisitShot(); skippedWith = key }
        return true
      case Self.emergencyKey:
        if !repeated, prompts(in:session).contains(where: { $0.key == key }) {
          session.skipVisitShot()
          session.performHomeAction(.emergencyRelief)
        }
        return true
      case 0, 1, 2, 13, 123...126, 15:
        if !repeated { session.skipVisitShot() }
        return false
      default: return true
      }
    }
    if session.bungalowIntimate.scene != nil {
      if !repeated, key == 53 { session.pullBackBungalowIntimate() }
      if !repeated, key == 49 { session.skipBungalowIntimate() }
      if key == 53 || key == 49 { skippedWith = key; return true }
      if [0,1,2,13,123,124,125,126].contains(key) {
        if !repeated { session.pullBackBungalowIntimate() }
        return false
      }
      if key != Self.eveningKey && key != 15 { return true }
    }
    if preview == nil, let pose = BungalowStationaryPose.Kind.allCases.first(where:{ $0.key == key }),
       !clips.contains(pose.rawValue) { return true }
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
    guard [14,12,5,Self.cleanupKey,Self.dryClothesKey,Self.inviteKey,Self.conversationKey,
           Self.eveningKey,Self.teaKey,Self.putAwayKey,Self.bookKey].contains(key) else { return false }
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
    case .tea:
      session.performVisitTeaInteraction()
    case .putAwayTea:
      session.putTeaAway()
    case .skipVisit:
      session.skipVisitShot()
    case .book:
      session.handleBook()
    case .cleanWetSpot:
      session.cleanNearestPuddle()
    case .changeWetClothes:
      session.refreshWetClothes()
    case .inviteNeighbor(let index):
      session.inviteBungalowNeighbor(index)
    case .conversation(let index):
      conversationTarget = index
    case .evening:
      wantsEvening = true
    case .pullBack:
      session.pullBackBungalowIntimate()
    case .skipIntimate:
      session.skipBungalowIntimate()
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
        session.changeWardrobe(.toggle(layers[number]),supportedClips:clips)
      } else if key == 125 || key == 126 {
        layerIndex = (layerIndex + layers.count + (key == 125 ? 1 : -1)) % layers.count
      } else if key == 123 || key == 124 {
        let layer = layers[layerIndex]
        let items = BungalowAppearance.availableItems(for:layer,variants:variants)
        let worn = session.homeAppearance.selectedItem(for:layer)
        if let index = items.firstIndex(where: { $0.id == worn.id }) {
          let next = (index + items.count + (key == 124 ? 1 : -1)) % items.count
          session.changeWardrobe(.wear(items[next].id),supportedClips:clips)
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
  var teaObjective: String? {
    if bungalowPickup.held { return "Return the book to the coffee table to free your hands" }
    switch visitTea.stage {
    case .idle:
      if visitTea.mintCollected { return "Garden mint picked · Fill the kettle at the kitchen sink" }
      if let guest = bungalowNeighbors.people.first(where: { $0.visit == .visiting }) {
        return "\(guest.name) is visiting · Meet in the \(KavyaBungalow.place(at:guest.position).lowercased()) to offer tea"
      }
      return nil
    case .offered: return "Fill the kettle at the kitchen sink"
    case .filled: return bungalowActivities.cooking == .ready ? "Take the kettle to the kitchen hob" : "Clear the pan to free the hob"
    case .brewing: return "Tea is brewing at the hob"
    case .ready: return "Collect the tea from the hob"
    case .carrying:
      if let index = visitTea.guestID {
        let guest = bungalowNeighbors.people[index]
        return "Bring the tea to \(guest.name) in the \(KavyaBungalow.place(at:guest.position).lowercased())"
      }
      return "Find a place to enjoy your tea"
    case .served, .drunk: return "Wash the tea things at the kitchen sink"
    }
  }

  var canStyleAtHome: Bool {
    KavyaBungalow.isLayout(layout) && !bungalowPickup.held && !bungalowPickup.changing && activeHomeAction == nil && homePerformance.clip == .idle &&
      !scene.driving && jumpHeight == 0 && crouch < 0.05 && squat < 0.05 && !input.crouch && !input.squat
  }

  var atDressingRail: Bool {
    BungalowActivities.candidate(player:scene.player.position,yaw:yaw,doors:bungalowDoors) == .wardrobe
  }
}
