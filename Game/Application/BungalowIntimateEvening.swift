import Foundation
import MonsoonWorld

/// These are narrated story moments. The existing pedestrian meshes have only
/// idle and walking poses; no paired contact motion is implied by this state.
struct BungalowIntimateEvening: Equatable {
  enum Moment: String, CaseIterable {
    case hand, hug, sofa, lapKiss, danceLift, stay, reunionKiss, lapRest
    case fastening, hair, shoulder, swing, goodnight, attraction, comfort, love

    var title: String {
      switch self {
      case .hand: "Offer your hand"
      case .hug: "Ask for a hug"
      case .sofa: "Invite them to sit close"
      case .lapKiss: "Ask to sit together and kiss"
      case .danceLift: "Invite a dance and ask about a lift"
      case .stay: "Ask them to stay the night"
      case .reunionKiss: "Ask about a kiss after time apart"
      case .lapRest: "Ask to rest your head in their lap"
      case .fastening: "Offer help with a necklace or cuff"
      case .hair: "Offer to help dry their hair"
      case .shoulder: "Offer a shoulder rub"
      case .swing: "Invite them to the veranda swing"
      case .goodnight: "Suggest a goodnight ritual"
      case .attraction: "Say what you find attractive"
      case .comfort: "Ask them to stay close after a hard conversation"
      case .love: "Say “I love you”"
      }
    }

    var request: String {
      switch self {
      case .hand: "Kavya: Would you like to hold hands?"
      case .hug: "Kavya: Can I give you a hug?"
      case .sofa: "Kavya: Would you like to sit close with me?"
      case .lapKiss: "Kavya: Would sitting on your lap and sharing a kiss feel right?"
      case .danceLift: "Kavya: Want to dance? We can talk about a lift after."
      case .stay: "Kavya: Would you like to stay tonight?"
      case .reunionKiss: "Kavya: I’ve missed you. Would a kiss feel right?"
      case .lapRest: "Kavya: Could I rest my head in your lap?"
      case .fastening: "Kavya: Would you like help fastening that?"
      case .hair: "Kavya: Would you like a hand drying your hair?"
      case .shoulder: "Kavya: Would a shoulder rub feel good?"
      case .swing: "Kavya: Would you sit on the veranda swing with me?"
      case .goodnight: "Kavya: Would you like a little goodnight ritual?"
      case .attraction: "Kavya: There’s something I find attractive about you."
      case .comfort: "Kavya: We can finish talking later. Would you stay close for now?"
      case .love: "Kavya: I love you."
      }
    }

    /// Narration is intentionally identified as text. No contact animation exists.
    var story: String {
      switch self {
      case .hand: "Story scene · They hold hands for a moment."
      case .hug: "Story scene · They share a hug and make room to let go."
      case .sofa: "Story scene · They sit close, sharing a quiet moment."
      case .lapKiss: "Story scene · They sit together and share a kiss."
      case .danceLift: "Story scene · They dance together. A lift would need a separate invitation."
      case .stay: "Story scene · They make plans for the night."
      case .reunionKiss: "Story scene · They share a kiss after their time apart."
      case .lapRest: "Story scene · Kavya rests her head in their lap."
      case .fastening: "Story scene · Kavya helps fasten the accessory."
      case .hair: "Story scene · Kavya helps dry their hair."
      case .shoulder: "Story scene · Kavya gives a gentle shoulder rub."
      case .swing: "Story scene · They sit together on the veranda swing."
      case .goodnight: "Story scene · They share a gentle goodnight gesture."
      case .attraction: "They share what they notice about each other."
      case .comfort: "Story scene · They stay close while the conversation remains open."
      case .love: "They share how they feel."
      }
    }

    var romantic: Bool {
      switch self {
      case .hand, .sofa, .lapKiss, .danceLift, .reunionKiss, .lapRest, .swing, .goodnight, .attraction, .love:
        true
      case .hug, .stay, .fastening, .hair, .shoulder, .comfort:
        false
      }
    }
  }

