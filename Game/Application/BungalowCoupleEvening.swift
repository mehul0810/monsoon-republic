import Foundation
import MonsoonWorld
import simd

/// Conversation details are scoped to the neighbor who heard them. The board
/// itself is session-only so a saved game never resumes with a guest in limbo.
struct BungalowCoupleEvening: Equatable {
  enum Rule: String, Codable, CaseIterable {
    case standard, extraTurn
    var label: String {
      switch self {
      case .standard: "One shot each"
      case .extraTurn: "A pocket earns another shot"
      }
    }
  }

  enum KeyAgreement: String, Codable { case knockFirst, letIn }
  enum Callback: String, Codable { case listened, quiet, apologized, meal }
  enum LampPosition: String, Codable { case nearDoor, nearWindow }

  struct Memory: Codable, Equatable {
    var carromRule: Rule?
    var phrase: String?
    var bookLent = false
    var lastGame: String?
    var spareKey: KeyAgreement?
    var interrupted: Bool?
    var callback: Callback?
    var sharedMeal: Bool?
  }

  struct Progress: Codable, Equatable {
    private var records: [BungalowNeighborID: Memory] = [:]
    var readingLamp: LampPosition?

    subscript(_ id: BungalowNeighborID) -> Memory {
      get { records[id, default: Memory()] }
      set { records[id] = newValue }
    }

    var isValid: Bool {
      records.values.allSatisfy {
        ($0.phrase.map { BungalowCoupleEvening.validPhrase($0) } ?? true) &&
          ($0.lastGame.map { ["Kavya", "guest", "draw"].contains($0) } ?? true)
      }
    }
  }

  struct Game: Equatable {
    let guest: Int
    let rule: Rule
    /// Two coins per lane. Each successful shot removes the nearest coin.
    var remaining = [2, 2, 2]
    var playerScore = 0
    var guestScore = 0
    var guestTurn = false
    var paused = false
  }

  var progress = Progress()
  private(set) var game: Game?
  private var pendingGuest: Int?
  private var careGuest: Int?
  private var lampGuest: Int?
  fileprivate var groupPlanGuest: Int?
  fileprivate var kitchenGuest: Int?
  fileprivate var kitchenObservedHeating = false

  static func validPhrase(_ value: String) -> Bool {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return !trimmed.isEmpty && trimmed.count <= 48 && trimmed.utf8.count <= 192 &&
      trimmed.rangeOfCharacter(from: .controlCharacters) == nil
  }

  var isValid: Bool { progress.isValid }

  mutating func beginRules(for index: Int) {
    pendingGuest = index
  }

  mutating func clearPending() { pendingGuest = nil }

  mutating func beginCare(for index: Int) { careGuest = index }
  mutating func beginLampDecision(for index: Int) { lampGuest = index }
  mutating func clearCare() { careGuest = nil }
  mutating func clearLampDecision() { lampGuest = nil }

  func invitationLine(for id: BungalowNeighborID) -> String? {
    switch progress[id].spareKey {
    case .knockFirst: return "I have the key. I’ll knock when I get there."
    case .letIn: return "I’ll use the key and meet you inside."
    case nil: return nil
    }
  }

  mutating func visitCallback(for id: BungalowNeighborID) -> String? {
    var memory = progress[id]
    guard let callback = memory.callback else { return nil }
    memory.callback = nil
    progress[id] = memory
    switch callback {
    case .listened: return "I appreciated you listening when I had a lot on my mind."
    case .quiet: return "It helped to have a little quiet together last time."
    case .apologized: return "Thank you for making room for me to finish what I was saying."
    case .meal: return "I enjoyed keeping you company in the kitchen last time."
    }
  }

  mutating func clearPendingIfGuestLeft(_ neighbors: BungalowNeighbors) {
    func present(_ index: Int?) -> Bool {
      guard let index else { return false }
      return neighbors.people.indices.contains(index) && neighbors.people[index].visit == .visiting
    }
    if !present(pendingGuest) { pendingGuest = nil }
    if !present(careGuest) { careGuest = nil }
    if !present(lampGuest) { lampGuest = nil }
    if !present(groupPlanGuest) { groupPlanGuest = nil }
  }

