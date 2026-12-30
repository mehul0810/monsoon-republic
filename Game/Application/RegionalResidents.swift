import AegisCore
import MonsoonWorld
import simd

struct RegionalResident {
  let name: String
  let age: Int
  let wetPace: Float
  let wetReply, job, goal, reply: String
  let start, end: SIMD2<Float>
  let speed, dwell, phase, patience, eyeHeight: Float
  /// Both endpoints lie on the same accessible apron or field margin.
  static let roster: [Self] = [
    .init(name:RegionalLead.idris.rawValue,age:RegionalLead.idris.age,wetPace:1,
          wetReply:"I watch the slick boards when the rain comes in.",
          job:"Harbour rigger",goal:"Inspect the quay bollards",reply:"The next launch ties up here at slack water.",start:[2144,383],end:[2160,383],speed:1.13,dwell:7,phase:2,patience:1.3,eyeHeight:1.654),
    .init(name:"Elena",age:28,wetPace:1.09,
          wetReply:"I need to get my sketches under cover before the ink runs.",
          job:"Textile designer",goal:"Sketch the old courtyard frontage",reply:"See how the lintel shades the cloth? That's the colour I'm after.",start:[-2144,-1156],end:[-2128,-1156],speed:0.86,dwell:10,phase:12,patience:3.3,eyeHeight:1.579),
    .init(name:"Mahesh",age:47,wetPace:0.84,
          wetReply:"The wet stone shows where the old mortar has split.",
          job:"Stone craftsperson",goal:"Inspect the Sangam lodge masonry",reply:"You can still see the chisel marks below the coping.",start:[-1351,-1360],end:[-1351,-1348],speed:0.76,dwell:11,phase:1.2,patience:2.8,eyeHeight:1.623),
    .init(name:"Lin",age:22,wetPace:1.14,
          wetReply:"If I miss this train I'll be waiting in the rain all evening.",
          job:"Rail commuter",goal:"Check the platform entrance",reply:"I'm waiting for the coast train. It'll be along shortly.",start:[697,-1251],end:[717,-1251],speed:1.22,dwell:14,phase:21,patience:1.8,eyeHeight:1.421),
    .init(name:"Bisi",age:34,wetPace:0.89,
          wetReply:"If that drain clogs again the seedlings will wash away.",
          job:"Terrace grower",goal:"Walk the terrace boundary",reply:"The lower field gets the first water. I check its edge each morning.",start:[898,-1303],end:[916,-1303],speed:0.93,dwell:8,phase:7,patience:3.1,eyeHeight:1.554),
    .init(name:"Omar",age:38,wetPace:0.8,
          wetReply:"Take the lower track. The shale gets loose in this weather.",
          job:"Mountain guide",goal:"Check the pass approach",reply:"The marked road is clear. The high ridge is much steeper.",start:[1839,-2150],end:[1853,-2149],speed:1.04,dwell:9,phase:16,patience:2.4,eyeHeight:1.757),
    .init(name:"Sofia",age:44,wetPace:0.91,
          wetReply:"I mark the waterline after every shower. Look at the far bank.",
          job:"Estuary field observer",goal:"Check the western bridge approach",reply:"Watch the waterline beneath the bridge. It changes through the day.",start:[-1988,-677],end:[-2000,-677],speed:0.82,dwell:12,phase:3,patience:3.4,eyeHeight:1.524)
  ]
  // In the bundled walk clips, twice the fore-aft sole excursion is
  // approximately 0.98 times eye height across these seven actor meshes.
  var walkCycleDistance: Float { 0.98 * eyeHeight }

  struct Pose { var position:SIMD2<Float>;var heading,pace,cycle:Float; var turn:Float=0; var velocity = SIMD2<Float>.zero }
  func scheduled(_ seconds: Float) -> Pose {
    Self.walk(seconds, start:start, end:end, speed:speed, dwell:dwell, phase:phase,
              walkCycleDistance:walkCycleDistance)
  }

