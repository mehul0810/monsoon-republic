import AegisCore
import Foundation
import MonsoonMissions
import MonsoonWorld
import simd

/// An opt-in fixed input drive of the actual mission. Start inside the car
/// after the opening replay accepts the order. No travelled distance, resident
/// timetable, weather, or mission state is assigned by this survey.
enum HarbourRunQA {
  struct Failure: Error, CustomStringConvertible { let description: String }

  // Opt-in matched frames before, approaching and after three real eastward
  // crossings. Leave the simulation and steering sequence unchanged.
  static let crossings: [Int] = ProcessInfo.processInfo.environment["MR_STREAM_QA"] == "1"
    ? [800,1200,1600].flatMap { [$0-26,$0-5,$0+1] } : []

  // Limit the opt-in capture to two output sizes. Never use an arbitrary
  // environment value as a texture dimension or a frame count.
  static func outputSize(_ height: String?) throws -> SIMD2<Int>? {
    switch height {
    case nil: return nil
    case "1080": return [1920,1080]
    case "2160": return [3840,2160]
    default: throw Failure(description:"MR_LAUNCH_HEIGHT must be 1080 or 2160")
    }
  }

  static func finish(_ s: inout QuarterSession, motion: Bool = false, stepBegan: (() -> Void)? = nil,
                     sample: (QuarterSession,String) throws -> Void) throws {
    guard let stop = s.harbourStop, let route = RoadItinerary.route(from:s.scene.car,to:stop),
          route.count > 2, s.scene.driving, s.transfer == nil else {
      throw Failure(description:"No harbour booking at the driver’s seat")
    }
    let dt = StreetSimulation.fixedStep
    func fault(_ reason: String) -> Failure {
      Failure(description:"\(reason) at \(s.scene.controlledPose.position), \(s.harbourRun.stage), \(s.event)")
    }
    func button(_ key: UInt16, _ count: Int = 1) {
      s.input.key(key,pressed:true)
      for _ in 0..<count { s.advance(dt) }
      s.input.key(key,pressed:false)
    }
    func stopDriving() {
      for key: UInt16 in [0,2,13,1] { s.input.key(key,pressed:false) }
    }
    var distance: Float = 0
    var roadFrames = 0
    var crossing = 0
    var firstTurn = false, highway = false, approach = false
    for i in 1..<route.count {
      let a = route[i-1], b = route[i], axis = simd_normalize(b-a)
      let length = simd_distance(a,b)
      let corner: Float = i == route.count-1 ? 2 : (simd_dot(axis,simd_normalize(route[i+1]-b)) < 0.8 ? 5.6 : 3)
      var arrived = false
      for _ in 0..<(Int(length*30)+750) {
        let car = s.scene.car
        let along = simd_dot(car.position-a,axis)
        let left = length-along
        if left <= corner { arrived = true; break }
        let target = a + axis * min(length,along + 7)
        let v = target-car.position, f = car.forward
        let error = atan2(f.x*v.y-f.y*v.x,simd_dot(f,v))
        let limit: Float = abs(error)>0.35 || left<18 ? 3.6 : 12
        s.input.key(13,pressed:s.scene.speed<limit)
        s.input.key(1,pressed:s.scene.speed>limit+0.85)
        s.input.key(0,pressed:error < -0.015)
        s.input.key(2,pressed:error > 0.015)
        if motion && highway && roadFrames < 90 { stepBegan?() }
        s.advance(dt)
        distance += simd_distance(car.position,s.scene.car.position)
        if !firstTurn && i == 2 && along > 9 { try sample(s,"first-turn"); firstTurn = true }
        if !highway && car.position.x > 475 { try sample(s,"east-road"); highway = true }
        else if motion && highway && roadFrames < 90 {
          try sample(s,"motion-drive")
          roadFrames += 1
        }
        if crossing < crossings.count, s.scene.car.position.x >= Float(crossings[crossing]) {
          try sample(s,"seam-\(crossings[crossing])")
          crossing += 1
        }
        if !approach && car.position.x > 2040 { try sample(s,"quay-approach"); approach = true }
      }
      guard arrived else { throw fault("Missed road segment \(i) toward \(b)") }
    }
    stopDriving()
    s.input.key(1,pressed:true)
    for _ in 0..<150 where s.scene.speed > 0.03 { s.advance(dt) }
    stopDriving()
    guard distance > 2150, distance < 2530, simd_distance(s.scene.car.position,stop.point)<6,
          abs(s.scene.speed) < 0.1 else { throw fault("Parking failed after \(distance) m") }
    try sample(s,"parked")
    button(14)
    for _ in 0..<180 where s.transfer != nil { s.advance(dt) }
    guard !s.scene.driving && s.transfer == nil else { throw fault("Cannot exit") }

    // A normal stationary P check on the approach must keep the flask
    // on the other hand. No phone action is injected on cast-free routes.
    if s.photoCastEnabled {
      button(35,36)
      guard s.phonePoseWeight > 0.95, s.flaskRecipient == false else { throw fault("Carry and handset") }
      try sample(s,"phone")
      for _ in 0..<34 { s.advance(dt) }
    }

    func face(_ target: SIMD2<Float>) {
      let d = target-s.scene.player.position
      let error = atan2(d.x,-d.y) - s.yaw
      s.look(dx:atan2(sin(error),cos(error))/0.0028,dy:0)
    }
    func walk(_ target: SIMD2<Float>, sprint: Bool = false) throws {
      let count = Int(simd_distance(target,s.scene.player.position) * 70) + 180
      for _ in 0..<count {
        let remaining = simd_distance(s.scene.player.position,target)
        if remaining < 0.16 { break }
        face(target)
        s.input.shift = sprint && remaining > 3
        s.input.key(13,pressed:true)
        s.advance(dt)
      }
      s.input.key(13,pressed:false)
      s.input.shift = false
      for _ in 0..<28 { s.advance(dt) }
      guard simd_distance(s.scene.player.position,target) < 0.4 else { throw fault("Walk to \(target) failed") }
    }
    // Approach from the open, northern side of the rigger’s route. He
    // can walk, pause or shelter; only accept the normal interaction.
    try walk([2152,379],sprint:true)
    var delivered = false
    for _ in 0..<1800 {
      guard let idris = s.regionalLife.local.first(where: { $0.index == 0 }) else { throw fault("Missing rigger") }
      face(idris.pose.position)
      let d = simd_distance(s.scene.player.position,idris.pose.position)
      s.input.key(13,pressed:d > 1.52)
      s.input.option = d > 2.6
      s.advance(dt)
      if case .giveChai = s.interaction {
        s.input.key(13,pressed:false)
        s.input.option = false
        button(14)
        guard s.harbourRun.stage == .delivering, s.chaiExchange != nil else { throw fault("Delivery declined") }
        delivered = true
        for _ in 0..<25 { s.advance(dt) }
        try sample(s,"idris")
        for tick in 26...68 {
          if motion { stepBegan?() }
          s.advance(dt)
          if motion && (45...67).contains(tick) { try sample(s,"motion-handoff") }
        }
        guard s.chaiExchange != nil && s.flaskRecipient == false else { throw fault("Missed the handoff") }
        try sample(s,"handle")
        for tick in 69...97 {
          if motion { stepBegan?() }
          s.advance(dt)
          if motion && tick <= 87 { try sample(s,"motion-handoff") }
          if motion && tick == 87 && s.flaskRecipient != true { throw fault("Missed flask transfer") }
        }
        guard s.flaskRecipient == true, s.harbourRun.stage == .moored else { throw fault("Flask not handed over") }
        try sample(s,"handed-over")
        break
      }
    }
    guard delivered else { throw fault("Missed Idris") }
    try walk([2152,380])
    try walk([2152,438.86],sprint:true)
    for line in HarbourRun.Line.allCases {
      if line == .bow {
        for _ in 0..<3 {
          guard let waypoint = QuayApproach.turn(from:s.scene.player.position,to:line) else { break }
          try walk(waypoint,sprint:true)
        }
        try walk(line.bollard - [0,0.96],sprint:true)
      }
      face(line.bollard)
      guard s.reachableLine == line else { throw fault("Unreachable \(line.name)") }
      s.input.key(3,pressed:true)
      for tick in 1...42 {
        if motion { stepBegan?() }
        s.advance(dt)
        if motion && (35...41).contains(tick) { try sample(s,"motion-" + line.name) }
      }
      guard (0.48...0.63).contains(s.harbourRun.progress) else { throw fault("No release progress") }
      try sample(s,line.name+"-line")
      for tick in 43...76 {
        if motion { stepBegan?() }
        s.advance(dt)
        if motion && tick < 76 { try sample(s,"motion-" + line.name) }
      }
      try sample(s,line.name+"-slack")
      s.input.key(3,pressed:false)
      guard !s.harbourRun.attached(line) else { throw fault("Line did not release") }
    }
    guard s.harbourRun.stage == .departing else { throw fault("Launch held") }
    for tick in 1...850 {
      face(s.harbourRun.launch.center)
      if motion { stepBegan?() }
      s.advance(dt)
      if motion && (210...299).contains(tick) { try sample(s,"motion-departure") }
      if tick == 300 { try sample(s,"leaving") }
      if tick == 840 { try sample(s,"channel") }
    }
    guard s.harbourRun.stage == .complete && s.physicsFailure == nil else { throw fault("Incomplete run") }
    let finish = s.time
    button(15)
    guard s.harbourRun.stage == .available, s.scene.player.position == s.layout.playerStart,
          !s.scene.driving, !s.scene.goalReached, s.teaFill == 0 else { throw fault("Reset failed") }
    try sample(s,"reset")
    print(String(format:"The Last Launch · %.1f m driven · %.1f simulated seconds · both lines released · reset",distance,finish))
  }
}
