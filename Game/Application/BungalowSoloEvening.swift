import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Persistent household choices are independent of transient, in-progress actions.
struct BungalowSoloEvening {
  static let cricketCommentary = [
    "Harbour eleven are 82 for 3 after twelve overs.",
    "A single to the off side. Eighty-three for three.",
    "A dot ball. The fielders move in closer.",
    "Two runs into the deep. Eighty-five for three.",
    "A boundary! The crowd is on its feet.",
    "One run to finish the over. Ninety for three."
  ]

  enum Audio: String, Codable {
    case off, record, cricket
  }

  enum Keepsake: String, Codable, CaseIterable {
    case ticket, letter, key
    var display: String { rawValue.capitalized }
  }

  enum RadioRoom: String, Codable, CaseIterable {
    case livingRoom, bedroom, veranda

    var position: SIMD3<Float> {
      switch self {
      case .livingRoom: [44.95,0.50,-4.62]
      case .bedroom: [45.675,0.61,7.35]
      case .veranda: [46.0,0.08,-9.20]
      }
    }
  }

  enum Plant: String, Codable, CaseIterable {
    case jasmine, mint, chilli
    var display: String { rawValue.capitalized }
  }

  struct Progress: Codable, Equatable {
    var journal = ""
    var messageDraft = ""
    var sentMessage = ""
    var sentTo: BungalowNeighborID?
    var awaitingReply = false
    var sketchSteps = 0
    var plant: Plant?
    var plantCare = 0
    var lampRepaired = false
    var harvested: Plant?
    var displayJasmine = false
    var foundKeepsake: Keepsake?
    var displayKeepsake: Keepsake?
    var radioRoom: RadioRoom = .livingRoom
    var audio: Audio = .off
    var volume = 2
    var cricketBall = 0

    var isValid: Bool {
      Self.validText(journal) && Self.validText(messageDraft) && Self.validText(sentMessage)
        && (!awaitingReply || (sentTo != nil && !sentMessage.isEmpty))
        && (0...3).contains(sketchSteps) && (0...3).contains(plantCare)
        && (plant != nil || plantCare == 0)
        && (0...3).contains(volume) && (0...5).contains(cricketBall)
    }

    static func validText(_ text: String) -> Bool {
      text.utf8.count <= 512 && text.count <= 180
        && text.rangeOfCharacter(from: .controlCharacters) == nil
    }
  }

  var progress = Progress()
  private(set) var boatSeconds: Float = 0
  private(set) var plantSeconds: Float = 0
  private(set) var carryingRadio = false
  private(set) var napSeconds: Float = 0
  private(set) var pendingRecipient: BungalowNeighborID?
  private(set) var pendingCall = false
  private var cricketSeconds: Float = 0
  static let plantGrowthDuration: Float = 15
  static let boatDuration: Float = 20

  mutating func launchBoat() { boatSeconds = Self.boatDuration }
  mutating func takeRadio() { carryingRadio = true }
  mutating func placeRadio(in room: RadioRoom) {
    progress.radioRoom = room
    carryingRadio = false
  }
  mutating func chooseRecipient(_ id: BungalowNeighborID, forCall: Bool) {
    pendingRecipient = id
    pendingCall = forCall
  }
  mutating func cancelContact() {
    pendingRecipient = nil
    pendingCall = false
  }
  mutating func beginNap() { napSeconds = 0.001 }
  mutating func finishNap() { napSeconds = 0 }
  mutating func advanceNap(_ dt: Float) { napSeconds += dt }

  func radioPosition(player: SIMD2<Float>, facing: Float) -> SIMD3<Float> {
    if carryingRadio {
      return [player.x + cos(facing) * 0.24, 1.10, player.y + sin(facing) * 0.24]
    }
    return progress.radioRoom.position
  }
  mutating func waterPlant() { plantSeconds = Self.plantGrowthDuration }
  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    boatSeconds = max(0, boatSeconds - dt)
    if progress.audio == .cricket && progress.cricketBall < 5 {
      cricketSeconds += dt
      if cricketSeconds >= 18 {
        cricketSeconds = 0
        progress.cricketBall += 1
      }
    }
    if plantSeconds > 0 {
      plantSeconds = max(0, plantSeconds - dt)
      if plantSeconds == 0, progress.plant != nil, progress.plantCare < 3 {
        progress.plantCare += 1
      }
    }
  }
}

