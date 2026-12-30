import AegisCore
import MonsoonWorld
import simd

struct HouseholdLife {
  struct Actor {
    let routine: HouseholdRoutine
    let pose: HouseholdRoutine.Pose
    let homeName: String
    let destinationName: String?
    func followUp(daylightSeconds: Float, rain: Float) -> String {
      let person = routine.person
      let hour = (daylightSeconds / 30 + 9).truncatingRemainder(dividingBy: 24)
      let line: String
      switch pose.activity {
      case .atHome: line = person.style.thought(hour: hour, rain: rain)
      case .atWork: line = rain > 0.35 ? "Come in out of the rain. Mind the wet floor."
        : "If it's quieter later, I'll have time to show you around."
      case .goingHome: line = "I'm nearly done for today. Everyone's waiting at \(homeName)."
      default: return greeting
      }
      return person.name + ": " + line
    }

    var greeting: String {
      let who = routine.person.name
      switch pose.activity {
      case .goingToWork: return "\(who): I'm on my way to \(destinationName ?? "work"). See you there."
      case .goingOnErrand: return "\(who): I’m on my way to \(destinationName ?? "town")."
      case .atErrand: return "\(who): " + (routine.errand?.activity ?? "Good to see you.")
      case .goingHome: return "\(who): I'm heading back to \(homeName)."
      case .atWork: return "\(who): Welcome to \(destinationName ?? "the shop"). What can I get for you?"
      case .atHome:
        return "\(who): " + routine.family.introduction(by:routine.person)
      }
    }
  }
  struct Resident {
    let routine: HouseholdRoutine
    let coverage: Bounds
    let homeName: String
    let destinationName: String?
    var towardsAisle: SIMD2<Float>?

    // Residents without a commute have two short visits towards the door.
    // Stay on the first segment of their own surveyed indoor path. Reconstruct
    // the turn, walk and return from the same clock used for player yielding.
    func homePose(clock: Float, rain: Float) -> HouseholdRoutine.Pose {
      let style = routine.person.style
      let hour = (clock / 30 + 9).truncatingRemainder(dividingBy: 24)
      let rest = routine.homeHeading + style.homeTurn(hour:hour,rain:rain)
      let base = HouseholdRoutine.Pose(point:routine.home,heading:rest,speed:0,cycle:0,activity:.atHome)
      guard let towardsAisle else { return base }
      let start = hour < 14 ? style.earlyHour : style.eveningHour
      let t = (hour - start) * 30
      let back = 5 + Float(style.interest)
      guard t >= 0, t < back + 3 else { return base }
      let segment = towardsAisle - routine.home
      let length = simd_length(segment)
      guard length > 0.1 else { return base }
      let travel = min(0.64, 0.70 * length)
      let direction = segment / length
      let heading = atan2(direction.x, -direction.y)
      func turn(_ from: Float, _ to: Float, _ phase: Float) -> Float {
        from + atan2(sin(to-from),cos(to-from)) * simd_smoothstep(0,1,phase)
      }
      let outward = simd_smoothstep(1,2,t)
      let inward = simd_smoothstep(back+1,back+2,t)
      let step = t < back ? t-1 : t-back-1
      let speed = max(0, 6 * step * (1-step)) * travel / routine.walkingSpeed
      var facing = turn(rest, heading, t)
      if t >= back { facing = turn(heading, heading + .pi, t-back) }
      if t >= back+2 { facing = turn(heading + .pi, rest, t-back-2) }
      return .init(point:routine.home + direction * (travel * (outward-inward)),heading:facing,
                   speed:speed,cycle:(outward+inward)*travel/routine.walkCycleDistance,activity:.atHome)
    }
  }
  private(set) var local: [Actor] = []
  private(set) var devAtWork = true
  // One bounded offset per authored identity; delayed workers resume from the
  // same point instead of catching up by teleporting through the player.
  private var commuteDelay: [String: Float] = [:]
  private struct Passing {
    enum Phase { case movingAside, passing, returning }
    var offset: SIMD2<Float>
    let target: SIMD2<Float>
    var phase: Phase
  }
  private var passing: [String: Passing] = [:]
  func effectiveDevClock(_ clock: Float) -> Float {
    (clock - (commuteDelay["dev"] ?? 0) + 720).truncatingRemainder(dividingBy: 720)
  }