  static func walk(_ seconds: Float, start: SIMD2<Float>, end: SIMD2<Float>, speed: Float,
                   dwell: Float, phase: Float, walkCycleDistance: Float) -> Pose {
    let path = end - start
    let distance = simd_length(path)
    let duration = distance / speed
    let half = duration + dwell
    let remainder = (seconds + phase).truncatingRemainder(dividingBy: 2 * half)
    let time = remainder < 0 ? remainder + 2 * half : remainder
    let outbound = time < half
    let leg = outbound ? time : time - half
    let direction = (outbound ? path : -path) / distance
    let heading = atan2(direction.x, -direction.y)
    let origin = outbound ? start : end

    // Integrate a linear speed ramp at each end of the walk. Normalization
    // preserves the timetable, and the gait clock advances by distance walked.
    let ramp = min(0.48, duration * 0.25)
    let cruise = distance / (duration - ramp)
    if leg < duration {
      let remaining = duration - leg
      let pace = min(1, min(leg, remaining) / ramp)
      let travelled: Float
      if leg < ramp { travelled = 0.5 * cruise * leg * pace }
      else if remaining < ramp { travelled = distance - 0.5 * cruise * remaining * pace }
      else { travelled = cruise * (leg - 0.5 * ramp) }
      return Pose(position: origin + direction * travelled, heading: heading,
                  pace: pace, cycle: travelled / walkCycleDistance, velocity: direction * cruise * pace)
    }

    // Before departing, take two short steps through the turn on the spot.
    // The reduced stride fades into idle at both ends of the pivot.
    let turnTime = min(1.3, dwell)
    let turn = min(1, max(0, (leg - (half - turnTime)) / turnTime))
    let eased = turn * turn * (3 - 2 * turn)
    let step = sin(.pi * turn)
    return Pose(position: outbound ? end : start,
                heading: heading + (outbound ? 1 : -1) * .pi * eased,
                pace: 0.46 * step * step, cycle: distance / walkCycleDistance + turn,
                turn: step * step)
  }
}

struct RegionalLife {
  var market = MarketLife()
  struct Encounter {
    var delay:Float=0, pause:Float=0, cooldown:Float=0, crowded:Float=0
    var facing: Float?
    private(set) var shelteredRouteTime: Float?

    // The quay roof covers the end of the inspection route. Let the worker
    // finish the normal turnaround, then hold his clock at departure. Use
    // separate entry and exit thresholds so passing showers don't cause jitter.
    mutating func shelter(_ resident: RegionalResident, time: Float, dt: Float, bias: Float) {
      if let held = shelteredRouteTime {
        delay = time - held
        if bias <= 0.30 { shelteredRouteTime = nil }
        return
      }
      guard bias >= 0.55, time >= pause, dt > 0 else { return }
      let half = simd_distance(resident.start,resident.end)/resident.speed + resident.dwell
      let route = time - delay
      let sinceDeparture = (route + resident.phase).truncatingRemainder(dividingBy:2*half) - half
      guard sinceDeparture >= 0, sinceDeparture <= dt + 0.0001 else { return }
      shelteredRouteTime = route - sinceDeparture
      delay += sinceDeparture
    }
  }
  struct Local { let index:Int; var pose:RegionalResident.Pose; var surveyOverride = false }
  private(set) var local: [Local] = []
  private(set) var encounters=Array(repeating:Encounter(),count:RegionalResident.roster.count)
  var eligible: Int?

