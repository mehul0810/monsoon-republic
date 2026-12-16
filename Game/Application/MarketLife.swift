import AegisCore
import MonsoonWorld
import simd

/// Local background actors, separate from named residents and greeting state.
struct MarketLife {
  typealias Point = SIMD2<Float>
  struct Errand {
    let mesh: Int
    let start, end: Point
    let speed, dwell, phase: Float
    func pose(_ seconds: Float) -> RegionalResident.Pose {
      RegionalResident.walk(seconds, start:start, end:end, speed:speed, dwell:dwell,
        phase:phase, walkCycleDistance:RegionalResident.roster[mesh].walkCycleDistance)
    }

    // Only the two window-side shoppers stop to look into the displays.
    // Keep the authored stop, idle and departure times and the distance clock.
    func browsingPose(_ seconds: Float) -> RegionalResident.Pose {
      var result = pose(seconds)
      guard start.y < 283 else { return result }
      let distance = simd_distance(start,end)
      let duration = distance/speed
      let half = duration+dwell
      let time = (seconds+phase).truncatingRemainder(dividingBy:2*half)
      let outbound = time < half
      let stopped = (outbound ? time : time-half)-duration
      guard stopped >= 0 else { return result }

      // Both stops face the windows to the north across the pavement.
      let incoming: Float = ((end.x > start.x) == outbound) ? .pi/2 : -.pi/2
      let enter = min(1,stopped/1.1)
      let leave = max(0,min(1,(stopped-dwell+1.1)/1.1))
      func ease(_ t: Float) -> Float { t*t*(3-2*t) }
      result.heading = incoming*(1-ease(enter)-ease(leave))
      let pivot = sin(.pi*(enter+leave))
      result.turn = pivot*pivot
      result.pace = 0.37*result.turn
      result.cycle = distance/RegionalResident.roster[mesh].walkCycleDistance + (enter+leave)*0.5
      return result
    }
  }
  // Leave a clear walking lane through the middle of the arcade.
  static let errands = [
    Errand(mesh:1,start:[1141,281.25],end:[1181,281.25],speed:0.93,dwell:6,phase:23),
    Errand(mesh:4,start:[1181,284.75],end:[1141,284.75],speed:1.14,dwell:4,phase:6),
    Errand(mesh:2,start:[1226,281.25],end:[1186,281.25],speed:1.07,dwell:8,phase:33),
    Errand(mesh:6,start:[1186,284.75],end:[1226,284.75],speed:0.83,dwell:5,phase:14)
  ]

  struct Car {
    static let straight: Float = 94, radius: Float = 5
    static let halfLap = straight + radius * .pi
    var distance: Float = 34
    var wheel: Float = 0, speed: Float = 3.8
    var braking = false

    // The second half is the first reflected through the loop centre.
    static func route(_ distance: Float) -> (position:Point, forward:Point) {
      let d = distance.truncatingRemainder(dividingBy:2*halfLap)
      let s: Float = d < halfLap ? 1 : -1
      let t = d < halfLap ? d : d-halfLap
      let angle = max(0,t-straight)/radius
      let forward = Point(cos(angle),sin(angle))*s
      let x = min(t,straight)-straight/2 + radius*sin(angle)
      return (Point(1184,297)+Point(x,-radius*cos(angle))*s,forward)
    }

    static func extent(_ f: Point) -> Point { abs(f)*2.2 + abs(Point(-f.y,f.x))*0.94 }

    // Ease down over the final eight metres and hold a constant speed
    // through both tight bends. The normal acceleration limit handles exit.
    var curveSpeed: Float {
      let remaining = Self.straight-distance.truncatingRemainder(dividingBy:Self.halfLap)
      let t = min(1,max(0,remaining/8))
      return 2.1+1.7*t*t*(3-2*t)
    }

    var transform: simd_float4x4 {
      let (p,f) = Self.route(distance), side = Point(-f.y,f.x)
      func ground(_ q: Point) -> SIMD3<Float> { [q.x,RegionalAtlas.surface(q),q.y] }
      let a = ground(p+f*1.26), b = ground(p-f*1.26)
      let l = ground(p-side*0.793), r = ground(p+side*0.793)
      let z = simd_normalize(b-a), y = simd_normalize(simd_cross(z,r-l))
      let x = simd_cross(y,z)
      return simd_float4x4(columns:(SIMD4(x,0),SIMD4(y,0),SIMD4(z,0),SIMD4((a+b+l+r)/4,1)))
    }
  }

