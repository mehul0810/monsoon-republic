import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Three independently scheduled neighbors in the focused bungalow plot.
struct BungalowNeighbors {
  enum Visit: Equatable { case walking, waiting, crossing, porch, entering, visiting, leaving, returning }
  enum Expression: Float { case neutral = 0, pleased = 1, concerned = -1 }

  struct Person {
    let id: BungalowNeighborID
    var name: String { id.rawValue }
    var outfit: BungalowSocialHistory.Outfit { id == .elena ? .elenaGreenDress : id.outfit }
    let appearance: Int
    let speed: Float
    let lane: Float
    let lines: [String]
    var position: SIMD2<Float>
    var heading: Float
    var towardEast: Bool
    var pace: Float = 0
    var cycle: Float = 0
    var visit: Visit = .walking
    var bond = 0
    var cooldown: Float = 0
    var responseTime: Float = 0
    var visitTime: Float = 0
    var expression: Expression = .neutral
    var openingPending = false
    var suggestedVisit = false
  }

  private(set) var people: [Person] = [
    Person(id:.idris,appearance:0,speed:0.84,lane:-17.55,
           lines:["I like to check the road after the rain.", "The trees make this a pleasant walk.", "It is nice to know the people living nearby."],
           position:[42,-17.55],heading:.pi/2,towardEast:true),
    Person(id:.elena,appearance:1,speed:0.72,lane:-16.70,
           lines:["The light on your garden is lovely.", "I enjoy noticing how the seasons change the colors here.", "I would enjoy seeing the garden sometime."],
           position:[50,-16.70],heading:-.pi/2,towardEast:false),
    Person(id:.mahesh,appearance:2,speed:0.65,lane:-15.85,
           lines:["I take this route to look at the neighborhood buildings.", "The stonework looks different after a shower.", "It is good to stop and talk on my walk."],
           position:[58,-15.85],heading:-.pi/2,towardEast:false)
  ]
  var history = BungalowSocialHistory()
  private(set) var playerExpression: BungalowAppearance.Expression?
  private var expressionTime: Float = 0
  private(set) var expressionAge: Float = 0
  private(set) var teaGuestID: Int?
  private var sharedGuestID: Int?
  private var intimateGuestID: Int?
  private(set) var groupHostID: Int?
  private(set) var groupGuestID: Int?
  private var groupElapsed: Float = 0

  struct KitchenRoute {
    enum Phase: Equatable { case outbound, atCounter, inbound }
    let guest: Int
    var phase: Phase = .outbound
    var waypoint = 0
    var elapsed: Float = 0
    var departAfterReturn = false
  }
  private(set) var kitchenRoute: KitchenRoute?

  mutating func inviteForGathering(host: Int, guest: Int, player: SIMD2<Float>) -> String? {
    guard host != guest, groupHostID == nil, groupGuestID == nil,
          canHold(host), canInvite(guest) else { return nil }
    guard let line = invite(guest) else { return nil }
    sharedGuestID = host
    faceGuest(host, player: player)
    groupHostID = host
    groupGuestID = guest
    groupElapsed = 0
    return line
  }

  mutating func endGathering() {
    if let host = groupHostID { releaseSharedActivity(host) }
    groupHostID = nil
    groupElapsed = 0
    guard let guest = groupGuestID, people.indices.contains(guest) else {
      groupGuestID = nil
      return
    }
    switch people[guest].visit {
    case .walking: groupGuestID = nil
    case .waiting:
      people[guest].visit = .walking
      groupGuestID = nil
    case .returning, .leaving: break
    default:
      people[guest].visit = .leaving
      people[guest].responseTime = 0
    }
  }

  mutating func startSharedKitchen(_ index: Int, player: SIMD2<Float>) -> Bool {
    guard groupHostID == nil, kitchenRoute == nil, holdForSharedActivity(index, player: player) else {
      return false
    }
    kitchenRoute = KitchenRoute(guest: index)
    return true
  }

  mutating func finishSharedKitchen(_ index: Int, departAfterReturn: Bool = false) {
    guard var route = kitchenRoute, route.guest == index else { return }
    route.phase = .inbound
    route.waypoint = 0
    route.elapsed = 0
    route.departAfterReturn = departAfterReturn
    kitchenRoute = route
  }

  mutating func holdForIntimacy(_ index: Int) -> Bool {
    guard canHold(index) else { return false }
    intimateGuestID = index
    return true
  }

  mutating func releaseIntimacyGuest(_ index: Int) {
    if intimateGuestID == index { intimateGuestID = nil }
  }

  mutating func holdForSharedActivity(_ index: Int, player: SIMD2<Float>) -> Bool {
    guard canHold(index) else { return false }
    sharedGuestID = index
    faceGuest(index, player: player)
    return true
  }

