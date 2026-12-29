import AegisCore
import MonsoonWorld
import simd

/// Left-hand traffic follows continuous loops between Varsha's avenue and
/// the two 122 m ring roads. Distances stay in metres through all four turns.
enum CityCircuit {
  static let inner: Float = 3.65
  static let outer: Float = 120.1
  static let end: Float = 175.25
  static let radius: Float = 5.6
  static let bend: Float = .pi/2*radius
  static let long = 2*(end-radius)
  static let short = outer-inner-2*radius
  static let length = 2*(long+short+2*bend)

  struct Sample {
    let pose: Pose
    let straight: Float
    let turn: Bool
  }

  static func sample(_ distance: Float, side: Float) -> Sample {
    let s = distance.truncatingRemainder(dividingBy:length)
    let front = end-radius
    func spot(_ x: Float, _ z: Float, _ heading: Float, _ left: Float = 0) -> Sample {
      Sample(pose:Pose(position:[side*x,side*z],heading:heading+(side < 0 ? .pi : 0)),
             straight:left,turn:left == 0)
    }
    func curve(_ x: Float, _ z: Float, _ start: Float, _ t: Float) -> Sample {
      let yaw = start-t/radius
      return spot(x+radius*cos(yaw),z+radius*sin(yaw),yaw)
    }
    var t = s
    if t < long { return spot(inner,t-front,.pi,long-t) }
    t -= long
    if t < bend { return curve(inner+radius,front,.pi,t) }
    t -= bend
    if t < short { return spot(inner+radius+t,end,.pi/2,short-t) }
    t -= short
    if t < bend { return curve(outer-radius,front,.pi/2,t) }
    t -= bend
    if t < long { return spot(outer,front-t,0,long-t) }
    t -= long
    if t < bend { return curve(outer-radius,-front,0,t) }
    t -= bend
    if t < short { return spot(outer-radius-t,-end,-.pi/2,short-t) }
    t -= short
    return curve(inner+radius,-front,-.pi/2,t)
  }

  static func extent(_ forward: SIMD2<Float>) -> SIMD2<Float> {
    let f = abs(forward)
    return f*2.2 + SIMD2(f.y,f.x)*0.92
  }
}

extension CityCircuit {
  // Paired offsets on the opposing loops. Append new shifts so the original
  // drivers keep their identities, paint and starting positions.
  private static let starts: [Float] = [101,148,192,233,415,481,698,746,555,613,868,894]
  static var commuterCount: Int { starts.count }

  static func commuters() -> [AvenueLife.Car] {
    return starts.enumerated().map { i, s in
      let side: Float = i.isMultiple(of:2) ? 1 : -1
      let lane = sample(s,side:side)
      var car = AvenueLife.Car(position:lane.pose.position,direction:side)
      car.progress = s
      car.yaw = lane.pose.heading
      car.speed = lane.turn ? 3.1 : 5.3
      return car
    }
  }

  static func step(_ cars: inout [AvenueLife.Car], dt: Float, scene: SceneSnapshot,
                   walkers: [SIMD2<Float>], rain: Float, sweep: Bounds? = nil) {
    let previous = cars
    let carHalf = extent(scene.car.forward)
    for i in previous.indices {
      var car = previous[i]
      guard let progress = car.progress else { continue }
      let here = sample(progress,side:car.direction)
      var gap: Float = 36
      var leadSpeed: Float = 0
      for leader in previous where leader.direction == car.direction {
        guard let at = leader.progress, at != progress else { continue }
        let separation = (at > progress ? at-progress : length-progress+at) - 4.6
        if separation < gap { gap = separation; leadSpeed = leader.speed }
      }
      // Search ahead along the actual bend, not an infinite tangent. Only
      // residents within the braking horizon need a path query. The extra
      // half metre covers the interval between consecutive one-metre probes.
      func yield(to point: SIMD2<Float>, half: SIMD2<Float>) {
        let delta = point-car.position
        guard simd_length_squared(delta) < 41*41 else { return }
        if here.straight > 36 {
          let f = here.pose.forward, side = SIMD2(-f.y,f.x)
          let along = simd_dot(delta,f)
          guard along >= 0, abs(simd_dot(delta,side)) < 1.05+simd_dot(half,abs(side)) else { return }
          let space = along-2.2-simd_dot(half,abs(f))
          if space < gap { gap = space; leadSpeed = 0 }
          return
        }
        for metre in 0...36 where Float(metre) <= gap {
          let ahead = sample(progress+Float(metre),side:car.direction).pose
          let check = abs(ahead.position-point)
          let bounds = extent(ahead.forward)+half+SIMD2(repeating:0.25)
          if check.x < bounds.x && check.y < bounds.y {
            gap = Float(metre)-0.5
            leadSpeed = 0
            break
          }
        }
      }
      yield(to:scene.car.position,half:carHalf)
      if !scene.driving { yield(to:scene.player.position,half:[0.44,0.44]) }
      if let sweep { yield(to:(sweep.lower+sweep.upper)*0.5,half:(sweep.upper-sweep.lower)*0.5) }
      for person in walkers.prefix(80) { yield(to:person,half:[0.44,0.44]) }
      let cruise = (7.6+Float(i%4)*0.54)*(1-0.28*rain)
      let desired = min(cruise,sqrt(10+3.0*max(0,here.straight-1.8)))
      let acceleration = Float(TrafficNetwork.idmAcceleration(
        speed:Double(car.speed), desiredSpeed:Double(desired),
        gapMeters:gap < 36 ? Double(gap) : nil,leadSpeed:Double(leadSpeed),
        maxAccel:1.85,comfortDecel:2.6,minGap:1.4,headwaySeconds:1.35))
      car.braking = acceleration < -0.6 || gap < 1.7
      car.speed = min(max(0,car.speed+acceleration*dt),max(0,gap-0.18)/dt)
      let travelled = car.speed*dt
      let next = (progress+travelled).truncatingRemainder(dividingBy:length)
      let path = sample(next,side:car.direction)
      car.progress = next
      car.position = path.pose.position
      car.yaw = path.pose.heading
      let lock: Float = path.turn ? -atan(QuarterSession.axle/radius) : 0
      car.steering += max(-2.1*dt,min(2.1*dt,lock-car.steering))
      car.wheel = (car.wheel+travelled/QuarterSession.tire).truncatingRemainder(dividingBy:2 * .pi)
      cars[i] = car
    }
  }
}