  /// QA-only pose input for capturing the source-derived regional animation tiers.
  /// This changes one in-memory preview pose and never advances the actor route.
  @discardableResult mutating func setPhotoCastSurveyMotion(index: Int, speed: Float,
                                                             turn: Float, cycle: Float) -> Bool {
    guard speed.isFinite, (0...4.2).contains(speed), turn.isFinite, (0...1).contains(turn),
          cycle.isFinite, cycle >= 0, let item = local.firstIndex(where: { $0.index == index }) else { return false }
    var pose = local[item].pose
    pose.pace = speed > 0 ? 1 : 0
    pose.velocity = SIMD2(sin(pose.heading), -cos(pose.heading)) * speed
    pose.turn = turn
    pose.cycle = cycle
    local[item].pose = pose
    local[item].surveyOverride = true
    return true
  }
  mutating func tick(_ dt:Float, time:Float, observer:SIMD2<Float>, onFoot:Bool, blockers:[Bounds],
                     weather: WeatherConsequenceState = .clear, live: Bool = false) -> String? {
    local.removeAll(keepingCapacity:true)
    eligible=nil
    var closest:Float=1.9, line:String?
    for (i,r) in RegionalResident.roster.enumerated() {
      // Keep the timetable consistent even when the harbour is streamed out.
      let alreadyHeld = encounters[i].shelteredRouteTime != nil
      if SagarWorkShelter.roof.contains(r.end) {
        encounters[i].shelter(r,time:time,dt:dt,bias:weather.npcShelterBias)
      }
      // Integrate the route clock even outside the active set. The rigger's
      // inspection and handoff use the separate sheltered-departure rule above.
      let rate: Float = live && time >= encounters[i].pause
        ? 1 + (r.wetPace - 1) * weather.rainIntensity : 1
      encounters[i].delay += (1 - rate) * dt
      guard simd_distance_squared(observer,r.start)<100*100 else {
        // A greeting can overlap departure even when the player leaves.
        if !alreadyHeld && time < encounters[i].pause { encounters[i].delay += dt }
        encounters[i].facing = nil
        continue
      }
      var e=encounters[i]
      var p=r.scheduled(time-e.delay)
      p.velocity *= rate
      let v=observer-p.position,d=simd_length(v)
      let seen=onFoot && d<3 && d>0.01 && simd_dot(v,[sin(p.heading),-cos(p.heading)]) >= -0.37*d &&
        FollowCamera.clearDistance(from:p.position,toward:observer,blockers:blockers,padding:0.035)>=d-0.015
      e.crowded = seen && d<1.15 ? min(8,e.crowded+dt) : max(0,e.crowded-2*dt)
      if seen && e.crowded>r.patience && time>e.cooldown {
        e.pause=time+1.2;e.cooldown=time+13;e.crowded=0
        line="\(r.name): Could you leave the path clear?"
      }
      if let held = e.shelteredRouteTime {
        p = r.scheduled(held)
        p.position = r.end
        p.velocity = .zero
        p.pace = 0
        if time < e.pause && seen { p.heading=atan2(v.x,-v.y) }
      } else if time<e.pause {
        // The weather clock already accounted for the release tick.
        if !alreadyHeld { e.delay += dt * rate }
        p=r.scheduled(time-e.delay)
        p.pace=0
        p.velocity = .zero
        if seen { p.heading=atan2(v.x,-v.y) }
      }
      if let previous = e.facing {
        let delta = atan2(sin(p.heading-previous), cos(p.heading-previous))
        let limit = min(0.1,max(0,dt)) * 3.8
        p.heading = previous + min(limit,max(-limit,delta))
      }
      e.facing = p.heading
      if seen && d<closest && time>=e.cooldown { eligible=i;closest=d }
      encounters[i]=e
      local.append(Local(index:i,pose:p))
    }
    return line
  }
  mutating func takeChai(at time: Float) {
    eligible = nil
    encounters[0].pause = max(encounters[0].pause,time+ChaiExchange.end+0.12)
    encounters[0].crowded = 0
    encounters[0].cooldown = encounters[0].pause
  }

  mutating func allowChaiRetry(at time: Float) {
    encounters[0].cooldown = time
    encounters[0].crowded = 0
  }

  mutating func stepToChai(_ handoff: ChaiExchange, time: Float, dt: Float) {
    let age = time-handoff.started
    guard (0...ChaiExchange.end).contains(age), dt > 0,
          let index = local.firstIndex(where: { $0.index == 0 }) else { return }
    let distance = handoff.offset(at:age)
    let speed = (distance-handoff.offset(at:age-dt))/dt
    var p = local[index].pose
    p.position = handoff.customer - handoff.direction*distance
    p.velocity = -handoff.direction*speed
    p.pace = min(1,abs(speed)/1.14)
    local[index].pose = p
  }

  mutating func greet(_ i:Int,time:Float,rain:Float = 0)->String {
    let r=RegionalResident.roster[i]
    let busy=r.patience<2 && r.scheduled(time-encounters[i].delay).pace>0.5
    encounters[i].pause=time+(busy ? 1.2:3.6)
    encounters[i].cooldown=time+11
    eligible=nil
    if encounters[i].shelteredRouteTime != nil {
      return r.name + ": I'll finish checking the bollards when this rain lets up."
    }
    if rain > 0.35 { return r.name + ": " + r.wetReply }
    return r.name+": "+(busy ? "Hello! I have to keep moving." : r.reply)
  }
}