/// Small original props in local coordinates, uploaded once and drawn as state
/// changes. Their positions stay inside existing furniture or outside walkways.
enum BungalowSoloProp: CaseIterable {
  case sketch, sketchFinished, journal, lampBroken, lampLit, turntable, radio
  case plantPot, plantSprout, plantMature, boat, jasmine
  case belongingsBox, ticket, letter, key

  func mesh() -> QuarterStreetscape {
    var result = QuarterStreetscape()
    switch self {
    case .sketch, .sketchFinished:
      result.box([0,0.008,0],[0.34,0.016,0.26],.painted,[0.83,0.81,0.73])
      let strokes: [(Float,Float,Float)] = self == .sketch
        ? [(-0.06,0.025,0.10),(0.04,-0.035,0.08)]
        : [(-0.06,0.025,0.10),(0.04,-0.035,0.08),(-0.01,0.06,0.15),(0.05,0.05,0.05)]
      for (x,z,length) in strokes {
        result.box([x,0.018,z],[length,0.002,0.006],.painted,[0.22,0.25,0.24])
      }
    case .journal:
      result.bungalowRoundedBox([0,0.015,0],[0.25,0.03,0.18],radius:0.005,
        finish:.wood,color:[0.32,0.20,0.15])
      result.box([0,0.033,0],[0.23,0.006,0.16],.painted,[0.81,0.77,0.67])
    case .turntable:
      result.box([0,0.025,0],[0.36,0.05,0.27],.wood,[0.28,0.19,0.13])
      for index in 0..<16 {
        let a = Float(index) * 2 * .pi / 16
        let b = Float(index + 1) * 2 * .pi / 16
        result.quad([0,0.052,0],[cos(a)*0.10,0.052,sin(a)*0.10],
                    [cos(b)*0.10,0.052,sin(b)*0.10],[0,0.052,0],
                    .painted,[0.07,0.07,0.07])
      }
      result.box([0.12,0.065,0.05],[0.012,0.012,0.16],.metal,[0.50,0.49,0.44])
    case .radio:
      result.bungalowRoundedBox([0,0.08,0],[0.26,0.16,0.10],radius:0.01,
        finish:.wood,color:[0.28,0.20,0.14])
      result.box([0,0.10,-0.052],[0.15,0.09,0.005],.painted,[0.62,0.60,0.48])
      result.box([0.09,0.08,-0.054],[0.025,0.025,0.008],.metal,[0.35,0.34,0.30])
    case .lampBroken, .lampLit:
      result.box([0,0.10,0],[0.16,0.20,0.12],.metal,[0.19,0.20,0.19])
      let glow: V3 = self == .lampLit ? [0.98,0.75,0.32] : [0.27,0.25,0.22]
      result.box([0,0.22,0],[0.12,0.10,0.09],self == .lampLit ? .bungalowLamp : .painted,glow)
    case .plantPot:
      result.box([0,0.10,0],[0.30,0.20,0.30],.bungalowCeramic,[0.46,0.27,0.16])
      result.box([0,0.205,0],[0.26,0.015,0.26],.painted,[0.16,0.10,0.05])
    case .plantSprout, .plantMature:
      let height: Float = self == .plantMature ? 0.31 : 0.13
      result.box([0,0.22+height/2,0],[0.02,height,0.02],.painted,[0.12,0.27,0.09])
      let side: Float = self == .plantMature ? 0.13 : 0.055
      result.quad([-side,0.25,0],[side,0.25,0],[side*0.6,0.22+height,0],
                  [-side*0.6,0.22+height,0],.gardenLeaf,[0.18,0.36,0.11])
      result.quad([0,0.25,-side],[0,0.25,side],[0,0.22+height,side*0.6],
                  [0,0.22+height,-side*0.6],.gardenLeaf,[0.20,0.41,0.13])
    case .belongingsBox:
      result.bungalowRoundedBox([0,0.07,0],[0.35,0.14,0.25],radius:0.012,
        finish:.wood,color:[0.35,0.21,0.12])
      result.box([0,0.145,0],[0.36,0.018,0.26],.wood,[0.43,0.28,0.17])
      result.box([0,0.08,-0.128],[0.035,0.05,0.008],.metal,[0.58,0.47,0.28])
    case .ticket:
      result.box([0,0.005,0],[0.21,0.01,0.10],.painted,[0.82,0.74,0.55])
      result.box([0,0.012,0],[0.15,0.002,0.008],.painted,[0.28,0.24,0.19])
    case .letter:
      result.box([0,0.005,0],[0.22,0.01,0.16],.painted,[0.84,0.81,0.69])
      for z: Float in [-0.04,-0.015,0.01,0.035] {
        result.box([0,0.012,z],[0.14,0.002,0.004],.painted,[0.25,0.26,0.26])
      }
    case .key:
      result.box([0,0.008,0],[0.16,0.012,0.018],.metal,[0.63,0.53,0.32])
      result.box([-0.06,0.009,0],[0.04,0.014,0.045],.metal,[0.63,0.53,0.32])
      result.box([0.06,0.009,0.015],[0.02,0.014,0.04],.metal,[0.63,0.53,0.32])
    case .jasmine:
      result.box([0,0.10,0],[0.012,0.20,0.012],.painted,[0.18,0.35,0.12])
      for x: Float in [-0.035,0,0.035] {
        result.bungalowRoundedBox([x,0.20,0],[0.045,0.045,0.045],radius:0.018,
          finish:.painted,color:[0.87,0.85,0.75])
      }
    case .boat:
      let color: V3 = [0.82,0.79,0.70]
      result.quad([-0.13,0,0],[0.13,0,0],[0.07,0.06,0],[0,0.11,0],.painted,color)
      result.quad([0.13,0,0],[-0.13,0,0],[-0.07,0.06,0],[0,0.11,0],.painted,color)
      result.box([0,0.012,0],[0.22,0.012,0.06],.painted,[0.68,0.67,0.61])
    }
    return result
  }