  func choices(guest index: Int, person: BungalowNeighbors.Person,
               relationship: BungalowSocialHistory.Relationship = .neighbor,
               neighbors: BungalowNeighbors? = nil) -> [BungalowEveningChoice] {
    guard person.visit == .visiting else { return [] }
    if let game {
      guard game.guest == index else { return [] }
      let score = "Kavya \(game.playerScore) · \(person.name) \(game.guestScore)"
      if game.remaining.allSatisfy({ $0 == 0 }) {
        return [BungalowEveningChoice(id: "couple.carrom.stop", title: "Put the carrom board away · " + score)]
      }
      if game.paused {
        return [
          BungalowEveningChoice(id: "couple.carrom.resume", title: "Resume carrom · \(score)"),
          BungalowEveningChoice(id: "couple.carrom.stop", title: "Put the carrom board away")
        ]
      }
      var result: [BungalowEveningChoice] = []
      for lane in 0..<3 {
        let laneName = ["left", "center", "right"][lane]
        let count = game.remaining[lane]
        result.append(BungalowEveningChoice(id: "couple.carrom.shot.\(lane)",
          title: "Shoot \(laneName) · \(count) coin\(count == 1 ? "" : "s") · \(score)"))
      }
      result.append(BungalowEveningChoice(id: "couple.carrom.pause", title: "Pause carrom"))
      result.append(BungalowEveningChoice(id: "couple.carrom.stop", title: "Put the carrom board away"))
      return result
    }
    if let neighbors, let route = neighbors.kitchenRoute, route.guest == index {
      guard route.phase != .inbound else { return [] }
      return [BungalowEveningChoice(id: "couple.kitchen.finish", title: "Finish the kitchen visit")]
    }
    if let neighbors, let host = neighbors.groupHostID, host != index { return [] }
    if let neighbors, neighbors.groupHostID == index {
      let guestName = neighbors.groupGuestID.map { neighbors.people[$0].name } ?? "guest"
      var choices = [BungalowEveningChoice(id: "couple.group.end", title: "End the gathering")]
      if let guest = neighbors.groupGuestID, neighbors.people[guest].visit == .visiting {
        choices.insert(BungalowEveningChoice(id: "couple.group.talk", title: "Talk together with \(guestName)"), at: 0)
      }
      return choices
    }
    if groupPlanGuest == index, let neighbors {
      let available = neighbors.people.indices.filter { $0 != index && neighbors.canInvite($0) }
      var options = available.map {
        BungalowEveningChoice(id: "couple.group.invite.\($0)", title: "Invite \(neighbors.people[$0].name) to join")
      }
      options.append(BungalowEveningChoice(id: "couple.group.cancel", title: "Keep the visit just us"))
      return options
    }
    if careGuest == index {
      return [
        BungalowEveningChoice(id: "couple.care.listen", title: "Listen and ask about their day"),
        BungalowEveningChoice(id: "couple.care.quiet", title: "Offer quiet company"),
        BungalowEveningChoice(id: "couple.care.tea", title: "Offer to make tea"),
        BungalowEveningChoice(id: "couple.care.interrupt", title: "Change the subject while they’re speaking")
      ]
    }
    if lampGuest == index {
      return [
        BungalowEveningChoice(id: "couple.lamp.window", title: "Place the reading lamp by the window end of the sofa"),
        BungalowEveningChoice(id: "couple.lamp.door", title: "Place the reading lamp by the door end of the sofa"),
        BungalowEveningChoice(id: "couple.lamp.cancel", title: "Leave the room as it is")
      ]
    }
    if pendingGuest == index {
      return [
        BungalowEveningChoice(id: "couple.carrom.rule.standard", title: "Play one shot each"),
        BungalowEveningChoice(id: "couple.carrom.rule.extra", title: "Play an extra shot after a pocket"),
        BungalowEveningChoice(id: "couple.carrom.cancel", title: "Maybe another time")
      ]
    }

    let memory = progress[person.id]
    var result = [
      BungalowEveningChoice(id: "couple.howareyou", title: "Ask how their day has been"),
      BungalowEveningChoice(id: "couple.lamp.plan", title: "Discuss a reading light for the sofa"),
      BungalowEveningChoice(id: "couple.kitchen.start", title: "Ask them to join you in the kitchen"),
      BungalowEveningChoice(id: "couple.group.plan", title: "Invite another neighbor to join the visit"),
      BungalowEveningChoice(id: "couple.carrom.plan", title: "Invite them to play carrom"),
      BungalowEveningChoice(id: "couple.phrase", title: "Teach a phrase",
                            textPrompt: "What phrase would you like to teach?", initialText: memory.phrase ?? ""),
      BungalowEveningChoice(id: "couple.book", title: memory.bookLent ? "Ask about the book you lent" : "Offer to lend a book")
    ]
    if relationship == .friend || relationship.romantic || memory.spareKey != nil {
      if memory.spareKey == nil {
        result.append(BungalowEveningChoice(id: "couple.key.knock", title: "Offer a spare key · please knock first"))
        result.append(BungalowEveningChoice(id: "couple.key.enter", title: "Offer a spare key · let yourself in when invited"))
      } else {
        result.append(BungalowEveningChoice(id: "couple.key.return", title: "Ask for the spare key back"))
      }
    }
    if memory.interrupted == true {
      result.append(BungalowEveningChoice(id: "couple.apologize", title: "Apologize for interrupting"))
    }
    if memory.phrase != nil {
      result.append(BungalowEveningChoice(id: "couple.phrase.recall", title: "Ask if they remember the phrase"))
    }
    return result
  }

