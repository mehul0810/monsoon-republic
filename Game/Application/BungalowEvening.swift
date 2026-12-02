import Foundation
import MonsoonWorld

struct BungalowEveningChoice: Equatable {
  let id: String
  let title: String
  var textPrompt: String? = nil
  var initialText = ""

  var group: String {
    if id.hasPrefix("solo.") { return "Time for yourself" }
    if id.hasPrefix("intimate.") { return "Close moments" }
    return "Time together"
  }
}

struct BungalowEveningProgress: Codable, Equatable {
  var solo = BungalowSoloEvening.Progress()
  var couple = BungalowCoupleEvening.Progress()
  var intimate = BungalowIntimateEvening.Progress()

  var isValid: Bool { solo.isValid && couple.isValid && intimate.isValid }
}

extension QuarterSession {
  var bungalowEveningProgress: BungalowEveningProgress {
    get { .init(solo: bungalowSolo.progress, couple: bungalowCouple.progress, intimate: bungalowIntimate.progress) }
    set {
      bungalowSolo.progress = newValue.solo
      bungalowCouple.progress = newValue.couple
      bungalowIntimate.progress = newValue.intimate
    }
  }

  func bungalowEveningChoices() -> [BungalowEveningChoice] {
    guard KavyaBungalow.isLayout(layout), visitShot == nil, physicsFailure == nil,
          stationaryPose.isNeutral, !bungalowPickup.held, !bungalowPickup.changing,
          !bungalowPickup.approaching else { return [] }
    let close = bungalowIntimateChoices()
    if bungalowIntimate.scene != nil { return close }
    let together = bungalowCoupleChoices()
    if bungalowCouple.game != nil { return together }
    if bungalowNeighbors.kitchenRoute != nil { return together.filter { $0.id == "couple.kitchen.finish" } }
    if bungalowNeighbors.groupHostID != nil { return together.filter { $0.id.hasPrefix("couple.group.") } }
    let player = scene.player.position
    var camera: [BungalowEveningChoice] = []
    if activeHomeAction == nil, jumpHeight == 0 {
      if !KavyaBungalow.house.contains(player) && (player.y > 8 || (-12...(-8)).contains(player.y)) {
        camera.append(.init(id:"solo.photo", title:"Take a garden photo for the living room"))
      }
      if let neighbor = focusedBungalowNeighbor, bungalowNeighbors.people[neighbor].visit == .visiting {
        camera.append(.init(id:"couple.photo", title:"Ask to take a portrait for the living room"))
      }
    }
    return bungalowSoloChoices() + camera.filter { $0.group == "Time for yourself" }
      + together + camera.filter { $0.group == "Time together" } + close
  }

  @discardableResult mutating func performBungalowEvening(_ id: String, text: String? = nil) -> Bool {
    guard bungalowEveningChoices().contains(where: { $0.id == id }) else { return false }
    if id == "solo.photo" {
      bungalowPhotoRequest = .garden
      return true
    }
    if id == "couple.photo", let index = focusedBungalowNeighbor {
      let person = bungalowNeighbors.people[index]
      let relationship = bungalowNeighbors.history[person.id]
      if relationship.relationship == .neighbor || relationship.takingSpace {
        reportBungalowEvening(person.name + ": I’d rather keep our visit private for now.")
      } else {
        bungalowPhotoRequest = .portrait(index)
        bungalowPortraitTimer = 2.5
        reportBungalowEvening(person.name + ": All right. Let’s look at the camera together.")
      }
      return true
    }
    if id.hasPrefix("solo.") { return performBungalowSolo(id, text: text) }
    if id.hasPrefix("intimate.") { return performBungalowIntimate(id, text: text) }
    return performBungalowCouple(id, text: text)
  }
}