  struct Progress: Codable, Equatable {
    struct Person: Codable, Equatable {
      var goodnights = 0
      var nightsTogether = 0
      var sharedFeelings = false
    }

    private(set) var people: [BungalowNeighborID: Person] = [:]

    init() {}

    subscript(_ id: BungalowNeighborID) -> Person { people[id, default: Person()] }

    var isValid: Bool {
      people.values.allSatisfy { (0...3).contains($0.goodnights) && (0...255).contains($0.nightsTogether) }
    }

    mutating func complete(_ moment: Moment, with id: BungalowNeighborID) {
      var person = self[id]
      switch moment {
      case .goodnight: person.goodnights = min(3, person.goodnights + 1)
      case .stay: person.nightsTogether = min(255, person.nightsTogether + 1)
      case .love: person.sharedFeelings = true
      default: break
      }
      people[id] = person
    }
  }

  struct Scene: Equatable {
    enum Phase: Equatable { case choice, story }
    let person: BungalowNeighborID
    let index: Int
    let moment: Moment
    var phase: Phase
    var elapsed: Float = 0
    var liftFinished = false
    var offerBedroomAfterStory = false
    var caption: String
  }

  var progress = Progress()
  var scene: Scene?

  func availableMoments(person: BungalowNeighborID, record: BungalowSocialHistory.Record) -> [Moment] {
    guard !record.takingSpace else { return [] }
    return Moment.allCases.filter { moment in
      if moment == .reunionKiss {
        return record.relationship.romantic && record.formerRelationship != nil
      }
      return !moment.romantic || record.relationship.romantic
    }
  }

  func response(to moment: Moment, from id: BungalowNeighborID,
                record: BungalowSocialHistory.Record) -> String {
    if moment == .love, record.relationship == .dating {
      return id.rawValue + ": I care about you. I’m getting there, and I want to be honest."
    }
    if moment == .lapKiss && id == .elena && record.relationship == .dating {
      return "Elena: I’d like to take that slowly. Could we sit beside each other instead?"
    }
    if moment == .shoulder && id == .mahesh {
      return "Mahesh: Thank you, but I’d rather sit and talk for a while."
    }
    if moment == .stay, !record.relationship.romantic {
      return id.rawValue + ": I’d like to stay as a friend. Is the spare room available?"
    }
    switch moment {
    case .danceLift:
      return id.rawValue + ": I’d like to dance. Let’s decide about the lift when we get there."
    case .stay:
      return id.rawValue + ": I’d like to stay. What would feel comfortable tonight?"
    case .hug:
      return id.rawValue + ": Yes. I’d like a hug."
    case .comfort:
      return id.rawValue + ": Yes. We can take our time with the rest."
    case .attraction:
      return id.rawValue + ": I’m glad you told me."
    case .love:
      return id.rawValue + ": I love you too."
    default:
      return id.rawValue + (id == .elena ? ": Yes, that sounds lovely." : ": Yes, I’d like that.")
    }
  }
}

extension QuarterSession {
  func bungalowIntimateChoices() -> [BungalowEveningChoice] {
    if let scene = bungalowIntimate.scene {
      switch scene.phase {
      case .choice:
        if scene.moment == .danceLift {
          if scene.liftFinished {
            return [
              BungalowEveningChoice(id: "intimate.bedroom", title: "Ask about going to the bedroom"),
              BungalowEveningChoice(id: "intimate.done", title: "Finish dancing"),
              BungalowEveningChoice(id: "intimate.stop", title: "Pull back")
            ]
          }
          return [
            BungalowEveningChoice(id: "intimate.lift", title: "Ask about a playful lift"),
            BungalowEveningChoice(id: "intimate.dance", title: "Keep dancing"),
            BungalowEveningChoice(id: "intimate.stop", title: "Pull back")
          ]
        }
        if scene.moment == .stay {
          let relationship = bungalowNeighbors.history[scene.person].relationship
          var choices = [BungalowEveningChoice(id: "intimate.spare", title: "Offer the spare room")]
          if relationship.romantic {
            choices.append(BungalowEveningChoice(id: "intimate.share", title: "Invite them to share the bed"))
          }
          choices.append(BungalowEveningChoice(id: "intimate.home", title: "Say goodnight at the door"))
          return choices
        }
        return []
      case .story:
        return [
          BungalowEveningChoice(id: "intimate.stop", title: "Pull back"),
          BungalowEveningChoice(id: "intimate.skip", title: "Skip story scene")
        ]
      }
    }
    guard let index = focusedBungalowNeighbor else { return [] }
    let person = bungalowNeighbors.people[index]
    guard person.visit == .visiting else { return [] }
    return bungalowIntimate.availableMoments(person: person.id, record: bungalowNeighbors.history[person.id])
      .map { moment in
        BungalowEveningChoice(id: "intimate." + moment.rawValue,
          title: (moment == .attraction || moment == .love ? "Say · " : "Story scene · ") + moment.title,
          textPrompt: moment == .attraction ? "What do you find attractive?" : nil)
      }
  }