  mutating func startGame(index: Int, rule: Rule) {
    game = Game(guest: index, rule: rule)
    pendingGuest = nil
  }

  mutating func pauseGame(_ paused: Bool) { game?.paused = paused }

  mutating func stopGame() { game = nil; pendingGuest = nil }

  /// One explicit player shot is followed by at most six NPC shots. An empty
  /// lane misses. The retained lane counts determine both score and rendering.
  mutating func shoot(lane: Int, guestID: BungalowNeighborID) -> String? {
    guard var game, !game.paused, !game.guestTurn, (0..<3).contains(lane),
          game.remaining.count == 3, game.remaining.contains(where: { $0 > 0 }) else { return nil }
    var result: [String] = []
    let names = ["left", "center", "right"]
    let playerPocketed = game.remaining[lane] > 0
    if playerPocketed {
      game.remaining[lane] -= 1
      game.playerScore += 1
      result.append("Kavya pockets a coin from the \(names[lane]) lane.")
    } else {
      result.append("Kavya’s shot misses the empty \(names[lane]) lane.")
    }

    if game.remaining.allSatisfy({ $0 == 0 }) {
      self.game = game
      return result.joined(separator: " ") + finishGame(id: guestID)
    }
    // Under the extra-shot rule, a successful player shot leaves their turn
    // active until they miss. Each choice remains interruptible.
    if game.rule == .extraTurn && playerPocketed {
      self.game = game
      return result.joined(separator: " ") + " Take another shot."
    }

    game.guestTurn = true
    let preference: [Int]
    switch guestID {
    case .idris: preference = [0, 1, 2]
    case .elena: preference = [1, 2, 0]
    case .mahesh: preference = [2, 0, 1]
    }
    repeat {
      guard let target = preference.first(where: { game.remaining[$0] > 0 }) else { break }
      game.remaining[target] -= 1
      game.guestScore += 1
      result.append("\(guestID.rawValue) pockets a coin from the \(names[target]) lane.")
    } while game.rule == .extraTurn && game.remaining.contains(where: { $0 > 0 })
    game.guestTurn = false
    self.game = game
    if game.remaining.allSatisfy({ $0 == 0 }) {
      return result.joined(separator: " ") + finishGame(id: guestID)
    }
    return result.joined(separator: " ") + " Your turn."
  }

  private mutating func finishGame(id: BungalowNeighborID) -> String {
    guard let game else { return "" }
    var memory = progress[id]
    if game.playerScore == game.guestScore {
      memory.lastGame = "draw"
    } else {
      memory.lastGame = game.playerScore > game.guestScore ? "Kavya" : "guest"
    }
    progress[id] = memory
    let result: String
    switch memory.lastGame {
    case "Kavya": result = " Kavya wins \(game.playerScore)–\(game.guestScore)."
    case "guest": result = " \(id.rawValue) wins \(game.guestScore)–\(game.playerScore)."
    default: result = " It’s a draw at \(game.playerScore) each."
    }
    return result + " Put the board away when you’re ready."
  }
}

