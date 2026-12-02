import AegisCore
import MonsoonWorld
import simd

/// Three independently scheduled neighbors in the focused bungalow plot.
struct BungalowNeighbors {
  enum Visit: Equatable { case walking, waiting, crossing, porch, entering, visiting, leaving, returning }
  enum Expression: Float { case neutral = 0, pleased = 1, concerned = -1 }
  enum SeatPhase: Equatable { case waiting, inbound(Int), sitting, seated, rising, outbound(Int), finished }
  private static let seatPath: [SIMD2<Float>] = [[49.55,-4.35],[48.15,-4.35],[46.50,-3.90],[43.05,-3.00],[43.05,-6.10]]

  struct Person {
    let name: String
    let appearance: Int
    let speed: Float
    let lane: Float
    let lines: [String]
    var position: SIMD2<Float>
    var heading: Float
    var towardEast: Bool
    var pace: Float = 0
    var speedFactor: Float = 1
    var gaitSpeed: Float = 0
    var cycle: Float = 0
    var visit: Visit = .walking
    var bond = 0
    var cooldown: Float = 0
    var responseTime: Float = 0
    var visitTime: Float = 0
    var expression: Expression = .neutral
    var handReach: Float = 0
    var handSeconds: Float = 0
    var cupLook: Float = 0
    var cupLookSeconds: Float = 0
    var rainLayer: Float = 0
    var rainAdjust: Float = 0
    var seatPhase: SeatPhase = .waiting
    var seatAmount: Float = 0
    var seatSeconds: Float = 0
    var seatBlocked: Float = 0
  }

  private(set) var people: [Person] = [
    Person(name:"Idris",appearance:0,speed:0.84,lane:-17.55,
           lines:["I like to check the road after the rain.", "The trees make this a pleasant walk.", "It is nice to know the people living nearby."],
           position:[42,-17.55],heading:.pi/2,towardEast:true),
    Person(name:"Elena",appearance:1,speed:0.72,lane:-16.70,
           lines:["The light on your garden is lovely.", "I enjoy noticing how the seasons change the colors here.", "I would enjoy seeing the garden sometime."],
           position:[50,-16.70],heading:-.pi/2,towardEast:false),
    Person(name:"Mahesh",appearance:2,speed:0.65,lane:-15.85,
           lines:["I take this route to look at the neighborhood buildings.", "The stonework looks different after a shower.", "It is good to stop and talk on my walk."],
           position:[58,-15.85],heading:-.pi/2,towardEast:false)
  ]
  private(set) var playerExpression: BungalowAppearance.Expression?
  private var expressionTime: Float = 0
  private(set) var expressionAge: Float = 0
  private(set) var teaGuestID: Int?
  static let requiredConversations = 3
  var needsLivingDoorOpen: Bool {
    people.contains { person in
      guard person.visit == .visiting, person.seatBlocked > 0.5 else { return false }
      if case .outbound = person.seatPhase {
        return person.position.x > 47.6 && person.position.x < 49.3 && person.position.y > -5.6 && person.position.y < -3.4
      }
      return false
    }
  }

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
    people.indices.contains(index) && people[index].bond >= Self.requiredConversations && people[index].visit == .walking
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

  mutating func holdForTea(_ index: Int, player: SIMD2<Float>? = nil) -> Bool {
    guard teaGuestID == nil, people.indices.contains(index), people[index].visit == .visiting else { return false }
    teaGuestID = index
    people[index].handSeconds = 1.4
    faceTeaGuest(index,player:player)
    return true
  }

  mutating func receiveTea(_ index: Int, mint: Bool, player: SIMD2<Float>? = nil) -> String? {
    guard teaGuestID == index, people.indices.contains(index), people[index].visit == .visiting else { return nil }
    faceTeaGuest(index,player:player)
    people[index].handSeconds = 6
    people[index].cupLookSeconds = 1.6
    people[index].expression = .pleased
    people[index].responseTime = 3
    playerExpression = .smile
    expressionTime = 3
    expressionAge = 0
    let plain = ["Thank you. This tea is just right.", "Thank you, I was hoping for a warm cup.", "Thank you. A quiet cup is lovely."]
    let mintLines = ["Thank you, the mint smells wonderful.", "Fresh mint is a lovely touch, thank you.", "Thank you. The mint makes this special."]
    return people[index].name + ": " + (mint ? mintLines[index] : plain[index])
  }

  private mutating func faceTeaGuest(_ index: Int, player: SIMD2<Float>?) {
    guard let player else { return }
    let delta = player - people[index].position
    if simd_length_squared(delta) > 0.0001 { people[index].heading = atan2(delta.x,-delta.y) }
  }