  @discardableResult mutating func performBungalowIntimate(_ id: String, text: String?) -> Bool {
    guard id.hasPrefix("intimate.") else { return false }
    let action = String(id.dropFirst("intimate.".count))
    if action == "stop" { return pullBackBungalowIntimate() }
    if action == "skip" { return skipBungalowIntimate() }
    if let scene = bungalowIntimate.scene, scene.phase == .choice, scene.moment == .danceLift {
      if action == "done", scene.liftFinished {
        finishBungalowIntimate(scene)
        return true
      }
      if action == "bedroom", scene.liftFinished {
        bungalowIntimate.scene?.phase = .story
        bungalowIntimate.scene?.elapsed = 0
        bungalowIntimate.scene?.caption = "Kavya: Would you like to go to the bedroom together?\n"
          + scene.person.rawValue + ": Yes. Let’s take it slowly.\n"
          + "Story scene · They go to the bedroom together."
        reportBungalowEvening(bungalowIntimate.scene!.caption)
        return true
      }
      guard !scene.liftFinished, action == "lift" || action == "dance" else { return false }
      bungalowIntimate.scene?.phase = .story
      bungalowIntimate.scene?.elapsed = 0
      if action == "lift" {
        bungalowIntimate.scene?.offerBedroomAfterStory = true
        bungalowIntimate.scene?.caption = "Kavya: Would you like me to lift you?\n"
          + scene.person.rawValue + ": Yes. Put me down whenever I ask.\n"
          + "Story scene · They share a playful lift."
      } else {
        bungalowIntimate.scene?.caption = "Story scene · They keep dancing together."
      }
      reportBungalowEvening(bungalowIntimate.scene!.caption)
      return true
    }
    if let scene = bungalowIntimate.scene, scene.phase == .choice, scene.moment == .stay {
      let record = bungalowNeighbors.history[scene.person]
      guard ["spare", "share", "home"].contains(action),
            action != "share" || record.relationship.romantic else { return false }
      if action == "home" {
        bungalowNeighbors.releaseIntimacyGuest(scene.index)
        bungalowIntimate.scene = nil
        reportBungalowEvening(scene.person.rawValue + ": Goodnight. I’m glad we talked.")
        return true
      }
      bungalowIntimate.scene?.phase = .story
      bungalowIntimate.scene?.caption = action == "share"
        ? "Story scene · They agree to share the bed tonight."
        : "Story scene · They agree the guest will use the spare room."
      reportBungalowEvening(bungalowIntimate.scene!.caption)
      return true
    }
    guard bungalowIntimate.scene == nil, let moment = BungalowIntimateEvening.Moment(rawValue: action),
          let index = focusedBungalowNeighbor, bungalowNeighbors.people[index].visit == .visiting else { return false }
    let person = bungalowNeighbors.people[index].id
    let record = bungalowNeighbors.history[person]
    guard bungalowIntimate.availableMoments(person: person, record: record).contains(moment) else { return false }
    if moment == .attraction {
      guard let text, text.utf8.count <= 512, text.count <= 180,
            text.rangeOfCharacter(from: .controlCharacters) == nil,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
      reportBungalowEvening("Kavya: " + text + "\n" + bungalowIntimate.response(to: moment, from: person, record: record))
      return true
    }
    if (moment == .lapKiss && person == .elena && record.relationship == .dating)
        || (moment == .shoulder && person == .mahesh) {
      reportBungalowEvening(moment.request + "\n" + bungalowIntimate.response(to: moment, from: person, record: record))
      return true
    }
    if moment == .love {
      let reply = bungalowIntimate.response(to: moment, from: person, record: record)
      if record.relationship == .partner { bungalowIntimate.progress.complete(.love, with: person) }
      reportBungalowEvening(moment.request + "\n" + reply)
      return true
    }
    guard bungalowNeighbors.holdForIntimacy(index) else {
      reportBungalowEvening("Finish the current visit activity before starting a story scene.")
      return true
    }
    let reply: String
    if moment == .goodnight && bungalowIntimate.progress[person].goodnights > 0 {
      reply = person.rawValue + ": I’d like that. Shall we do it the way we did last time?"
    } else {
      reply = bungalowIntimate.response(to: moment, from: person, record: record)
    }
    let phase: BungalowIntimateEvening.Scene.Phase = (moment == .stay || moment == .danceLift) ? .choice : .story
    let caption = moment.request + "\n" + reply + (phase == .story ? "\n" + moment.story : "")
    bungalowIntimate.scene = .init(person: person, index: index, moment: moment, phase: phase, caption: caption)
    reportBungalowEvening(caption)
    return true
  }

