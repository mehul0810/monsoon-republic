import AegisCore
import MonsoonWorld
import simd

enum PatilWindowSurvey {
  static func run(_ layout: StreetLayout, sample: (QuarterSession, String) throws -> Void) throws {
    let room = PatilWindow.room
    guard let address = CityAddresses.all.first(where: { $0.id == room.id }) else {
      throw HouseholdSurvey.Failure(description:"Patil address unavailable")
    }
    var visitor = QuarterSession(layout)
    visitor.scene.player.position = address.approach
    visitor.weather = QuarterWeather()

    func face(_ target: SIMD2<Float>) {
      let delta = target - visitor.scene.player.position
      let yaw = atan2(delta.x,-delta.y)
      visitor.look(dx:atan2(sin(yaw-visitor.yaw),cos(yaw-visitor.yaw))/0.0028,dy:0)
    }
    func walk(_ target: SIMD2<Float>) throws {
      visitor.input.key(13,pressed:true)
      for _ in 0..<900 {
        if simd_distance(visitor.scene.player.position,target) < 0.13 { break }
        face(target)
        visitor.advance(StreetSimulation.fixedStep)
      }
      visitor.input.key(13,pressed:false)
      guard simd_distance(visitor.scene.player.position,target) < 0.20 else {
        throw HouseholdSurvey.Failure(description:"Window approach blocked at \(visitor.scene.player.position) toward \(target)")
      }
    }
    func toggle(before expected: Bool) throws {
      guard case .patilBlind(let lower) = visitor.interaction, lower == expected else {
        throw HouseholdSurvey.Failure(description:"Blind action missing at window")
      }
      visitor.input.key(14,pressed:true)
      visitor.advance(StreetSimulation.fixedStep)
      visitor.input.key(14,pressed:false)
      for _ in 0..<45 { visitor.advance(StreetSimulation.fixedStep) }
      guard visitor.blindDown == expected, visitor.blindPosition == (expected ? 1 : 0) else {
        throw HouseholdSurvey.Failure(description:"Blind did not finish moving")
      }
    }

    face(room.entry)
    try sample(visitor,"patil-street")
    try walk(room.entry)
    try walk(room.aisle)
    face(room.household[0] + [0.6,-1.5])
    try sample(visitor,"patil-living-area")
    try walk(room.entry + [0,-0.75])
    try walk(PatilWindow.interactionPoint + [0,-0.55])
    for _ in 0..<48 { visitor.advance(StreetSimulation.fixedStep) }
    face(PatilWindow.center)
    visitor.zoom(12)
    visitor.look(dx:0,dy:0.09/0.0025)
    try sample(visitor,"patil-blind-raised")
    let daylight = visitor.daylightSeconds
    try toggle(before:true)
    var matching = visitor
    matching.daylightSeconds = daylight
    try sample(matching,"patil-blind-lowered")
    try walk(room.entry + [0,-0.75])
    try walk(address.approach)
    guard visitor.blindDown else { throw HouseholdSurvey.Failure(description:"Blind reset on exit") }
    try walk(room.entry)
    try walk(room.entry + [0,-0.75])
    try walk(PatilWindow.interactionPoint + [0,-0.55])
    face(PatilWindow.center)
    try toggle(before:false)
    var reopened = visitor
    reopened.daylightSeconds = daylight
    try sample(reopened,"patil-blind-reopened")
  }
}