extension QuarterSession {
  func bungalowCoupleChoices() -> [BungalowEveningChoice] {
    guard let index = focusedBungalowNeighbor else { return [] }
    let person = bungalowNeighbors.people[index]
    return bungalowCouple.choices(guest: index, person: person,
      relationship: bungalowNeighbors.history[person.id].relationship, neighbors: bungalowNeighbors)
  }

  @discardableResult mutating func performBungalowCouple(_ id: String, text: String?) -> Bool {
    guard let index = focusedBungalowNeighbor,
          bungalowCoupleChoices().contains(where: { $0.id == id }) else { return false }
    let person = bungalowNeighbors.people[index]
    var memory = bungalowCouple.progress[person.id]
    var reply: String
    switch id {
    case "couple.howareyou":
      bungalowCouple.beginCare(for: index)
      switch person.id {
      case .idris: reply = "Long day at the harbour. I’d enjoy a quiet visit."
      case .elena: reply = "I was working on a colour study. It’s nice to step away for a little while."
      case .mahesh: reply = "My hands are tired from the stonework. Thank you for asking."
      }
    case "couple.group.plan":
      bungalowCouple.groupPlanGuest = index
      reply = "That sounds nice. Who shall we invite?"
    case "couple.group.cancel":
      bungalowCouple.groupPlanGuest = nil
      reply = "That’s fine. We can have a quiet visit."
    case "couple.group.invite.0", "couple.group.invite.1", "couple.group.invite.2":
      guard let digit = id.last, let guest = digit.wholeNumberValue,
            let line = bungalowNeighbors.inviteForGathering(host: index, guest: guest,
                                                           player: scene.player.position) else {
        reportBungalowEvening("That neighbor is unavailable for a visit right now.")
        return false
      }
      bungalowCouple.groupPlanGuest = nil
      reportBungalowEvening(line)
      return true
    case "couple.group.talk":
      guard let guest = bungalowNeighbors.groupGuestID,
            bungalowNeighbors.people[guest].visit == .visiting else { return false }
      let name = bungalowNeighbors.people[guest].name
      reply = "I’m glad \(name) could join us. How has your day been?\n\(name): It’s good to see you both. The rain made my walk interesting."
    case "couple.group.end":
      bungalowNeighbors.endGathering()
      reply = "Thanks for having us."
    case "couple.kitchen.start":
      guard bungalowActivities.cooking == .ready, visitTea.stage == .idle,
            bungalowNeighbors.startSharedKitchen(index, player: scene.player.position) else {
        reportBungalowEvening("Finish the current kitchen activity before inviting someone to cook.")
        return false
      }
      bungalowCouple.kitchenGuest = index
      bungalowCouple.kitchenObservedHeating = false
      reply = "I’ll meet you at the kitchen counter. Please leave room for me to pass."
    case "couple.kitchen.finish":
      bungalowNeighbors.finishSharedKitchen(index)
      bungalowCouple.kitchenGuest = nil
      bungalowCouple.kitchenObservedHeating = false
      reply = "I’ll head back to the hall."
    case "couple.care.listen":
      bungalowCouple.clearCare()
      memory.callback = .listened
      bungalowCouple.progress[person.id] = memory
      reply = "Thank you for listening. I feel better having said it."
    case "couple.care.quiet":
      bungalowCouple.clearCare()
      memory.callback = .quiet
      bungalowCouple.progress[person.id] = memory
      reply = "That sounds good. I’d enjoy a little quiet with you."
    case "couple.care.tea":
      bungalowCouple.clearCare()
      guard case .offer(let guest) = visitTeaCommand, guest == index,
            performVisitTeaInteraction() else {
        reportBungalowEvening("Finish the current activity before offering tea.")
        return false
      }
      return true
    case "couple.care.interrupt":
      bungalowCouple.clearCare()
      memory.interrupted = true
      bungalowCouple.progress[person.id] = memory
      reply = "I wasn’t finished. Could you give me a moment?"
    case "couple.apologize":
      memory.interrupted = false
      memory.callback = .apologized
      bungalowCouple.progress[person.id] = memory
      reply = "Thank you. I’d like to finish telling you about it."
    case "couple.lamp.plan":
      bungalowCouple.beginLampDecision(for: index)
      reply = "A reading light by the sofa would be nice. Which end would you prefer?"
    case "couple.lamp.window", "couple.lamp.door":
      bungalowCouple.clearLampDecision()
      bungalowCouple.progress.readingLamp = id.hasSuffix("window") ? .nearWindow : .nearDoor
      reply = "That should make reading here more comfortable."
    case "couple.lamp.cancel":
      bungalowCouple.clearLampDecision()
      reply = "We can leave it for now."
    case "couple.key.knock", "couple.key.enter":
      if person.id == .mahesh {
        reply = "Thank you for offering. I’m more comfortable knocking when I visit."
      } else {
        memory.spareKey = id.hasSuffix("knock") ? .knockFirst : .letIn
        bungalowCouple.progress[person.id] = memory
        reply = memory.spareKey == .knockFirst
          ? "Thank you. I’ll knock first when you invite me."
          : "Thank you. I’ll use it when you invite me."
      }
    case "couple.key.return":
      memory.spareKey = nil
      bungalowCouple.progress[person.id] = memory
      reply = "Of course. I’ll give it back."
    case "couple.book":
      if memory.bookLent {
        memory.bookLent = false
        reply = "I brought it back. I marked the page I wanted to talk about."
      } else {
        memory.bookLent = true
        reply = "Thank you. I’ll bring it back when I’ve finished reading."
      }
      bungalowCouple.progress[person.id] = memory
    case "couple.phrase":
      guard let text, BungalowCoupleEvening.validPhrase(text) else {
        reportBungalowEvening("Enter a phrase of up to 48 characters.")
        return false
      }
      let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
      memory.phrase = phrase
      bungalowCouple.progress[person.id] = memory
      reply = "“\(phrase)” — let me try that again. Did I get it right?"
    case "couple.phrase.recall":
      guard let phrase = memory.phrase else { return false }
      reply = "“\(phrase).” I remembered."
    case "couple.carrom.plan":
      bungalowCouple.beginRules(for: index)
      let previous = memory.carromRule.map { " Last time we played \($0.label.lowercased())." } ?? ""
      reply = "I’d like a game. What rule shall we use?\(previous)"
    case "couple.carrom.cancel":
      bungalowCouple.clearPending()
      reply = "Another time sounds good."
    case "couple.carrom.rule.standard", "couple.carrom.rule.extra":
      guard bungalowNeighbors.holdForSharedActivity(index, player: scene.player.position) else { return false }
      let rule: BungalowCoupleEvening.Rule = id.hasSuffix("standard") ? .standard : .extraTurn
      memory.carromRule = rule
      bungalowCouple.progress[person.id] = memory
      bungalowCouple.startGame(index: index, rule: rule)
      reply = "Agreed. \(rule.label). You take the first shot."
    case "couple.carrom.pause":
      bungalowCouple.pauseGame(true)
      reply = "We can take a break."
    case "couple.carrom.resume":
      bungalowCouple.pauseGame(false)
      reply = "Ready when you are."
    case "couple.carrom.stop":
      bungalowCouple.stopGame()
      bungalowNeighbors.releaseSharedActivity(index)
      reply = "Thanks for the game."
    case "couple.carrom.shot.0", "couple.carrom.shot.1", "couple.carrom.shot.2":
      guard let digit = id.last, let lane = digit.wholeNumberValue,
            let result = bungalowCouple.shoot(lane: lane, guestID: person.id) else { return false }
      reportBungalowEvening(result)
      return true
    default: return false
    }
    reportBungalowEvening(person.name + ": " + reply)
    return true
  }

