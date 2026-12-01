import AegisCore
import MonsoonWorld
import simd

/// Opt-in reproducible household study. Time and initial location are seeded;
/// threshold crossings and greetings use the ordinary controller and E input.
enum HouseholdSurvey {
  struct Failure: Error, CustomStringConvertible { let description: String }

  static func run(_ layout: StreetLayout, sample: (QuarterSession, String) throws -> Void) throws {
    guard let worker = HouseholdLife.cityResidents.first(where: { $0.routine.person.id == "aarti" }),
      let home = CityInteriors.rooms.first(where: { $0.id == worker.routine.family.address }),
      let shop = CityInteriors.rooms.first(where: { $0.id == worker.routine.person.workplace }),
      let homeAddress = CityAddresses.all.first(where: { $0.id == home.id }),
      let shopAddress = CityAddresses.all.first(where: { $0.id == shop.id }),
      let shopper = shop.shopper, let seller = shop.seller else { throw Failure(description: "survey worker or room unavailable") }
    let routine = worker.routine
    func time(_ activity: HouseholdRoutine.Activity) throws -> Float {
      for i in 0..<2880 {
        let t = Float(i) * 0.25
        if routine.pose(daylightSeconds: t).activity == activity,
          routine.pose(daylightSeconds: (t + 20).truncatingRemainder(dividingBy: 720)).activity == activity { return t }
      }
      throw Failure(description: "worker never reaches \(activity)")
    }
    // Select the worker on an actual outdoor route segment, away from facades.
    // Early samples of a commute can still be inside the home or workplace.
    func streetTime(_ activity: HouseholdRoutine.Activity) throws -> Float {
      for i in 0..<2880 {
        let t = Float(i) * 0.25
        let pose = routine.pose(daylightSeconds: t)
        guard pose.activity == activity,
          !layout.buildings.contains(where: { $0.contains(pose.point, margin: 1.5) }) else { continue }
        return t
      }
      throw Failure(description: "no outdoor route segment for \(activity)")
    }
    func streetObserver(_ pose: HouseholdRoutine.Pose, _ clock: Float) throws -> QuarterSession {
      let offsets: [SIMD2<Float>] = [[2.2, 0], [-2.2, 0], [0, 2.2], [0, -2.2]]
      guard let position = offsets.map({ pose.point + $0 }).first(where: { p in
        layout.footprint.contains(p, margin: -0.5)
          && !layout.pedestrianObstacles.contains(where: { $0.contains(p, margin: 0.5) })
      }) else { throw Failure(description: "no clear outdoor viewpoint") }
      var state = seeded(position, clock)
      let d = pose.point - position
      state.yaw = atan2(d.x, -d.y) + 0.26
      state.facing = state.yaw
      return state
    }
    func seeded(_ point: SIMD2<Float>, _ clock: Float) -> QuarterSession {
      var s = QuarterSession(layout)
      s.scene.player.position = point
      s.daylightSeconds = clock
      s.weather = QuarterWeather()
      s.advance(StreetSimulation.fixedStep)
      return s
    }
    func walk(_ s: inout QuarterSession, to target: SIMD2<Float>) throws {
      s.input.key(13, pressed: true)
      for _ in 0..<1000 {
        let d = target - s.scene.player.position
        if simd_length(d) < 0.13 { break }
        let heading = atan2(d.x, -d.y)
        s.look(dx: atan2(sin(heading-s.yaw), cos(heading-s.yaw))/0.0028, dy: 0)
        s.advance(StreetSimulation.fixedStep)
      }
      s.input.key(13, pressed: false)
      guard simd_distance(s.scene.player.position, target) < 0.20 else {
        throw Failure(description: "walking blocked at \(s.scene.player.position) toward \(target)")
      }
    }
    let homeTime = try time(.atHome)
    var visitor = seeded(homeAddress.approach, homeTime)
    try walk(&visitor, to: home.entry)
    try sample(visitor, "household-home-threshold")
    try walk(&visitor, to: home.aisle)
    guard visitor.householdLife.local.contains(where: { $0.routine.person.id == routine.person.id && $0.pose.activity == .atHome }) else {
      throw Failure(description: "worker missing at home")
    }
    try sample(visitor, "household-home-family")
    try walk(&visitor, to: homeAddress.approach)
    let outTime = try streetTime(.goingToWork)
    let outPose = routine.pose(daylightSeconds: outTime)
    let street = try streetObserver(outPose, outTime)
    guard street.householdLife.local.contains(where: { $0.routine.person.id == routine.person.id && $0.pose.activity == .goingToWork }) else {
      throw Failure(description: "worker missing on commute")
    }
    try sample(street, "household-worker-commute")
    let workTime = try time(.atWork)
    var customer = seeded(shopAddress.approach, workTime)
    try walk(&customer, to: shop.entry)
    try sample(customer, "household-shop-threshold")
    try walk(&customer, to: shopper)
    try walk(&customer, to: shopper + simd_normalize(seller-shopper) * 0.30)
    guard case .greetHousehold(let id, _) = customer.interaction, id == routine.person.id else {
      throw Failure(description: "seller greeting unavailable: \(customer.interaction) at \(customer.scene.player.position), actor \(customer.householdLife.local.filter { $0.routine.person.id == routine.person.id }.map { "\($0.pose.activity):\($0.pose.point)" }), clock \(customer.daylightSeconds)")
    }
    // Seed a separate observer just beyond the nearest exterior wall. This
    // must never expose the seller interaction through the closed wall.
    let bounds = shop.interior.bounds
    let outsidePoints: [SIMD2<Float>] = [
      [bounds.lower.x - 0.08, seller.y], [bounds.upper.x + 0.08, seller.y],
      [seller.x, bounds.lower.y - 0.08], [seller.x, bounds.upper.y + 0.08],
    ]
    let outsidePoint = outsidePoints.min { simd_distance_squared($0, seller) < simd_distance_squared($1, seller) }!
    let outside = seeded(outsidePoint, workTime)
    if case .greetHousehold(let outsideID, _) = outside.interaction, outsideID == routine.person.id {
      throw Failure(description: "seller greeting visible through wall")
    }
    customer.input.key(14, pressed: true); customer.advance(StreetSimulation.fixedStep)
    customer.input.key(14, pressed: false)
    guard customer.event.contains(routine.person.name) else { throw Failure(description: "seller greeting not delivered") }
    customer.yaw += 0.26
    try sample(customer, "household-worker-at-counter")
    let backTime = try streetTime(.goingHome)
    let back = routine.pose(daylightSeconds: backTime)
    let returning = try streetObserver(back, backTime)
    try sample(returning, "household-worker-returning")
    var revisit = visitor
    revisit.scene.player.position = homeAddress.approach + [2000, 2000]
    revisit.daylightSeconds = homeTime
    revisit.advance(StreetSimulation.fixedStep)
    guard !revisit.householdLife.local.contains(where: { $0.routine.person.id == routine.person.id }) else {
      throw Failure(description: "far-away worker retained")
    }
    revisit.scene.player.position = home.aisle
    revisit.advance(StreetSimulation.fixedStep)
    guard revisit.householdLife.local.contains(where: { $0.routine.person.id == routine.person.id && $0.pose.activity == .atHome }) else {
      throw Failure(description: "worker missing after revisit")
    }
    try sample(revisit, "household-worker-revisit")
  }
}
