import AegisCore
import MonsoonWorld
import simd

enum HouseholdErrandSurvey {
  static func run(_ layout: StreetLayout, sample: (QuarterSession, String) throws -> Void) throws {
    guard let routine = HouseholdLife.cityResidents.first(where: { $0.routine.person.id == "ashwin" })?.routine,
          let errand = routine.errand,
          let market = CityInteriors.rooms.first(where: { $0.id == errand.destination }),
          let address = CityAddresses.all.first(where: { $0.id == errand.destination }) else {
      throw HouseholdSurvey.Failure(description:"Ashwin's market route is unavailable")
    }
    var customer = QuarterSession(layout)
    customer.scene.player.position = address.approach
    customer.daylightSeconds = errand.arrival-270+2
    customer.weather = QuarterWeather()
    func walk(_ stop: SIMD2<Float>) throws {
      customer.input.key(13,pressed:true)
      for _ in 0..<600 {
        let offset = stop-customer.scene.player.position
        if simd_length(offset)<0.13 { break }
        let heading = atan2(offset.x,-offset.y)
        customer.look(dx: atan2(sin(heading-customer.yaw),cos(heading-customer.yaw))/0.0028,dy:0)
        customer.advance(StreetSimulation.fixedStep)
      }
      customer.input.key(13,pressed:false)
      guard simd_distance(customer.scene.player.position,stop) < 0.18 else {
        throw HouseholdSurvey.Failure(description:"The market path was blocked")
      }
    }
    try walk(market.aisle+[0,1.15])
    guard case .greetHousehold(let id,_) = customer.interaction, id == "ashwin" else {
      throw HouseholdSurvey.Failure(description:"Could not approach Ashwin at the market")
    }
    customer.input.key(14,pressed:true)
    customer.advance(StreetSimulation.fixedStep)
    customer.input.key(14,pressed:false)
    guard customer.event.contains("vegetables") else {
      throw HouseholdSurvey.Failure(description:"Missing market greeting")
    }
    customer.yaw += 0.35
    try sample(customer,"ashwin-at-market")
    try walk(customer.scene.player.position+[1.35,0])
    for _ in 0..<Int((errand.stay+12)*60) { customer.advance(StreetSimulation.fixedStep) }
    guard customer.householdLife.local.contains(where: {
      $0.routine.person.id == "ashwin" && $0.pose.activity == .goingHome
        && !market.interior.bounds.contains($0.pose.point)
    }) else { throw HouseholdSurvey.Failure(description:"Ashwin did not head home") }
    var arrival = QuarterSession(layout)
    let time = (routine.closes+routine.duration-270+1).truncatingRemainder(dividingBy:720)
    arrival.scene.player.position = routine.home+[1.65,0]
    arrival.daylightSeconds = time
    arrival.weather = QuarterWeather()
    arrival.yaw = -.pi/2
    arrival.advance(StreetSimulation.fixedStep)
    guard arrival.householdLife.local.contains(where: {
      $0.routine.person.id == "ashwin" && $0.pose.activity == .atHome
    }) else { throw HouseholdSurvey.Failure(description:"Ashwin did not return to his own address") }
    try sample(arrival,"ashwin-back-home")
  }
}
