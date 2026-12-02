import Foundation

enum BungalowNeighborID: String, Codable, CaseIterable {
  case idris = "Idris", elena = "Elena", mahesh = "Mahesh"

  var visitRequest: String {
    switch self {
    case .idris: "I’m about to head back. Could I stop in for a minute?"
    case .elena: "I’ve got time before I head back to work. Could I drop by?"
    case .mahesh: "Would you mind a little company? I only have a few minutes."
    }
  }

  var opening: String {
    switch self {
    case .idris: "I wanted to see how your path holds up after a shower. Mind if I look on my way out?"
    case .elena: "I’ve been trying to match the colour of your garden after rain. May I see it from here?"
    case .mahesh: "I have a little time before I head home. It’s good to get out of the rain for a minute."
    }
  }

  var outfitReply: String {
    switch self {
    case .idris: "Thanks. I wear this so often I forget anyone might notice."
    case .elena: "Thank you. I kept changing my mind about what to wear today."
    case .mahesh: "Thank you. I chose it for the walk. The compliment was unexpected."
    }
  }

  var outfit: BungalowSocialHistory.Outfit {
    switch self {
    case .idris: .idrisWalkingClothes
    case .elena: .elenaWalkingClothes
    case .mahesh: .maheshWalkingClothes
    }
  }

  func outfitRecall(from occasion: BungalowSocialHistory.Occasion) -> String {
    let meeting = occasion == .atHome ? "during my last visit" : "when we spoke outside"
    switch self {
    case .idris: return "You said you liked this outfit \(meeting). It made me smile on the way home."
    case .elena: return "I remember you noticed this outfit \(meeting). That stayed with me."
    case .mahesh: return "You complimented this outfit \(meeting). I meant to thank you again."
    }
  }
}

struct BungalowSocialHistory: Codable, Equatable {
  enum Relationship: String, Codable {
    case neighbor = "Neighbor", friend = "Friend", dating = "Dating"
    case partner = "Partner", exPartner = "Ex-partner"

    var romantic: Bool { self == .dating || self == .partner }
  }

  enum Outfit: String, Codable {
    case idrisWalkingClothes, elenaWalkingClothes, maheshWalkingClothes, elenaGreenDress

    func belongs(to person: BungalowNeighborID) -> Bool {
      self == person.outfit || (self == .elenaGreenDress && person == .elena)
    }
  }

  enum Occasion: String, Codable { case outside, atHome }

  struct OutfitMemory: Codable, Equatable {
    let outfit: Outfit
    let occasion: Occasion
    var recalled = false
  }

  struct Record: Codable, Equatable {
    var relationship: Relationship = .neighbor
    var formerRelationship: Relationship?
    var takingSpace = false
    var exclusive = false
    var outfitMemory: OutfitMemory?
    var dressMemory: OutfitMemory?
  }

  private var records: [BungalowNeighborID: Record] = [:]

  subscript(_ id: BungalowNeighborID) -> Record { records[id, default: Record()] }

  var isValid: Bool {
    for (id, record) in records {
      if let memory = record.outfitMemory, memory.outfit != id.outfit { return false }
      if let memory = record.dressMemory, id != .elena || memory.outfit != .elenaGreenDress { return false }
      if let former = record.formerRelationship, !former.romantic { return false }
      if record.exclusive && record.relationship != .partner { return false }
      if record.takingSpace && !record.relationship.romantic { return false }
    }
    return !records.values.contains(where: \.exclusive)
      || records.values.filter { $0.relationship.romantic }.count == 1
  }

  enum Choice: String, CaseIterable {
    case compliment = "I like your outfit."
    case beFriends = "I’d like us to be friends."
    case date = "Would you like to go on a date?"
    case reconnect = "Would you like to try dating again?"
    case commit = "Would you like to be partners?"
    case beExclusive = "Would you like to be exclusive?"
    case endExclusivity = "I want to end our exclusive agreement."
    case takeSpace = "I need some space."
    case resume = "I’d like us to start seeing each other again."
    case breakUp = "I want to end our relationship."
  }