  mutating func releaseSharedActivity(_ index: Int) {
    if sharedGuestID == index { sharedGuestID = nil }
  }

  private func canHold(_ index: Int) -> Bool {
    teaGuestID == nil && sharedGuestID == nil && intimateGuestID == nil
      && people.indices.contains(index) && people[index].visit == .visiting
  }
  static let requiredConversations = 3

  func candidate(player: SIMD2<Float>, yaw: Float, blockers: [Bounds]) -> Int? {
    let forward = SIMD2<Float>(sin(yaw),-cos(yaw))
    return people.indices.filter { index in
      let delta = people[index].position - player
      let distance = simd_length(delta)
      return distance > 0.05 && distance < 1.85 && simd_dot(delta,forward) > distance * 0.48 &&
        FollowCamera.clearDistance(from:player,toward:people[index].position,blockers:blockers,padding:0.03) >= distance - 0.01
    }.min { simd_distance_squared(people[$0].position,player) < simd_distance_squared(people[$1].position,player) }
  }

  func canInvite(_ index: Int) -> Bool {
    people.indices.contains(index) && !history[people[index].id].takingSpace
      && (people[index].bond >= Self.requiredConversations || history[people[index].id].relationship != .neighbor)
      && people[index].visit == .walking
  }

  mutating func talk(_ index: Int, player: SIMD2<Float>) -> String? {
    guard people.indices.contains(index), people[index].cooldown <= 0 else { return nil }
    let turn = min(people[index].bond,people[index].lines.count - 1)
    let line = people[index].lines[turn]
    people[index].bond = min(Self.requiredConversations,people[index].bond + 1)
    people[index].cooldown = 4
    people[index].responseTime = 2.8
    people[index].expression = .pleased
    let delta = player - people[index].position
    if simd_length_squared(delta) > 0.0001 { people[index].heading = atan2(delta.x,-delta.y) }
    playerExpression = .smile
    expressionTime = 2.8
    expressionAge = 0
    let suffix = canInvite(index) ? " You can invite me in." : ""
    return people[index].name + ": " + line + suffix
  }

  mutating func invite(_ index: Int) -> String? {
    guard canInvite(index) else { return nil }
    people[index].visit = .waiting
    people[index].responseTime = 1.5
    people[index].expression = .pleased
    playerExpression = .smile
    expressionTime = 1.5
    expressionAge = 0
    return people[index].name + ": Thank you. I’ll meet you at the front door."
  }

  private func canSuggestVisit(_ index: Int) -> Bool {
    let relationship = history[people[index].id].relationship
    return relationship != .neighbor && relationship != .exPartner && !people[index].suggestedVisit
      && people[index].responseTime == 0 && canInvite(index)
  }

  private func hasVisitOpening(_ index: Int) -> Bool {
    people[index].visit == .visiting && people[index].openingPending && teaGuestID != index
  }

  var hasConversationToStart: Bool {
    people.indices.contains { hasVisitOpening($0) || canSuggestVisit($0) }
  }

  mutating func initiateConversation(_ index: Int, player: SIMD2<Float>, extra: String? = nil) -> String? {
    guard people.indices.contains(index) else { return nil }
    let id = people[index].id
    if canSuggestVisit(index) {
      people[index].suggestedVisit = true
      reactToConversation(index, player: player, expression: .neutral)
      return id.rawValue + ": " + id.visitRequest
    }
    guard hasVisitOpening(index) else { return nil }
    people[index].openingPending = false
    let outfit = people[index].outfit
    let line: String
    if let occasion = history.recallOutfit(for: id, wearing: outfit) {
      line = outfit == .elenaGreenDress
        ? (occasion == .atHome
           ? "You noticed this green dress on my last visit. I thought about that when I put it on today."
           : "You told me you liked this green dress when we spoke outside. I remembered.")
        : id.outfitRecall(from: occasion)
    } else {
      line = extra ?? id.opening
    }
    reactToConversation(index, player: player, expression: .pleased)
    return id.rawValue + ": " + line
  }