  static let turntablePosition = SIMD3<Float>(47.55,0.85,-1.18)
  static let radioPosition = SIMD3<Float>(44.95,0.50,-4.62)
  static let keepsakeBoxPosition = SIMD3<Float>(45.675,0.53,7.35)
  static let keepsakeDisplayPosition = SIMD3<Float>(44.76,0.493,-5.12)
  static let jasminePosition = SIMD3<Float>(45.02,0.65,-4.83)
  static let tablePosition = SIMD3<Float>(44.4,0.493,-4.72)
  static let journalPosition = SIMD3<Float>(45.02,0.493,-5.10)
  static let potPosition = SIMD3<Float>(47.55,0.038,-11.4)
  static let lampPosition = SIMD3<Float>(45.0,0.038,-9.55)
  static func boatPosition(seconds: Float) -> SIMD3<Float> {
    [48.5 + (BungalowSoloEvening.boatDuration - seconds) * 0.07, 0.10, -11.7]
  }
}

extension QuarterSession {
  /// A small set of contextual activities, with each choice validated again
  /// when selected so closing or moving past a menu cannot perform a stale act.
  func bungalowSoloChoices() -> [BungalowEveningChoice] {
    guard KavyaBungalow.isLayout(layout), physicsFailure == nil, visitShot == nil,
          !scene.driving, activeHomeAction == nil, jumpHeight == 0,
          crouch < 0.05, squat < 0.05, !input.crouch, !input.squat else { return [] }
    let player = scene.player.position
    let progress = bungalowSolo.progress
    var choices: [BungalowEveningChoice] = []
    let nearTable = simd_distance(player, SIMD2<Float>(44.7,-4.9)) < 2.0
    let nearGarden = simd_distance(player, SIMD2<Float>(47.55,-11.4)) < 2.0
    let nearLamp = simd_distance(player, SIMD2<Float>(45,-9.55)) < 2.0
    let nearBox = simd_distance(player, SIMD2<Float>(45.675,7.35)) < 1.9
    let radio = bungalowSolo.radioPosition(player:player, facing:facing)
    let nearRadio = simd_distance(player, SIMD2<Float>(radio.x,radio.z)) < 1.8
    if bungalowSolo.carryingRadio {
      for room in BungalowSoloEvening.RadioRoom.allCases {
        let position = room.position
        if simd_distance(player, SIMD2<Float>(position.x, position.z)) < 1.8 {
          choices.append(.init(id:"solo.radio.place." + room.rawValue, title:"Put the radio down"))
        }
      }
    } else if nearRadio {
      choices.append(.init(id:"solo.radio.take", title:"Pick up the radio"))
    }
    if nearBox {
      for item in BungalowSoloEvening.Keepsake.allCases {
        choices.append(.init(id:"solo.box." + item.rawValue, title:"Look at the old " + item.rawValue))
      }
      if homeActions.contains(where: { $0.id == .sleepBed && $0.enabled }) {
        choices.append(.init(id:"solo.nap", title:"Take a nap"))
      }
    }
    if simd_distance(player,HomeAction.shower.stance) < 1.8,
       homeActions.contains(where: { $0.id == .shower && $0.enabled }) {
      choices.append(.init(id:"solo.shower", title:"Take a shower"))
    }
    let privateRoom = !bungalowNeighbors.people.contains {
      $0.visit == .visiting && simd_distance($0.position, player) < 4
    }
    if nearTable && progress.audio != .record {
      choices.append(.init(id:"solo.audio.record", title:"Play a record"))
    }
    if nearRadio || bungalowSolo.carryingRadio {
      if progress.audio == .cricket {
        choices.append(.init(id:"solo.cricket.score", title:"Check the cricket score"))
      } else {
        choices.append(.init(id:"solo.audio.cricket", title:"Tune the radio to cricket"))
      }
    }
    if (progress.audio == .record && nearTable)
      || (progress.audio == .cricket && (nearRadio || bungalowSolo.carryingRadio)) {
      choices.append(.init(id:"solo.audio.off", title:progress.audio == .record ? "Turn off the record" : "Turn off the radio"))
      if progress.volume < 3 { choices.append(.init(id:"solo.volume.up", title:"Turn the volume up")) }
      if progress.volume > 0 { choices.append(.init(id:"solo.volume.down", title:"Turn the volume down")) }
    }
    if nearTable {
      if let keepsake = progress.foundKeepsake {
        choices.append(.init(id:"solo.keep.display", title:"Display the " + keepsake.rawValue))
      }
      if progress.displayKeepsake != nil {
        choices.append(.init(id:"solo.keep.putaway", title:"Put the keepsake away"))
      }
      if progress.harvested == .jasmine {
        choices.append(.init(id:"solo.jasmine", title:"Put jasmine in the vase"))
      }
      if progress.sketchSteps < 3 {
        choices.append(.init(id:"solo.sketch", title:progress.sketchSteps == 0 ? "Start a sketch" : "Continue the sketch"))
      } else {
        choices.append(.init(id:"solo.sketch-new", title:"Start a new sketch"))
      }
      if privateRoom {
        choices.append(.init(id:"solo.journal", title:"Write in your private journal",
                             textPrompt:"Journal entry", initialText:progress.journal))
        if !progress.journal.isEmpty {
          choices.append(.init(id:"solo.journal-read", title:"Read your journal"))
        }
        choices.append(.init(id:"solo.draft", title:"Write a private message draft",
                             textPrompt:"Unsent message", initialText:progress.messageDraft))
        if !progress.messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          choices.append(.init(id:"solo.draft-read", title:"Read the unsent draft"))
          if let recipient = bungalowSolo.pendingRecipient, !bungalowSolo.pendingCall {
            choices.append(.init(id:"solo.contact.send", title:"Send your draft to " + recipient.rawValue))
            choices.append(.init(id:"solo.contact.cancel", title:"Keep the draft unsent"))
          } else if bungalowSolo.pendingRecipient == nil && !progress.awaitingReply {
            for person in bungalowNeighbors.people where person.bond > 0 || bungalowNeighbors.history[person.id].relationship != .neighbor {
              choices.append(.init(id:"solo.contact.message." + person.id.rawValue,
                                   title:"Address the draft to " + person.name))
            }
          }
        }
        if let recipient = bungalowSolo.pendingRecipient, bungalowSolo.pendingCall {
          choices.append(.init(id:"solo.contact.call", title:"Call and invite " + recipient.rawValue))
          choices.append(.init(id:"solo.contact.cancel", title:"Cancel the call"))
        } else if bungalowSolo.pendingRecipient == nil {
          for index in bungalowNeighbors.people.indices where bungalowNeighbors.canInvite(index) {
            let person = bungalowNeighbors.people[index]
            choices.append(.init(id:"solo.contact.prepareCall." + person.id.rawValue,
                                 title:"Call " + person.name + " about a visit"))
          }
        }
      }
    }
    if nearGarden {
      if progress.plant == nil {
        for plant in BungalowSoloEvening.Plant.allCases {
          choices.append(.init(id:"solo.plant." + plant.rawValue, title:"Plant " + plant.display.lowercased()))
        }
      } else if progress.plantCare < 3 && bungalowSolo.plantSeconds == 0 {
        choices.append(.init(id:"solo.water", title:"Care for your " + progress.plant!.display.lowercased()))
      } else if progress.plantCare == 3 {
        choices.append(.init(id:"solo.harvest", title:"Pick a little " + progress.plant!.display.lowercased()))
      }
      if weather.rain >= 0.15 && bungalowSolo.boatSeconds == 0 {
        choices.append(.init(id:"solo.boat", title:"Float a paper boat in the rain"))
      }
    }
    if nearLamp {
      choices.append(.init(id:"solo.veranda", title:weather.rain >= 0.15 ? "Watch the rain from the veranda" : "Enjoy the veranda"))
    }
    if nearLamp && !progress.lampRepaired {
      choices.append(.init(id:"solo.lamp", title:"Repair the veranda lamp"))
    }
    if progress.harvested == .chilli,
       BungalowActivities.candidate(player:player, yaw:yaw, doors:bungalowDoors) == .cooktop,
       bungalowActivities.cooking == .cooked {
      choices.append(.init(id:"solo.chilli", title:"Add the chilli to your meal"))
    }
    return choices
  }

  @discardableResult mutating func performBungalowSolo(_ id: String, text: String?) -> Bool {
    guard bungalowSoloChoices().contains(where: { $0.id == id }) else { return false }
    switch id {
    case "solo.radio.take":
      bungalowSolo.takeRadio()
      reportBungalowEvening("You pick up the radio.")
    case let value where value.hasPrefix("solo.radio.place."):
      guard let room = BungalowSoloEvening.RadioRoom(rawValue:String(value.dropFirst("solo.radio.place.".count))) else { return false }
      bungalowSolo.placeRadio(in:room)
      reportBungalowEvening("You put the radio down.")
    case let value where value.hasPrefix("solo.box."):
      guard let item = BungalowSoloEvening.Keepsake(rawValue:String(value.dropFirst("solo.box.".count))) else { return false }
      bungalowSolo.progress.foundKeepsake = item
      let line: String
      switch item {
      case .ticket: line = "An old train ticket. The date reminds you of a day out."
      case .letter: line = "A handwritten letter. You unfold it carefully, then set it aside."
      case .key: line = "A spare key from somewhere you once lived."
      }
      reportBungalowEvening(line)
    case "solo.keep.display":
      bungalowSolo.progress.displayKeepsake = bungalowSolo.progress.foundKeepsake
      reportBungalowEvening("You put the keepsake on the living-room table.")
    case "solo.keep.putaway":
      bungalowSolo.progress.displayKeepsake = nil
      reportBungalowEvening("You put the keepsake away.")
    case "solo.nap":
      performHomeAction(.sleepBed)
      guard activeHomeAction == .sleepBed else { return false }
      bungalowSolo.beginNap()
      reportBungalowEvening("You settle down for a nap. Press E to get up early.")
    case "solo.shower":
      performHomeAction(.shower)
      guard activeHomeAction == .shower else { return false }
      reportBungalowEvening("You get ready for a shower.")
    case "solo.audio.off":
      let title = bungalowSolo.progress.audio == .record ? "record" : "radio"
      bungalowSolo.progress.audio = .off
      reportBungalowEvening("You turn the " + title + " off.")
    case "solo.audio.record":
      bungalowSolo.progress.audio = .record
      reportBungalowEvening("The record begins to play.")
    case "solo.audio.cricket":
      bungalowSolo.progress.audio = .cricket
      reportBungalowEvening("The radio tunes in to a match.")
    case "solo.cricket.score":
      reportBungalowEvening(BungalowSoloEvening.cricketCommentary[bungalowSolo.progress.cricketBall])
    case "solo.volume.up":
      bungalowSolo.progress.volume += 1
      reportBungalowEvening("Volume " + String(bungalowSolo.progress.volume) + " of 3.")
    case "solo.volume.down":
      bungalowSolo.progress.volume -= 1
      reportBungalowEvening("Volume " + String(bungalowSolo.progress.volume) + " of 3.")
    case "solo.jasmine":
      bungalowSolo.progress.harvested = nil
      bungalowSolo.progress.displayJasmine = true
      reportBungalowEvening("You arrange the jasmine in the vase.")
    case "solo.chilli":
      bungalowSolo.progress.harvested = nil
      reportBungalowEvening("You add the chilli to the cooked meal.")
    case "solo.sketch":
      bungalowSolo.progress.sketchSteps += 1
      reportBungalowEvening(bungalowSolo.progress.sketchSteps == 3
        ? "Your sketch is finished. You leave it on the table."
        : "You add a few lines to your sketch.")
    case "solo.sketch-new":
      bungalowSolo.progress.sketchSteps = 1
      reportBungalowEvening("You turn to a fresh page and begin a new sketch.")
    case let value where value.hasPrefix("solo.contact.message."):
      guard let recipient = BungalowNeighborID(rawValue:String(value.dropFirst("solo.contact.message.".count))) else { return false }
      bungalowSolo.chooseRecipient(recipient, forCall:false)
      reportBungalowEvening("Your draft is addressed to " + recipient.rawValue + ". Choose Send when you are ready.")
    case let value where value.hasPrefix("solo.contact.prepareCall."):
      guard let recipient = BungalowNeighborID(rawValue:String(value.dropFirst("solo.contact.prepareCall.".count))) else { return false }
      bungalowSolo.chooseRecipient(recipient, forCall:true)
      reportBungalowEvening("Call " + recipient.rawValue + " and invite them over?")
    case "solo.contact.cancel":
      bungalowSolo.cancelContact()
      reportBungalowEvening("You put your phone away.")
    case "solo.contact.send":
      guard let recipient = bungalowSolo.pendingRecipient,
            !bungalowSolo.progress.messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !bungalowSolo.progress.awaitingReply else { return false }
      bungalowSolo.progress.sentTo = recipient
      bungalowSolo.progress.sentMessage = bungalowSolo.progress.messageDraft
      bungalowSolo.progress.messageDraft = ""
      bungalowSolo.progress.awaitingReply = true
      bungalowSolo.cancelContact()
      reportBungalowEvening("Message sent to " + recipient.rawValue + ".")
    case "solo.contact.call":
      guard let recipient = bungalowSolo.pendingRecipient,
            let index = bungalowNeighbors.people.firstIndex(where: { $0.id == recipient }),
            let answer = bungalowNeighbors.invite(index) else {
        bungalowSolo.cancelContact()
        reportBungalowEvening("They are unavailable for a visit right now.")
        return true
      }
      bungalowSolo.cancelContact()
      reportBungalowEvening(answer)
    case "solo.journal", "solo.draft":
      guard let text, BungalowSoloEvening.Progress.validText(text) else { return false }
      if id == "solo.journal" {
        bungalowSolo.progress.journal = text
        reportBungalowEvening(text.isEmpty ? "Your journal entry is empty." : "You close your private journal.")
      } else {
        bungalowSolo.progress.messageDraft = text
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !bungalowSolo.pendingCall {
          bungalowSolo.cancelContact()
        }
        reportBungalowEvening(text.isEmpty ? "Your draft is empty." : "You put the unsent draft away.")
      }
    case "solo.journal-read":
      reportBungalowEvening("Your journal: " + bungalowSolo.progress.journal)
    case "solo.draft-read":
      reportBungalowEvening("Unsent draft: " + bungalowSolo.progress.messageDraft)
    case let plantID where plantID.hasPrefix("solo.plant."):
      guard let plant = BungalowSoloEvening.Plant(rawValue:String(plantID.dropFirst("solo.plant.".count))) else { return false }
      bungalowSolo.progress.plant = plant
      bungalowSolo.progress.plantCare = 0
      reportBungalowEvening("You plant " + plant.display.lowercased() + " in the garden pot.")
    case "solo.water":
      bungalowSolo.waterPlant()
      reportBungalowEvening("You water the plant. Give it some time to grow.")
    case "solo.harvest":
      guard let plant = bungalowSolo.progress.plant else { return false }
      if plant == .mint {
        guard visitTea.stage == .idle || visitTea.stage == .offered else {
          reportBungalowEvening("Finish your current tea before picking mint.")
          return true
        }
        useBungalowHarvestedMint()
      }
      bungalowSolo.progress.plantCare = 1
      bungalowSolo.progress.harvested = plant == .mint ? nil : plant
      reportBungalowEvening(plant == .mint
        ? "You pick mint for your next cup of tea."
        : "You pick a little " + plant.display.lowercased() + ".")
    case "solo.veranda":
      reportBungalowEvening(weather.rain >= 0.15
        ? "You pause under the veranda roof and watch the rain."
        : "You pause for a quiet moment on the veranda.")
    case "solo.lamp":
      bungalowSolo.progress.lampRepaired = true
      reportBungalowEvening("The veranda lamp is working again.")
    case "solo.boat":
      bungalowSolo.launchBoat()
      reportBungalowEvening("You set the paper boat in the runoff and watch it float.")
    default: return false
    }
    return true
  }

  mutating func advanceBungalowSolo(_ dt: Float) {
    let previous = bungalowSolo.progress.plantCare
    let cricketBall = bungalowSolo.progress.cricketBall
    bungalowSolo.advance(dt)
    if bungalowSolo.progress.awaitingReply, let recipient = bungalowSolo.progress.sentTo,
       bungalowIntimate.scene == nil, eventTime <= 0, let index = focusedBungalowNeighbor,
       bungalowNeighbors.people[index].id == recipient {
      bungalowSolo.progress.awaitingReply = false
      reportBungalowEvening(recipient.rawValue + ": I read your message. Shall we talk about it?")
    }
    if bungalowSolo.napSeconds > 0 {
      if activeHomeAction != .sleepBed || !homeActions.contains(where: { $0.id == .exit && $0.enabled }) {
        bungalowSolo.finishNap()
      } else {
        bungalowSolo.advanceNap(dt)
        if bungalowSolo.napSeconds >= 12 {
          bungalowSolo.finishNap()
          daylightSeconds = (daylightSeconds + 60).truncatingRemainder(dividingBy:720)
          weather.advance(60)
          performHomeAction(.exit)
          reportBungalowEvening("You wake after a nap. Time has passed.")
        }
      }
    }
    if bungalowSolo.progress.audio == .cricket && bungalowSolo.progress.cricketBall != cricketBall && eventTime <= 0 {
      reportBungalowEvening(BungalowSoloEvening.cricketCommentary[bungalowSolo.progress.cricketBall])
    }
    if previous < 3 && bungalowSolo.progress.plantCare == 3 {
      reportBungalowEvening("Your plant is ready to pick.")
    }
  }
}