  func choices(for id: BungalowNeighborID, visiting: Bool) -> [Choice] {
    let record = self[id]
    if record.takingSpace { return [.resume, .breakUp] }
    var options: [Choice] = [.compliment]
    if visiting {
      switch record.relationship {
      case .neighbor: options.append(.beFriends)
      case .friend: options.append(record.formerRelationship == nil ? .date : .reconnect)
      case .dating: options.append(.commit)
      case .partner: options.append(record.exclusive ? .endExclusivity : .beExclusive)
      case .exPartner: options += [.beFriends, .reconnect]
      }
    }
    if record.relationship.romantic { options += [.takeSpace, .breakUp] }
    return options
  }

  func agreementConflict(for choice: Choice, with id: BungalowNeighborID) -> String? {
    switch choice {
    case .date, .reconnect:
      return records.contains { $0.key != id && $0.value.exclusive }
        ? "You have an exclusive agreement. Talk to your partner before starting another relationship." : nil
    case .beExclusive:
      return records.contains { $0.key != id && $0.value.relationship.romantic }
        ? "You’re seeing someone else. Resolve that relationship before making an exclusive agreement." : nil
    default: return nil
    }
  }

  mutating func respond(to choice: Choice, from id: BungalowNeighborID, visiting: Bool, wearing outfit: Outfit? = nil) -> String {
    guard choices(for: id, visiting: visiting).contains(choice),
          agreementConflict(for: choice, with: id) == nil else {
      return "We can talk about that another time."
    }
    var record = self[id]
    let reply: String
    switch choice {
    case .compliment:
      let selected = outfit ?? id.outfit
      guard selected.belongs(to: id) else { return "Which outfit did you mean?" }
      let memory = OutfitMemory(outfit: selected, occasion: visiting ? .atHome : .outside)
      if selected == .elenaGreenDress {
        if record.dressMemory == nil { record.dressMemory = memory }
        reply = "Thanks. I picked this green dress because it reminded me of the garden after rain."
      } else {
        if record.outfitMemory == nil { record.outfitMemory = memory }
        reply = id.outfitReply
      }
    case .beFriends:
      record.relationship = .friend
      reply = record.formerRelationship == nil
        ? "I’d like that. It’s good to have someone nearby I can drop in on."
        : "I’d like to keep seeing you as a friend. It might take a little getting used to."
    case .date, .reconnect:
      guard id != .mahesh else { return "I enjoy our visits. Friendship is what feels right for me." }
      record.relationship = .dating
      reply = id == .elena ? "Yes. Could we keep it low-key and see how it feels?" : "Yes. I was hoping we’d have more time together."
    case .commit:
      record.relationship = .partner
      reply = "I’d like to be your partner. We can talk about what we each want as we go."
    case .beExclusive:
      record.exclusive = true
      reply = "Yes, I’d like us to see each other exclusively."
    case .endExclusivity:
      record.exclusive = false
      reply = "I hear you. I’ll think about what that means for us."
    case .takeSpace:
      record.takingSpace = true
      reply = "I hear you. I’ll give you space."
    case .resume:
      record.takingSpace = false
      reply = "I’m glad you brought it up. I’d like to start with a quiet visit."
    case .breakUp:
      record.formerRelationship = record.relationship
      record.relationship = .exPartner
      record.takingSpace = false
      record.exclusive = false
      reply = "I hear you. I’ll take some time to think about what this means for me."
    }
    records[id] = record
    return reply
  }

  mutating func recallOutfit(for id: BungalowNeighborID, wearing outfit: Outfit? = nil) -> Occasion? {
    let selected = outfit ?? id.outfit
    var record = self[id]
    let dress = selected == .elenaGreenDress
    guard var memory = dress ? record.dressMemory : record.outfitMemory,
          memory.outfit == selected, !memory.recalled else { return nil }
    memory.recalled = true
    if dress { record.dressMemory = memory } else { record.outfitMemory = memory }
    records[id] = record
    return memory.occasion
  }

  /// Offline free text supports a small set of outfit compliments. Relationship
  /// changes always go through the explicitly selected conversation choice.
  static func typedChoice(for text: String, outfit: Outfit? = nil) -> Choice? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let words = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    switch words {
    case "i like your outfit", "i love your outfit", "i like this outfit", "i like that outfit on you",
      "that outfit looks nice on you", "i like what you're wearing", "i like what you’re wearing":
      return .compliment
    case "i like that green dress on you", "i like your green dress", "i like this green dress",
         "i like this dress", "i like that dress on you", "that green dress looks lovely on you":
      return outfit == .elenaGreenDress ? .compliment : nil
    default: return nil
    }
  }
}