extension CityCircuit {
  private static let workers = ["lin","elena","omar","sofia","mahesh","bisi","mei","ritu"]
  private static let paint: [V3] = [
    [0.61,0.78,1.00],[1,0.58,0.42],[0.92,0.93,0.98],[0.48,0.83,0.64],
    [0.97,0.78,0.47],[0.69,0.58,0.81],[0.81,0.75,0.64],[0.46,0.56,0.74]
  ]
  static func driver(_ index: Int) -> String { workers[index%workers.count] }
  static func finish(_ index: Int) -> V3 { paint[index%paint.count] }
}

extension CityCircuit {
  /// Cover the whole transfer, including the walk around the rear bumper,
  /// even after control switches to the driver's seat. The swept door and
  /// foot placement are both relative to the same right-hand drive cabin.
  static func doorSweep(car: Pose, outside: SIMD2<Float>) -> Bounds {
    let f = car.forward, side = SIMD2(-f.y,f.x)
    let offset = outside-car.position
    let start = SIMD2(simd_dot(offset,side),-simd_dot(offset,f))
    let grip = DriverEntry.swungHandle(1.06)
    let lo = simd_min(start,[DriverEntry.seat.x,DriverEntry.hinge.z]) - SIMD2(repeating:0.34)
    let hi = simd_max(start,[max(1.51,grip.x),0.74]) + SIMD2(repeating:0.34)
    let local = (lo+hi)*0.5, extent = (hi-lo)*0.5
    let center = car.position + side*local.x - f*local.y
    let half = abs(side)*extent.x + abs(f)*extent.y
    return Bounds(center-half,center+half)
  }
}

extension AvenueLife {
  func blockingTransfer(car: Pose, outside: SIMD2<Float>) -> Bool {
    guard isRegional else { return false }
    let sweep = CityCircuit.doorSweep(car:car,outside:outside)
    return blocked((sweep.lower+sweep.upper)*0.5,half:(sweep.upper-sweep.lower)*0.5)
  }

  /// Preserve high chase and overhead views. Only cars within reach of
  /// the existing camera arm can shorten it, and only for this frame.
  func trafficEye(anchor: SIMD2<Float>, target: V3, eye: V3, blockers: [Bounds]) -> V3 {
    guard isRegional, simd_length_squared(eye-target)>0.0001 else { return eye }
    let reach = simd_distance(eye,target)+3
    let volumes = cars.compactMap { car -> CameraOccluders.Volume? in
      guard simd_distance_squared(anchor,car.position) < reach*reach else { return nil }
      let h = car.half, p = car.position
      return .init(lower:[p.x-h.x,0.036,p.y-h.y],upper:[p.x+h.x,1.56,p.y+h.y])
    }
    guard !volumes.isEmpty, let occluders = CameraOccluders(volumes) else { return eye }
    return FollowCamera.clearEye(anchor:anchor,target:target,eye:eye,
                                  blockers:blockers,occluders:occluders)
  }
}