  static let cityResidents: [Resident] = {
    guard let streets = CityFootways.shared else { return [] }
    let addresses = Dictionary(uniqueKeysWithValues:CityAddresses.all.map { ($0.id,$0) })
    let rooms = Dictionary(uniqueKeysWithValues:(CityInteriors.rooms + CityInteriors.galleryRooms).map { ($0.id,$0) })
    var residents: [Resident] = []
    for family in CityHouseholds.families {
      guard let room = rooms[family.address], let homeAddress = addresses[family.address] else { continue }
      let center = room.household.reduce(SIMD2<Float>.zero,+) / Float(max(1,room.household.count))
      for (slot,person) in family.members.enumerated() {
        guard room.household.indices.contains(slot) else { continue }
        let home = room.household[slot]
        let direction = center - home
        let errand = CityHouseholds.errands[person.id]
        let destination = (person.workplace ?? errand?.destination).flatMap { addresses[$0] }
        var path: [SIMD2<Float>] = []
        var workHeading: Float = 0
        if let destination, let street = streets.route(from:homeAddress.approach,to:destination.approach) {
          var insideDestination: [SIMD2<Float>] = []
          if errand != nil, let room = rooms[destination.id] {
            insideDestination = [room.entry,room.aisle]
            workHeading = -.pi/2
          } else if person.usesTeaPerformance {
            insideDestination = [[9.85,7], [10.3,TeaResident.home.y], TeaResident.home]
            workHeading = -.pi/2
          } else if let job = rooms[destination.id], let seller = job.seller, let shopper = job.shopper {
            insideDestination = [job.entry] + job.sellerPath
            let sight = shopper-seller
            workHeading = atan2(sight.x,-sight.y)
          }
          if !insideDestination.isEmpty {
            let insideHome = Array(room.householdPaths[slot].reversed()) + [room.entry]
            for p in insideHome + street + insideDestination where path.last != p { path.append(p) }
          }
        }
        // Longer walking routes need more of the compressed day for travel.
        // Leave at least an hour of the local clock at home between shifts.
        let length = zip(path,path.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0,$1.1) }
        let speed = person.walkingSpeed
        let shopOpening: Float = person.id == "tara" ? 14*30 : (person.usesTeaPerformance ? 7.5 : 8.5)*30
        let opening = errand?.arrival ?? shopOpening
        let shift = min(errand?.stay ?? 8*30, max(0,720 - 30 - 2*length/speed))
        let routine = HouseholdRoutine(person:person,family:family,home:home,
          homeHeading:atan2(direction.x,-direction.y),workHeading:workHeading,route:path,
          opens:opening,closes:opening+shift,errand:errand)
        let low = path.reduce(home,simd_min), high = path.reduce(home,simd_max)
        residents.append(Resident(routine:routine,coverage:Bounds(low,high),
          homeName:homeAddress.name,destinationName:destination?.name,
          towardsAisle:path.isEmpty ? room.householdPaths[slot].dropLast().last : nil))
      }
    }
    return residents
  }()

  static let regionalResidents: [Resident] = {
    let homes = Dictionary(uniqueKeysWithValues:RegionalHomes.homes.map { ($0.id,$0) })
    return CityHouseholds.regionalFamilies.flatMap { family -> [Resident] in
      guard let room = homes[family.address] else { return [] }
      let center = room.household.reduce(SIMD2<Float>.zero,+) / Float(room.household.count)
      return family.members.enumerated().map { slot, person in
        let point = room.household[slot]
        let delta = center-point
        let homeHeading = atan2(delta.x,-delta.y)
        let homeName = family.surname+" home"
        let errand = CityHouseholds.regionalErrands[person.id]
        guard let destination = person.workplace ?? errand?.destination else {
          let routine = HouseholdRoutine(person:person,family:family,home:point,
            homeHeading:homeHeading,workHeading:0,route:[],opens:0,closes:0)
          return Resident(routine:routine,coverage:room.interior.bounds,homeName:homeName,destinationName:nil,
                          towardsAisle:room.householdPaths[slot].dropLast().last)
        }
        guard let shop = RegionalShops.shops.first(where: { $0.id == destination }),
              let lane = RegionalFootways.route(from:room.outside,to:shop.outside) else {
          preconditionFailure("Missing authored route from \(room.id) to \(destination)")
        }
        // The two paths go around the counter on the same floor as the player.
        var path = Array(room.householdPaths[slot].reversed()) + [room.entry]
        path.append(contentsOf:lane)
        path.append(contentsOf:errand == nil ? shop.sellerPath : shop.browsingPath)
        let facing = errand == nil ? shop.shopper-shop.seller : SIMD2<Float>(1,0)
        let opening = errand?.arrival ?? 8*30
        let closing = errand.map { $0.arrival+$0.stay } ?? 17*30
        let routine = HouseholdRoutine(person:person,family:family,home:point,
          homeHeading:homeHeading,workHeading:atan2(facing.x,-facing.y),route:path,
          opens:opening,closes:closing,errand:errand)
        return Resident(routine:routine,coverage:Bounds(path.reduce(point,simd_min),path.reduce(point,simd_max)),
          homeName:homeName,destinationName:shop.name)
      }
    }
  }()

  static let residents = cityResidents + regionalResidents

  mutating func update(daylightSeconds: Float, observer: SIMD2<Float>, devDaylightSeconds: Float? = nil,
                       liveRain: Float? = nil, player: SIMD2<Float>? = nil, step: Float = 0,
                       traffic: [AvenueLife.Car] = [],
                       clearPassing: ((SIMD2<Float>, SIMD2<Float>, String) -> Bool)? = nil) {
    let previous = Dictionary(uniqueKeysWithValues: local.map { ($0.routine.person.id, $0.pose) })
    local.removeAll(keepingCapacity:true)
    for resident in Self.residents {
      let routine = resident.routine
      if !routine.person.usesTeaPerformance && !resident.coverage.contains(observer,margin:65) {
        passing.removeValue(forKey:routine.person.id)
        continue
      }
      let base = routine.person.usesTeaPerformance ? (devDaylightSeconds ?? daylightSeconds) : daylightSeconds
      let id = routine.person.id
      let delay = commuteDelay[id] ?? 0
      let clock = (base - delay + 720).truncatingRemainder(dividingBy: 720)
      var pose = routine.pose(daylightSeconds:clock)
      if let liveRain, pose.activity == .atHome, !routine.person.usesTeaPerformance {
        pose = resident.homePose(clock:clock,rain:liveRain)
      }
      if previous[id] == nil { passing.removeValue(forKey:id) }
      if let old = previous[id], step > 0, step.isFinite, step <= 0.1,
         id.hasPrefix("regional."), let clearPassing {
        let direction = SIMD2<Float>(sin(old.heading),-cos(old.heading))
        let walking = old.activity == .goingToWork || old.activity == .goingOnErrand || old.activity == .goingHome
        if passing[id] == nil, walking, let player,
           InhabitedRooms.at(old.point) == nil, InhabitedRooms.at(player) == nil,
           simd_distance_squared(old.point,player) < 1.45*1.45,
           simd_dot(player-old.point,direction) > 0.1 {
          let side = SIMD2<Float>(-direction.y,direction.x)
          for sign: Float in [1,-1] {
            let target = side * (0.95 * sign)
            if clearPassing(old.point,old.point+target,id),
               simd_distance(old.point+target,player) >= 0.65 {
              passing[id] = Passing(offset:.zero,target:target,phase:.movingAside)
              break
            }
          }
        }
        if var maneuver = passing[id] {
          let oldBase = old.point - maneuver.offset
          func safe(_ from: SIMD2<Float>, _ to: SIMD2<Float>) -> Bool {
            guard clearPassing(from,to,id) else { return false }
            guard let player else { return true }
            let before = simd_distance_squared(from,player)
            let after = simd_distance_squared(to,player)
            return after >= 0.62*0.62 || (before < 0.62*0.62 && after > before)
          }
          func held(_ point: SIMD2<Float>) -> HouseholdRoutine.Pose {
            let distance = simd_distance(old.point,point)
            return HouseholdRoutine.Pose(point:point,heading:old.heading,
              speed:min(1,distance / (step * routine.walkingSpeed)),
              cycle:old.cycle,
              activity:old.activity)
          }
          switch maneuver.phase {
          case .movingAside, .returning:
            if maneuver.phase == .movingAside,
               player == nil || simd_distance_squared(player ?? old.point,old.point) > 2.3*2.3 {
              maneuver.phase = .returning
            }
            let goal = maneuver.phase == .movingAside ? maneuver.target : .zero
            let difference = goal - maneuver.offset
            let length = simd_length(difference)
            let change = length > 0 ? difference * min(1,step/length) : .zero
            let candidate = oldBase + maneuver.offset + change
            let move = safe(old.point,candidate)
            if move { maneuver.offset += change }
            commuteDelay[id] = (delay + step).truncatingRemainder(dividingBy:720)
            pose = held(oldBase+maneuver.offset)
            if simd_distance_squared(maneuver.offset,goal) < 0.000001 {
              if maneuver.phase == .movingAside { maneuver.phase = .passing }
              else { passing.removeValue(forKey:id) }
            }
          case .passing:
            let candidate = pose.point + maneuver.offset
            if safe(old.point,candidate), clearPassing(candidate,pose.point,id) {
              pose = HouseholdRoutine.Pose(point:candidate,heading:pose.heading,speed:pose.speed,
                                            cycle:pose.cycle,activity:pose.activity)
              if player == nil || simd_dot((player ?? candidate)-candidate,direction) < -0.75
                  || simd_distance_squared(player ?? candidate,candidate) > 2.3*2.3 {
                maneuver.phase = .returning
              }
            } else {
              commuteDelay[id] = (delay + step).truncatingRemainder(dividingBy:720)
              pose = held(old.point)
              // Rejoin before a wall or blocked shoulder traps an offset actor.
              // Wait only while the player prevents returning to the lane.
              if player == nil || simd_distance_squared(player ?? oldBase,oldBase) > 1.15*1.15 {
                maneuver.phase = .returning
              }
            }
          }
          if maneuver.phase != .returning || simd_length_squared(maneuver.offset) > 0.000001 {
            passing[id] = maneuver
          }
        }
      }
      // A walking neighbour can reach the side of a stopped car. Hold the
      // schedule on first contact, but allow an existing overlap to clear.
      if !traffic.isEmpty, let old = previous[id], step > 0 && step <= 0.1,
         simd_distance_squared(old.point,pose.point) <= 4*step*step,
         traffic.contains(where:{ $0.covers(pose.point,radius:0.34) && !$0.covers(old.point,radius:0.34) }) {
        commuteDelay[id] = (delay + step).truncatingRemainder(dividingBy:720)
        pose = HouseholdRoutine.Pose(point:old.point,heading:old.heading,speed:0,
                                     cycle:old.cycle,activity:old.activity)
      }
      if let player, let old = previous[id], step > 0, step.isFinite, passing[id] == nil {
        let before = simd_distance_squared(old.point, player)
        let after = simd_distance_squared(pose.point, player)
        let movement = simd_distance(old.point, pose.point)
        // Ignore discontinuous clock seeds or revisits: they are not physical
        // steps. Existing overlaps can always separate rather than deadlock.
        if movement > 0.000001 && movement <= step * 2,
           after < 0.62 * 0.62 && after < before {
          commuteDelay[id] = (delay + step).truncatingRemainder(dividingBy: 720)
          pose = HouseholdRoutine.Pose(point:old.point, heading:old.heading, speed:0,
                                       cycle:old.cycle, activity:old.activity)
        }
      }
      // Keep a visible commuter's feet in phase across lateral and forward
      // steps. The timetable alone has no distance for the detour.
      if id.hasPrefix("regional."), let old = previous[id], pose.speed > 0,
         pose.activity == old.activity, step > 0, step <= 0.1 {
        let travelled = simd_distance(old.point,pose.point)
        if travelled <= step * 2 {
          pose.cycle = (old.cycle + travelled / routine.walkCycleDistance).truncatingRemainder(dividingBy:1)
        }
      }
      if routine.person.usesTeaPerformance { devAtWork = pose.activity == .atWork }
      let distance = simd_distance_squared(observer,pose.point)
      let indoor = pose.activity == .atHome || pose.activity == .atWork || pose.activity == .atErrand
      if distance <= (indoor ? 32*32 : 65*65) {
        local.append(Actor(routine:routine,pose:pose,homeName:resident.homeName,destinationName:resident.destinationName))
      } else {
        passing.removeValue(forKey:id)
      }
    }
  }
}