  mutating func releaseTeaGuest(_ index: Int) {
    guard teaGuestID == index else { return }
    teaGuestID = nil
    if people.indices.contains(index) { people[index].handSeconds = 0; people[index].cupLookSeconds = 0 }
    if people.indices.contains(index), people[index].visit == .visiting {
      switch people[index].seatPhase {
      case .inbound(let waypoint):
        people[index].seatPhase = waypoint == 0 ? .finished : .outbound(waypoint - 1)
      case .sitting, .seated, .rising: people[index].seatPhase = .rising
      case .outbound, .finished, .waiting: break
      }
      if people[index].seatPhase == .waiting || people[index].seatPhase == .finished {
        people[index].visit = .leaving
      }
      people[index].responseTime = 0
    }
  }

  mutating func advance(_ dt: Float, player: SIMD2<Float>, blockers: [Bounds], rain: Float = 0) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    expressionTime = max(0,expressionTime-dt)
    if expressionTime > 0 { expressionAge += dt }
    if expressionTime == 0 { playerExpression = nil }
    for index in people.indices {
      people[index].gaitSpeed = 0
      let outside = !KavyaBungalow.house.contains(people[index].position)
      let layerTarget: Float = outside && rain.isFinite && rain >= 0.3 ? 1 : 0
      let canAdjust = teaGuestID != index && (people[index].visit == .walking || people[index].visit == .waiting ||
        (people[index].visit == .visiting && people[index].seatPhase == .waiting))
      let adjusting = canAdjust && abs(people[index].rainLayer-layerTarget) > 0.001
      people[index].rainAdjust = adjusting ? 1 : 0
      if adjusting {
        people[index].rainLayer += min(dt/1.8,max(-dt/1.8,layerTarget-people[index].rainLayer))
      }
      people[index].handSeconds = max(0,people[index].handSeconds-dt)
      people[index].cupLookSeconds = max(0,people[index].cupLookSeconds-dt)
      let lookTarget: Float = people[index].cupLookSeconds > 0 ? 1 : 0
      people[index].cupLook += min(dt*3,max(-dt*3,lookTarget-people[index].cupLook))
      let handTarget: Float = people[index].handSeconds > 0 ? 1 : (adjusting ? 0.45 : 0)
      people[index].handReach += min(dt * 2.2,max(-dt * 2.2,handTarget-people[index].handReach))
      people[index].cooldown = max(0,people[index].cooldown-dt)
      people[index].responseTime = max(0,people[index].responseTime-dt)
      if people[index].responseTime == 0 {
        people[index].expression = simd_distance(player,people[index].position) < 0.90 ? .concerned : .neutral
      }
      if adjusting {
        people[index].pace = max(0,people[index].pace-dt*4)
        continue
      }
      if people[index].visit == .visiting {
        if teaGuestID == index {
          // If greeted while seated, rise before the handoff without changing collision position.
          people[index].seatAmount = max(0,people[index].seatAmount-dt*0.8)
          people[index].pace = max(0,people[index].pace-dt*4)
          continue
        }
        if people[index].seatPhase == .waiting {
          people[index].visitTime += dt
          // Leave time for a host walking in from the gate to greet the guest.
          if people[index].visitTime >= 8 { people[index].seatPhase = .inbound(0) }
        }
        switch people[index].seatPhase {
        case .waiting:
          people[index].pace = max(0,people[index].pace-dt*4); continue
        case .sitting:
          people[index].seatAmount = min(1,people[index].seatAmount+dt*0.8)
          people[index].pace = max(0,people[index].pace-dt*4)
          if people[index].seatAmount >= 1 { people[index].seatPhase = .seated; people[index].seatSeconds = 0 }
          continue
        case .seated:
          people[index].seatSeconds += dt
          if people[index].seatSeconds >= 5 { people[index].seatPhase = .rising }
          continue
        case .rising:
          people[index].seatAmount = max(0,people[index].seatAmount-dt*0.8)
          if people[index].seatAmount == 0 { people[index].seatPhase = .outbound(Self.seatPath.count-2) }
          continue
        case .finished:
          people[index].visit = .leaving
        case .inbound, .outbound: break
        }
      }
      guard people[index].responseTime == 0 else {
        people[index].pace = max(0,people[index].pace-dt*4)
        continue
      }
      let target: SIMD2<Float>
      if people[index].visit == .visiting {
        switch people[index].seatPhase {
        case .inbound(let waypoint), .outbound(let waypoint): target = Self.seatPath[waypoint]
        default: continue
        }
      } else { switch people[index].visit {
      case .walking: target = [people[index].towardEast ? 61 : 39,people[index].lane]
      case .waiting: target = [48.5,people[index].lane]
      case .crossing, .returning: target = [50,people[index].lane]
      case .porch, .leaving: target = [50,-8.42]
      case .entering: target = [50,-6.90]
      case .visiting: continue
      }}
      let delta = target - people[index].position
      let distance = simd_length(delta)
      if distance < 0.05 {
        if people[index].visit == .visiting {
          switch people[index].seatPhase {
          case .inbound(let waypoint):
            if waypoint+1 < Self.seatPath.count { people[index].seatPhase = .inbound(waypoint+1) }
            else { people[index].seatPhase = .sitting; people[index].heading = .pi/2 }
          case .outbound(let waypoint):
            if waypoint > 0 { people[index].seatPhase = .outbound(waypoint-1) }
            else { people[index].seatPhase = .finished }
          default: break
          }
          continue
        }
        switch people[index].visit {
        case .walking: people[index].towardEast.toggle()
        case .waiting:
          let activeVisit = people.indices.contains { $0 != index && people[$0].visit != .walking && people[$0].visit != .waiting }
          let earlierWaiting = people.indices.contains { $0 < index && people[$0].visit == .waiting }
          if !activeVisit && !earlierWaiting { people[index].visit = .crossing }
        case .crossing: people[index].visit = .porch
        case .porch: people[index].visit = .entering
        case .entering:
          people[index].visit = .visiting; people[index].visitTime = 0
          people[index].seatPhase = .waiting; people[index].seatAmount = 0
          people[index].seatSeconds = 0; people[index].seatBlocked = 0
        case .leaving: people[index].visit = .returning
        case .returning: people[index].visit = .walking
        case .visiting: break
        }
        continue
      }
      let direction = delta / distance
      // Guests cross the road briskly, then ease back to their own walk speed.
      let outdoor = people[index].visit == .walking || people[index].visit == .crossing || people[index].visit == .returning
      let rainSpeed: Float = !rain.isFinite || !outdoor ? 0 : rain >= 0.9 ? 4.2 : rain >= 0.65 ? 2.6 : rain >= 0.3 ? 1.6 : 0
      let crossing: Float = people[index].visit == .crossing ? 1.8 : 1
      let speedTarget = max(crossing,rainSpeed / people[index].speed)
      people[index].speedFactor += min(dt*1.6,max(-dt*1.6,speedTarget-people[index].speedFactor))
      let next = people[index].position + direction * min(distance,people[index].speed * people[index].speedFactor * dt)
      let pathClear = FollowCamera.clearDistance(from:people[index].position,toward:next,blockers:blockers,padding:0.26) >= simd_distance(people[index].position,next) - 0.0001
      let playerClear = simd_distance(next,player) >= min(0.65,simd_distance(people[index].position,player))
      let otherClear = people.indices.allSatisfy { $0 == index || simd_distance(next,people[$0].position) >= 0.65 }
      let walking = pathClear && playerClear && otherClear
      people[index].pace += min(1,dt*6) * ((walking ? 1 : 0)-people[index].pace)
      if people[index].visit == .visiting {
        people[index].seatBlocked = walking ? 0 : people[index].seatBlocked + dt
        if people[index].seatBlocked >= 5 {
          if case .inbound(let waypoint) = people[index].seatPhase {
            people[index].seatPhase = waypoint == 0 ? .finished : .outbound(waypoint-1)
          }
          people[index].seatBlocked = 0
        }
      }
      people[index].gaitSpeed = walking ? people[index].speed * people[index].speedFactor * people[index].pace : 0
      if walking {
        let step = (next - people[index].position) * people[index].pace
        people[index].position += step
        func smooth(_ value: Float) -> Float {
          let t = min(1,max(0,value))
          return t*t*(3-2*t)
        }
        let run = smooth((people[index].gaitSpeed-1.15)/1.05)
        let sprint = smooth((people[index].gaitSpeed-2.2)/2.0)
        // The three baked rigs share proportions: measured sole sweeps
        // are 0.98, 1.25 and 1.46 times eye height per complete cycle.
        let actor = RegionalResident.roster[people[index].appearance]
        let stride = actor.walkCycleDistance + actor.eyeHeight * (0.27*run + 0.21*sprint)
        people[index].cycle = (people[index].cycle + simd_length(step)/stride).truncatingRemainder(dividingBy:1)
        let wanted = atan2(direction.x,-direction.y)
        let angle = atan2(sin(wanted-people[index].heading),cos(wanted-people[index].heading))
        people[index].heading += min(dt*3.8,max(-dt*3.8,angle))
      }
    }
  }
}