  mutating func advanceBungalowCouple(_ dt: Float) {
    guard dt.isFinite, dt > 0 else { return }
    bungalowCouple.clearPendingIfGuestLeft(bungalowNeighbors)
    if let guest = bungalowCouple.kitchenGuest {
      if bungalowNeighbors.kitchenRoute?.guest != guest {
        bungalowCouple.kitchenGuest = nil
        bungalowCouple.kitchenObservedHeating = false
      } else if bungalowNeighbors.kitchenRoute?.phase == .atCounter {
        if bungalowActivities.cooking == .heating && activeHomeAction == .cookFood {
          bungalowCouple.kitchenObservedHeating = true
        }
        if bungalowActivities.cooking == .cooked && bungalowCouple.kitchenObservedHeating {
          let id = bungalowNeighbors.people[guest].id
          var memory = bungalowCouple.progress[id]
          memory.sharedMeal = true
          memory.callback = .meal
          bungalowCouple.progress[id] = memory
          bungalowCouple.kitchenObservedHeating = false
          reportBungalowEvening(id.rawValue + ": That looks ready. I enjoyed keeping you company.")
        }
      }
    }
    guard let game = bungalowCouple.game else { return }
    guard bungalowNeighbors.people.indices.contains(game.guest),
          bungalowNeighbors.people[game.guest].visit == .visiting else {
      bungalowNeighbors.releaseSharedActivity(game.guest)
      bungalowCouple.stopGame()
      return
    }
    if simd_distance(scene.player.position, bungalowNeighbors.people[game.guest].position) > 2.5 {
      bungalowNeighbors.releaseSharedActivity(game.guest)
      bungalowCouple.stopGame()
      reportBungalowEvening("Carrom put away.")
    }
  }
}