  @discardableResult mutating func pullBackBungalowIntimate() -> Bool {
    guard let scene = bungalowIntimate.scene else { return false }
    bungalowNeighbors.releaseIntimacyGuest(scene.index)
    bungalowIntimate.scene = nil
    reportBungalowEvening(scene.person.rawValue + ": Of course. We can pause here.")
    return true
  }

  @discardableResult mutating func skipBungalowIntimate() -> Bool {
    guard let scene = bungalowIntimate.scene, scene.phase == .story else { return false }
    finishBungalowIntimate(scene)
    return true
  }

  mutating func advanceBungalowIntimate(_ dt: Float) {
    guard dt.isFinite, dt > 0, dt <= 0.1, var scene = bungalowIntimate.scene else { return }
    guard bungalowNeighbors.people.indices.contains(scene.index),
          bungalowNeighbors.people[scene.index].id == scene.person,
          bungalowNeighbors.people[scene.index].visit == .visiting else {
      bungalowIntimate.scene = nil
      return
    }
    guard scene.phase == .story else { return }
    scene.elapsed += dt
    if scene.elapsed >= 8 {
      finishBungalowIntimate(scene)
    } else {
      bungalowIntimate.scene = scene
    }
  }

  private mutating func finishBungalowIntimate(_ scene: BungalowIntimateEvening.Scene) {
    if scene.offerBedroomAfterStory {
      var next = scene
      next.phase = .choice
      next.liftFinished = true
      next.offerBedroomAfterStory = false
      next.elapsed = 0
      next.caption = scene.person.rawValue + ": Thank you. I’m ready to be put down."
      bungalowIntimate.scene = next
      reportBungalowEvening(next.caption)
      return
    }
    bungalowIntimate.progress.complete(scene.moment, with: scene.person)
    if scene.moment == .stay {
      // The narrated overnight transition ends at 08:00 in the next day cycle.
      daylightSeconds = 690
    }
    bungalowNeighbors.releaseIntimacyGuest(scene.index)
    bungalowIntimate.scene = nil
    let line: String
    switch scene.moment {
    case .stay: line = "Morning · " + scene.person.rawValue + ": Would you like to make tea together?"
    case .goodnight: line = scene.person.rawValue + ": I like having a way to say goodnight that’s ours."
    default: line = scene.person.rawValue + ": I’m glad we shared that."
    }
    reportBungalowEvening(line)
  }
}