  mutating func respond(_ choice: BungalowSocialHistory.Choice?, to index: Int, player: SIMD2<Float>, typed: String?) -> String {
    let id = people[index].id
    let reply: String
    if let choice {
      let visiting = people[index].visit == .visiting
      reply = history.respond(to: choice, from: id, visiting: visiting, wearing: people[index].outfit)
      if choice == .compliment, visiting { people[index].openingPending = false }
      if choice == .takeSpace || choice == .breakUp, visiting, teaGuestID != index {
        if kitchenRoute?.guest == index {
          finishSharedKitchen(index, departAfterReturn: true)
        } else {
          people[index].visit = .leaving
        }
      }
    } else {
      if history[id].takingSpace {
        reply = "Could we talk about whether we’re ready to see each other again?"
      } else if typed?.localizedCaseInsensitiveContains("dress") == true {
        reply = people[index].outfit == .elenaGreenDress
          ? "Which dress? This green one, or one from a photo?"
          : "Which dress? I’m wearing my walking clothes today."
      } else {
        reply = "I missed what you meant. Were you talking about my outfit?"
      }
    }
    reactToConversation(index, player: player, expression: choice == .compliment ? .pleased : .neutral)
    return id.rawValue + ": " + reply
  }

  private mutating func reactToConversation(_ index: Int, player: SIMD2<Float>, expression: Expression) {
    people[index].responseTime = 2.8
    people[index].expression = expression
    faceGuest(index,player:player)
  }

  mutating func holdForTea(_ index: Int, player: SIMD2<Float>? = nil) -> Bool {
    guard canHold(index) else { return false }
    teaGuestID = index
    faceGuest(index,player:player)
    return true
  }

  mutating func receiveTea(_ index: Int, mint: Bool, player: SIMD2<Float>? = nil) -> String? {
    guard teaGuestID == index, people.indices.contains(index), people[index].visit == .visiting else { return nil }
    faceGuest(index,player:player)
    people[index].expression = .pleased
    people[index].responseTime = 3
    playerExpression = .smile
    expressionTime = 3
    expressionAge = 0
    let plain = ["Thank you. This tea is just right.", "Thank you, I was hoping for a warm cup.", "Thank you. A quiet cup is lovely."]
    let mintLines = ["Thank you, the mint smells wonderful.", "Fresh mint is a lovely touch, thank you.", "Thank you. The mint makes this special."]
    return people[index].name + ": " + (mint ? mintLines[index] : plain[index])
  }

  mutating func facePortraitCamera(_ index: Int, at point: SIMD2<Float>) {
    guard people.indices.contains(index) else { return }
    faceGuest(index, player: point)
  }

  private mutating func faceGuest(_ index: Int, player: SIMD2<Float>?) {
    guard let player else { return }
    let delta = player - people[index].position
    if simd_length_squared(delta) > 0.0001 { people[index].heading = atan2(delta.x,-delta.y) }
  }

  mutating func releaseTeaGuest(_ index: Int) {
    guard teaGuestID == index else { return }
    teaGuestID = nil
    if people.indices.contains(index), people[index].visit == .visiting {
      people[index].visit = .leaving
      people[index].responseTime = 0
    }
  }