/// Bounded board and coins, positioned in the front hall where the guest waits.
/// Each coin is a separate static mesh so only the remaining pieces are drawn.
enum BungalowCoupleVisual: Int, CaseIterable {
  case board, leftNear, leftFar, centerNear, centerFar, rightNear, rightFar, lampNearDoor, lampNearWindow

  func isVisible(in evening: BungalowCoupleEvening) -> Bool {
    if self == .lampNearDoor { return evening.progress.readingLamp == .nearDoor }
    if self == .lampNearWindow { return evening.progress.readingLamp == .nearWindow }
    guard let game = evening.game else { return false }
    guard self != .board else { return true }
    let coin = rawValue - 1
    let lane = coin / 2
    let position = coin % 2
    return game.remaining.indices.contains(lane) && game.remaining[lane] > position
  }

  func mesh() -> QuarterStreetscape {
    var scene = QuarterStreetscape()
    let x: Float = 49.50
    let z: Float = -5.25
    if self == .lampNearDoor || self == .lampNearWindow {
      let lampZ: Float = self == .lampNearDoor ? -3.16 : -7.02
      scene.bungalowRoundedBox([43.06, 0.095, lampZ], [0.24, 0.05, 0.24],
                               radius: 0.05, finish: .metal, color: [0.24, 0.19, 0.14])
      scene.box([43.06, 0.77, lampZ], [0.025, 1.32, 0.025], .metal, [0.35, 0.27, 0.17])
      scene.bungalowRoundedBox([43.06, 1.40, lampZ], [0.22, 0.20, 0.22],
                               radius: 0.04, finish: .bungalowLamp, color: [0.93, 0.81, 0.58])
    } else if self == .board {
      scene.box([x, 0.105, z], [0.74, 0.055, 0.74], .wood, [0.32, 0.20, 0.10])
      scene.box([x, 0.136, z], [0.66, 0.009, 0.66], .painted, [0.78, 0.68, 0.48])
      for dx: Float in [-0.29, 0.29] {
        for dz: Float in [-0.29, 0.29] {
          scene.box([x + dx, 0.143, z + dz], [0.055, 0.008, 0.055], .painted, [0.08, 0.07, 0.06])
        }
      }
    } else {
      let coin = rawValue - 1
      let lane = coin / 2
      let position = coin % 2
      let offsetX = Float(lane - 1) * 0.16
      let offsetZ: Float = position == 0 ? -0.08 : 0.08
      let color: V3 = position == 0 ? [0.16, 0.13, 0.11] : [0.92, 0.87, 0.73]
      scene.bungalowRoundedBox([x + offsetX, 0.151, z + offsetZ], [0.074, 0.014, 0.074],
                               radius: 0.022, finish: .painted, color: color)
    }
    return scene
  }
}
