import AegisCore
import MonsoonWorld
import simd

/// A seeded day lets the native survey observe the same resident on her way
/// to work, at the counter and back at her home. The shop visit uses movement
/// and interaction input through the normal game controller.
enum SangamShopSurvey {
  static func run(_ layout: StreetLayout,
                  sample: (QuarterSession, String, QuarterViewpoint?) throws -> Void) throws {
    let id = "regional.sangam.courtyard-07.meera"
    let shop = RegionalShops.sangam
    guard let resident = HouseholdLife.regionalResidents.first(where: { $0.routine.person.id == id }),
          let home = RegionalHomes.homes.first(where: { $0.id == resident.routine.family.address }),
          resident.routine.person.workplace == shop.id else {
      throw HouseholdSurvey.Failure(description: "Sangam seller or home is unavailable")
    }
    let routine = resident.routine
    func clock(_ activity: HouseholdRoutine.Activity, outdoors: Bool = false) throws -> Float {
      for tick in 0..<2880 {
        let time = Float(tick) * 0.25
        let pose = routine.pose(daylightSeconds: time)
        guard pose.activity == activity else { continue }
        if outdoors && layout.buildings.contains(where: { $0.contains(pose.point, margin: 2.0) }) { continue }
        return time
      }
      throw HouseholdSurvey.Failure(description: "Meera does not reach \(activity)")
    }
    func seeded(_ point: SIMD2<Float>, _ time: Float) -> QuarterSession {
      var state = QuarterSession(layout)
      state.scene.player.position = point
      state.daylightSeconds = time
      state.weather = QuarterWeather()
      state.advance(StreetSimulation.fixedStep)
      return state
    }
    func walk(_ state: inout QuarterSession, to target: SIMD2<Float>) throws {
      state.input.key(13, pressed: true)
      for _ in 0..<1200 {
        let delta = target - state.scene.player.position
        if simd_length(delta) < 0.12 { break }
        let heading = atan2(delta.x, -delta.y)
        state.look(dx: atan2(sin(heading-state.yaw), cos(heading-state.yaw))/0.0028, dy: 0)
        state.advance(StreetSimulation.fixedStep)
      }
      state.input.key(13, pressed: false)
      guard simd_distance(state.scene.player.position, target) < 0.20 else {
        throw HouseholdSurvey.Failure(description: "Sangam visit blocked at \(state.scene.player.position) toward \(target)")
      }
    }
    func assertActor(_ state: QuarterSession, _ activity: HouseholdRoutine.Activity) throws {
      guard state.householdLife.local.contains(where: { $0.routine.person.id == id && $0.pose.activity == activity }) else {
        throw HouseholdSurvey.Failure(description: "Meera missing at \(activity)")
      }
    }

    let walkingTime = try clock(.goingToWork, outdoors: true)
    let walkingPose = routine.pose(daylightSeconds: walkingTime)
    let offsets: [SIMD2<Float>] = [[3,0],[-3,0],[0,3],[0,-3]]
    guard let observer = offsets.map({ walkingPose.point + $0 }).first(where: { point in
      layout.footprint.contains(point, margin: -0.5)
        && !layout.pedestrianObstacles.contains(where: { $0.contains(point, margin: 0.5) })
    }) else { throw HouseholdSurvey.Failure(description: "No clear view of Meera's commute") }
    let walking = seeded(observer, walkingTime)
    try assertActor(walking, .goingToWork)
    let floor = QuarterSession.floor(at: walkingPose.point)
    let camera = QuarterViewpoint(eye: [observer.x, floor + 1.45, observer.y],
                                  target: [walkingPose.point.x, floor + 0.90, walkingPose.point.y])
    try sample(walking, "sangam-meera-walking", camera)

    let workTime = try clock(.atWork)
    var customer = seeded(home.aisle, workTime)
    guard let path = RegionalWalkingDirections.route(from: home.aisle, to: shop.outside),
          path.first == home.aisle, path.last == shop.outside, path.count > 2 else {
      throw HouseholdSurvey.Failure(description: "Missing directions from the Nair home to Sangam Provisions")
    }
    for point in path.dropFirst().dropLast() { try walk(&customer, to: point) }
    let doorway = shop.entry - customer.scene.player.position
    customer.yaw = atan2(doorway.x,-doorway.y)
    customer.facing = customer.yaw
    try sample(customer, "sangam-provisions-entrance", nil)
    try walk(&customer, to: shop.outside)
    try walk(&customer, to: shop.entry)
    guard shop.interior.bounds.contains(customer.scene.player.position) else {
      throw HouseholdSurvey.Failure(description: "Sangam shop threshold was not crossed")
    }
    try walk(&customer, to: shop.aisle)
    try walk(&customer, to: shop.shopper)
    try assertActor(customer, .atWork)
    guard case .greetHousehold(let found, _) = customer.interaction, found == id else {
      throw HouseholdSurvey.Failure(description: "Sangam seller greeting unavailable at \(customer.scene.player.position): \(customer.interaction)")
    }
    customer.input.key(14, pressed: true)
    customer.advance(StreetSimulation.fixedStep)
    customer.input.key(14, pressed: false)
    guard customer.event.contains("Meera"), customer.event.contains(shop.name) else {
      throw HouseholdSurvey.Failure(description: "Sangam seller greeting was not delivered")
    }
    try sample(customer, "sangam-meera-at-counter", nil)

    let visitorID = "regional.sangam.courtyard-07.venu"
    guard let errand = CityHouseholds.regionalErrands[visitorID], let shelf = shop.browsingPath.last else {
      throw HouseholdSurvey.Failure(description: "Missing Nair household's provisions errand")
    }
    var visit = seeded(shop.outside, errand.arrival-270+1)
    for point in shop.browsingPath.dropLast() { try walk(&visit,to:point) }
    try walk(&visit,to:shelf+[0,-1.2])
    try assertActor(visit,.atWork)
    guard case .greetHousehold(let shopperID,_) = visit.interaction, shopperID == visitorID else {
      throw HouseholdSurvey.Failure(description:"Venu was unavailable by the stocked shelves")
    }
    visit.input.key(14,pressed:true)
    visit.advance(StreetSimulation.fixedStep)
    visit.input.key(14,pressed:false)
    guard visit.event.contains(errand.activity) else {
      throw HouseholdSurvey.Failure(description:"Venu's provisions greeting was unavailable")
    }
    let center = (shop.seller+shelf)/2
    let viewpoint = QuarterViewpoint(
      eye:[shop.entry.x,shop.floorY+1.60,shop.entry.y-2.8],
      target:[center.x,shop.floorY+0.95,center.y])
    try sample(visit,"sangam-venu-shopping",viewpoint)

    let homeTime = (routine.closes + routine.duration - 270 + 1).truncatingRemainder(dividingBy: 720)
    guard routine.pose(daylightSeconds: homeTime).activity == .atHome else {
      throw HouseholdSurvey.Failure(description: "Meera does not return home after her shift")
    }
    var visitor = seeded(home.outside, homeTime)
    try walk(&visitor, to: home.entry)
    try walk(&visitor, to: home.aisle)
    try assertActor(visitor, .atHome)
    try sample(visitor, "sangam-meera-home", nil)

    // Keep camera and player fixed while the daylight and weather change.
    // The night state advances the controller once so residents reflect their
    // actual shift rather than remaining at their daytime positions.
    let indoorView = QuarterViewpoint(
      eye:[shop.entry.x+1.15,shop.floorY+1.55,shop.entry.y-2.45],
      target:[shop.interior.bounds.upper.x-1.5,shop.floorY+1.10,shop.entry.y])
    let exteriorView = QuarterViewpoint(
      eye:[shop.outside.x-3.2,shop.floorY+1.65,shop.outside.y-2.1],
      target:[shop.entry.x+2.2,shop.floorY+1.15,shop.entry.y])
    var clearDay = customer
    clearDay.daylightSeconds = 0
    clearDay.weather = QuarterWeather()
    clearDay.advance(StreetSimulation.fixedStep)
    var rain = clearDay
    rain.weather.advance(60)
    var night = clearDay
    night.daylightSeconds = 360
    night.advance(StreetSimulation.fixedStep)
    for (label,state) in [("clear",clearDay),("rain",rain),("night",night)] {
      try sample(state,"sangam-shop-\(label)-interior",indoorView)
      try sample(state,"sangam-shop-\(label)-entrance",exteriorView)
    }
  }
}