  private(set) var walkers: [RegionalLife.Local] = []
  private(set) var car: Car?
  private var clocks = Array(repeating:Float.zero,count:errands.count)

  private var rates = Array(repeating:Float(1),count:errands.count)

  static func overlaps(_ delta: Point, _ half: Point) -> Bool {
    abs(delta.x) < half.x && abs(delta.y) < half.y
  }

  func blocked(_ point: Point, half: Point) -> Bool {
    if let car {
      let (p,f) = Car.route(car.distance)
      if Self.overlaps(p-point,half+Car.extent(f)) { return true }
    }
    return walkers.contains { Self.overlaps($0.pose.position-point,half+Point(repeating:0.33)) }
  }

  mutating func step(_ dt: Float, scene: SceneSnapshot) {
    guard RegionalAtlas.CoastMarket.detailed, dt > 0, dt <= 0.1 else { return }
    walkers.removeAll(keepingCapacity:true)
    guard simd_distance_squared(scene.controlledPose.position,[1184,290]) < 160*160 else {
      car = nil
      return
    }
    let carHalf = Car.extent(scene.car.forward)
    func occupied(_ p: Point, half: Point) -> Bool {
      Self.overlaps(scene.car.position-p,half+carHalf) ||
        (!scene.driving && Self.overlaps(scene.player.position-p,half+Point(repeating:0.31)))
    }
    for (i,route) in Self.errands.enumerated() {
      if RegionalAtlas.CoastMarket.showcase {
        let current = route.browsingPose(clocks[i])
        // Reduce the gait clock as well as the blend weight. A pause never
        // advances the route under a planted foot or skips the next display.
        var target: Float = 1
        func yieldTo(_ point: Point, half: Point) {
          let delta = point-current.position
          guard abs(delta.y) < half.y+0.48, delta.x*current.velocity.x > 0 else { return }
          let gap = abs(delta.x)-half.x
          target = min(target,max(0,(gap-0.75)/0.9))
        }
        if !scene.driving { yieldTo(scene.player.position,half:Point(repeating:0.31)) }
        yieldTo(scene.car.position,half:carHalf)
        if target < 0.08 { target = 0 }
        rates[i] += min(dt*1.8,max(-dt*2.8,target-rates[i]))
        let advance = dt*rates[i]
        var next = route.browsingPose(clocks[i]+advance)
        if occupied(next.position,half:Point(repeating:0.35)) {
          // A save can put the observer on a spawn point. Wait to spawn
          // until there is space for the same shopper to continue.
          guard !occupied(current.position,half:Point(repeating:0.30)) else { continue }
          next = current
          rates[i] = 0
        } else { clocks[i] += advance }
        next.pace *= rates[i]
        next.velocity *= rates[i]
        walkers.append(.init(index:route.mesh,pose:next))
        continue
      }
      let next = route.pose(clocks[i]+dt)
      var pose = next
      if occupied(next.position,half:Point(repeating:0.5)) {
        pose = route.pose(clocks[i])
        guard !occupied(pose.position,half:Point(repeating:0.29)) else { continue }
        pose.velocity = .zero
        pose.pace = 0
      } else { clocks[i] += dt }
      walkers.append(.init(index:route.mesh,pose:pose))
    }

    var vehicle = car ?? Car()
    func conflict(_ distance: Float) -> Bool {
      let (p,f) = Car.route(distance)
      return occupied(p,half:Car.extent(f))
    }
    // A resumed save can already occupy the initial point. Defer spawning.
    if car == nil && conflict(vehicle.distance) { return }
    var target: Float = RegionalAtlas.CoastMarket.showcase ? vehicle.curveSpeed : 3.8
    for i in 1...12 {
      let lookahead = Float(i)*0.5
      if conflict(vehicle.distance+lookahead) {
        target = min(target,max(0,lookahead-1.25))
        break
      }
    }
    vehicle.braking = target < vehicle.speed || target == 0
    vehicle.speed += min(1.7*dt,max(-4*dt,target-vehicle.speed))
    let travel = vehicle.speed*dt
    if conflict(vehicle.distance+travel) {
      vehicle.speed = 0
      vehicle.braking = true
    } else {
      vehicle.distance = (vehicle.distance+travel).truncatingRemainder(dividingBy:2*Car.halfLap)
      vehicle.wheel = (vehicle.wheel+travel/QuarterSession.tire).truncatingRemainder(dividingBy:2 * .pi)
    }
    car = vehicle
  }
}