  mutating func advance(_ dt: Float, player: SIMD2<Float>, blockers: [Bounds]) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    expressionTime = max(0,expressionTime-dt)
    if expressionTime > 0 { expressionAge += dt }
    if expressionTime == 0 { playerExpression = nil }
    if let host = groupHostID {
      groupElapsed += dt
      let departingGuest = groupGuestID.map {
        people.indices.contains($0) && [.leaving, .returning, .walking].contains(people[$0].visit)
      } ?? true
      if !people.indices.contains(host) || people[host].visit != .visiting || departingGuest || groupElapsed >= 120 {
        endGathering()
      }
    }
    for index in people.indices {
      people[index].cooldown = max(0,people[index].cooldown-dt)
      people[index].responseTime = max(0,people[index].responseTime-dt)
      if people[index].responseTime == 0 {
        people[index].expression = simd_distance(player,people[index].position) < 0.90 ? .concerned : .neutral
      }
      if people[index].visit == .visiting && teaGuestID != index && sharedGuestID != index &&
         intimateGuestID != index && !(groupHostID != nil && groupGuestID == index) {
        people[index].visitTime += dt
        if people[index].visitTime >= 30 { people[index].visit = .leaving }
      }
      if kitchenRoute?.guest == index {
        advanceKitchenGuest(index, dt: dt, player: player, blockers: blockers)
        continue
      }
      guard people[index].responseTime == 0, people[index].visit != .visiting else {
        people[index].pace = max(0,people[index].pace-dt*4)
        continue
      }
      let target: SIMD2<Float>
      let visitX: Float = groupGuestID == index ? 50.72 : 50
      switch people[index].visit {
      case .walking: target = [people[index].towardEast ? 61 : 39,people[index].lane]
      case .waiting: target = [48.5,people[index].lane]
      case .crossing, .returning: target = [visitX,people[index].lane]
      case .porch, .leaving: target = [visitX,-8.42]
      case .entering: target = groupGuestID == index ? [visitX,-6.0] : [50,-6.90]
      case .visiting: continue
      }
      let delta = target - people[index].position
      let distance = simd_length(delta)
      if distance < 0.05 {
        switch people[index].visit {
        case .walking: people[index].towardEast.toggle()
        case .waiting:
          let activeVisit = people.indices.contains { $0 != index && people[$0].visit != .walking && people[$0].visit != .waiting }
          let earlierWaiting = people.indices.contains { $0 < index && people[$0].visit == .waiting }
          if (groupHostID != nil && groupGuestID == index) || (!activeVisit && !earlierWaiting) {
            people[index].visit = .crossing
          }
        case .crossing: people[index].visit = .porch
        case .porch: people[index].visit = .entering
        case .entering:
          people[index].visit = .visiting
          people[index].visitTime = 0
          people[index].openingPending = true
        case .leaving: people[index].visit = .returning
        case .returning:
          people[index].visit = .walking
          if groupGuestID == index && groupHostID == nil { groupGuestID = nil }
        case .visiting: break
        }
        continue
      }
      let direction = delta / distance
      let next = people[index].position + direction * min(distance,people[index].speed * dt)
      let pathClear = FollowCamera.clearDistance(from:people[index].position,toward:next,blockers:blockers,padding:0.26) >= simd_distance(people[index].position,next) - 0.0001
      let playerClear = simd_distance(next,player) >= min(0.65,simd_distance(people[index].position,player))
      let otherClear = people.indices.allSatisfy { $0 == index || simd_distance(next,people[$0].position) >= 0.65 }
      let walking = pathClear && playerClear && otherClear
      people[index].pace += min(1,dt*6) * ((walking ? 1 : 0)-people[index].pace)
      if walking {
        let step = (next - people[index].position) * people[index].pace
        people[index].position += step
        people[index].cycle = (people[index].cycle + simd_length(step)/1.32).truncatingRemainder(dividingBy:1)
        let wanted = atan2(direction.x,-direction.y)
        let angle = atan2(sin(wanted-people[index].heading),cos(wanted-people[index].heading))
        people[index].heading += min(dt*3.8,max(-dt*3.8,angle))
      }
    }
  }

  private mutating func advanceKitchenGuest(_ index: Int, dt: Float, player: SIMD2<Float>,
                                            blockers: [Bounds]) {
    guard var route = kitchenRoute, route.guest == index else { return }
    if people[index].visit != .visiting {
      kitchenRoute = nil
      releaseSharedActivity(index)
      return
    }
    route.elapsed += dt
    if route.elapsed >= 90 && route.phase != .inbound {
      route.phase = .inbound
      route.waypoint = 0
      route.elapsed = 0
    }
    if route.phase == .atCounter { kitchenRoute = route; return }
    let outbound: [SIMD2<Float>] = [[50, -4.4], [51.55, -4.4], [52.90, -4.4]]
    let inbound: [SIMD2<Float>] = [[51.55, -4.4], [50, -4.4], [50, -6.90]]
    let targets = route.phase == .outbound ? outbound : inbound
    let target = targets[route.waypoint]
    let delta = target - people[index].position
    let distance = simd_length(delta)
    if distance < 0.05 {
      route.waypoint += 1
      if route.waypoint == targets.count {
        if route.phase == .outbound {
          route.phase = .atCounter
          route.waypoint = 0
          people[index].pace = 0
          kitchenRoute = route
        } else {
          kitchenRoute = nil
          releaseSharedActivity(index)
          if route.departAfterReturn { people[index].visit = .leaving }
        }
      } else {
        kitchenRoute = route
      }
      return
    }
    let direction = delta / distance
    let next = people[index].position + direction * min(distance, people[index].speed * dt)
    let clearPath = FollowCamera.clearDistance(from: people[index].position, toward: next,
      blockers: blockers, padding: 0.26) >= simd_distance(people[index].position, next) - 0.0001
    let clearPlayer = simd_distance(next, player) >= min(0.65, simd_distance(people[index].position, player))
    let clearPeople = people.indices.allSatisfy { $0 == index || simd_distance(next, people[$0].position) >= 0.65 }
    let walking = clearPath && clearPlayer && clearPeople
    people[index].pace += min(1, dt * 6) * ((walking ? 1 : 0) - people[index].pace)
    if walking {
      let step = (next - people[index].position) * people[index].pace
      people[index].position += step
      people[index].cycle = (people[index].cycle + simd_length(step) / 1.32).truncatingRemainder(dividingBy: 1)
      let wanted = atan2(direction.x, -direction.y)
      let angle = atan2(sin(wanted - people[index].heading), cos(wanted - people[index].heading))
      people[index].heading += min(dt * 3.8, max(-dt * 3.8, angle))
    }
    kitchenRoute = route
  }

}
