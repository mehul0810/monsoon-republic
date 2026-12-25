import AegisCore
import Foundation
import MonsoonWorld
import simd

enum PhotoCastSurvey {
  static func run(
    _ layout: StreetLayout, sample: (QuarterSession, String, QuarterViewpoint) throws -> Void
  ) throws {
    func view(_ pose: Pose, height: Float) -> QuarterViewpoint {
      let p = pose.position
      let f = pose.forward
      let eye = p + f * 1.90 + SIMD2(-f.y, f.x) * 0.79
      let floor = QuarterSession.floor(at: p)
      return QuarterViewpoint(eye: [eye.x, floor + height + 0.20, eye.y], target: [p.x, floor + height, p.y])
    }
    func groomView(_ pose: Pose, height: Float) -> QuarterViewpoint {
      let forward = pose.forward
      let eye = pose.position + forward * 0.77 + SIMD2(-forward.y, forward.x) * 0.54
      let y = QuarterSession.floor(at: pose.position) + height
      return QuarterViewpoint(eye: [eye.x, y + 0.04, eye.y],
                              target: [pose.position.x, y, pose.position.y])
    }
    func faceView(_ pose: Pose) -> QuarterViewpoint {
      let side = SIMD2(-pose.forward.y, pose.forward.x)
      let target = pose.position
      let eye = target + pose.forward * 0.49 + side * 0.13
      let y = QuarterSession.floor(at: target) + 1.52
      return QuarterViewpoint(eye: [eye.x, y + 0.015, eye.y], target: [target.x, y, target.y])
    }
    func tick(_ s: inout QuarterSession, count: Int) {
      for _ in 0..<count { s.advance(StreetSimulation.fixedStep) }
    }

    var kavya = QuarterSession(layout)
    let start = SIMD2<Float>(-1, 34)
    kavya.scene.player = Pose(position: start, heading: .pi)
    kavya.facing = .pi
    kavya.yaw = .pi
    tick(&kavya, count: 25)
    let dry = kavya
    try sample(dry, "kavya-dry", view(dry.scene.player, height: 0.96))
    try sample(dry, "kavya-face-daylight", faceView(dry.scene.player))
    kavya.weather.advance(43)
    tick(&kavya, count: 720)
    let wet = kavya
    try sample(wet, "kavya-face-rain", faceView(wet.scene.player))
    var controlled = wet
    controlled.kavyaClimate = CastClimate(windFrom: wet.kavyaClimate, moistureFrom: dry.kavyaClimate)
    try sample(controlled, "kavya-rain-dry-cloth", view(wet.scene.player, height: 0.96))
    try sample(wet, "kavya-rain-wet-cloth", view(wet.scene.player, height: 0.96))
    controlled.kavyaClimate = CastClimate(windFrom: CastClimate(), moistureFrom: wet.kavyaClimate)
    try sample(controlled, "kavya-rain-calm-hair", groomView(wet.scene.player, height: 1.45))
    try sample(wet, "kavya-rain-wind-hair", groomView(wet.scene.player, height: 1.45))
    // Seed the actor at an authored interior, then tick the same controller in shelter.
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw QuarterMotionQA.Failure.route }
    let shelter = (room.bounds.lower + room.bounds.upper) * 0.5
    guard PhotoCastPreview.sheltered(shelter, layout: layout) else { throw QuarterMotionQA.Failure.route }
    kavya.scene.player.position = shelter
    tick(&kavya, count: 720)
    if PhotoCastPreview.isEnabled(in: layout) {
      guard wet.kavyaClimate.moisture > 0.75,
            kavya.kavyaClimate.moisture < wet.kavyaClimate.moisture * 0.55,
            simd_length(kavya.kavyaClimate.wind) < simd_length(wet.kavyaClimate.wind) * 0.20 else {
        throw QuarterMotionQA.Failure.route
      }
    }
    print(String(format: "Kavya · wet %.3f · sheltered %.3f · wind %.3f to %.3f",
                 wet.kavyaClimate.moisture, kavya.kavyaClimate.moisture,
                 simd_length(wet.kavyaClimate.wind), simd_length(kavya.kavyaClimate.wind)))
    try sample(kavya, "kavya-sheltered", view(kavya.scene.player, height: 0.96))

    var mover = dry
    for step in 0..<246 {
      switch step {
      case 0: mover.input.key(13, pressed: true)
      case 64: mover.input.option = true
      case 120: mover.input.shift = true
      case 170:
        mover.input.key(13, pressed: false)
        mover.input.option = false
        mover.input.shift = false
      case 186: mover.input.key(49, pressed: true)
      case 187: mover.input.key(49, pressed: false)
      case 226: mover.input.key(8, pressed: true)
      default: break
      }
      tick(&mover, count: 1)
      if ((18..<168).contains(step) && step.isMultiple(of: 3)) || [184, 201, 218, 245].contains(step) {
        try sample(mover, String(format: "kavya-motion-%03d", step), view(mover.scene.player, height: 1.02))
      }
    }
    guard simd_distance(start,mover.scene.player.position) > 5 else { throw QuarterMotionQA.Failure.route }

    let resident = RegionalResident.roster[0]
    var harbour = QuarterSession(layout)
    harbour.scene.player.position = resident.start + [0, -4]
    tick(&harbour, count: 40)
    guard let idris = harbour.regionalLife.local.first(where: { $0.index == 0 && $0.pose.pace > 0 }) else {
      throw QuarterMotionQA.Failure.route
    }
    func idrisView(_ actor: RegionalLife.Local) -> QuarterViewpoint {
      view(Pose(position: actor.pose.position, heading: actor.pose.heading), height: 1.02)
    }
    try sample(harbour, "idris-walk-dry", idrisView(idris))
    let idrisPoses: [(String, Float, Float, Float)] = [
      ("idris-jog-dry", 2.2, 0, 0.20),
      ("idris-sprint-dry", 4.2, 0, 0.34),
      ("idris-turn-dry", 0, 1, 0.25)
    ]
    for (name, speed, turn, cycle) in idrisPoses {
      var candidate = harbour
      guard candidate.regionalLife.setPhotoCastSurveyMotion(index: 0, speed: speed,
        turn: turn, cycle: cycle),
        let actor = candidate.regionalLife.local.first(where: { $0.index == 0 }) else {
        throw QuarterMotionQA.Failure.route
      }
      try sample(candidate, name, idrisView(actor))
    }

    // The player approaches and greets the actual scheduled harbour worker.
    // A fixed viewpoint makes successive frames comparable during the gesture.
    var greeting = try IdrisPlaytestStart.session(layout)
    let initial = resident.scheduled(0)
    let forward = Pose(position:.zero,heading:initial.heading).forward
    guard let speaker = greeting.regionalLife.local.first(where: { $0.index == 0 }) else {
      throw QuarterMotionQA.Failure.route
    }
    let middle = (speaker.pose.position + greeting.scene.player.position) / 2
    let side = SIMD2<Float>(-forward.y,forward.x)
    let eye = middle + side * 3.4
    let greetingView = QuarterViewpoint(eye:[eye.x,QuarterSession.floor(at:middle)+1.50,eye.y],
      target:[middle.x,QuarterSession.floor(at:middle)+1.02,middle.y])
    try sample(greeting,"greeting-before",greetingView)
    greeting.input.key(14,pressed:true)
    tick(&greeting,count:1)
    greeting.input.key(14,pressed:false)
    guard greeting.event.hasPrefix("Idris:") else { throw QuarterMotionQA.Failure.route }
    for frame in 0..<48 {
      tick(&greeting,count:3)
      if frame.isMultiple(of:2) {
        try sample(greeting,String(format:"greeting-%03d",frame),greetingView)
      }
    }
    guard greeting.kavyaGreetingWeight < 0.01, greeting.idrisGreetingWeight < 0.01 else {
      throw QuarterMotionQA.Failure.route
    }
    try sample(greeting,"greeting-after",greetingView)
    harbour.weather.advance(43)
    // Stop while Idris is still outdoors, before his route reaches the roof.
    tick(&harbour, count: 540)
    guard let wetIdris = harbour.regionalLife.local.first(where: { $0.index == 0 }) else {
      throw QuarterMotionQA.Failure.route
    }
    var dryIdris = harbour
    dryIdris.idrisClimate = CastClimate(windFrom: harbour.idrisClimate, moistureFrom: CastClimate())
    try sample(dryIdris, "idris-rain-dry-cloth", idrisView(wetIdris))
    try sample(harbour, "idris-rain-wet-cloth", idrisView(wetIdris))
    let idrisGroom = groomView(Pose(position: wetIdris.pose.position, heading: wetIdris.pose.heading),
                              height: 1.58)
    var calmIdris = harbour
    calmIdris.idrisClimate = CastClimate(windFrom: CastClimate(), moistureFrom: harbour.idrisClimate)
    try sample(calmIdris, "idris-rain-calm-hair", idrisGroom)
    try sample(harbour, "idris-rain-wind-hair", idrisGroom)
    if PhotoCastPreview.isEnabled(in: layout) && harbour.idrisClimate.moisture <= 0.75 {
      throw QuarterMotionQA.Failure.route
    }
    let idrisWetness = harbour.idrisClimate.moisture
    let uncoveredWind = simd_length(harbour.idrisClimate.wind)
    guard !PhotoCastPreview.sheltered(wetIdris.pose.position,layout:layout) else {
      throw QuarterMotionQA.Failure.route
    }
    // Follow the scheduled worker into his real roofed workstation; only the
    // observer location is seeded, while climate and movement use game ticks.
    var shelteredActor: RegionalLife.Local?
    for _ in 0..<180 {
      if let actor = harbour.regionalLife.local.first(where: { $0.index == 0 }),
         simd_distance(actor.pose.position,resident.end) < 0.02,
         PhotoCastPreview.sheltered(actor.pose.position,layout:layout) {
        shelteredActor = actor
        break
      }
      tick(&harbour,count:1)
    }
    guard let arrival = shelteredActor else { throw QuarterMotionQA.Failure.route }
    let floor = QuarterSession.floor(at:resident.end)
    let workstation = QuarterViewpoint(
      eye:[resident.end.x-3.2,floor+1.60,resident.end.y-3.1],
      target:[resident.end.x,floor+1.00,resident.end.y])
    let rainWetness = harbour.idrisClimate.moisture
    let arrivalWind = simd_length(harbour.idrisClimate.wind)
    try sample(harbour,"idris-shelter-arrival",workstation)
    tick(&harbour,count:240)
    guard let sheltered = harbour.regionalLife.local.first(where: { $0.index == 0 }),
          simd_distance(sheltered.pose.position,arrival.pose.position) < 0.03,
          PhotoCastPreview.sheltered(sheltered.pose.position,layout:layout) else {
      throw QuarterMotionQA.Failure.route
    }
    if PhotoCastPreview.isEnabled(in: layout) {
      guard harbour.idrisClimate.moisture < rainWetness * 0.85,
            simd_length(harbour.idrisClimate.wind) < uncoveredWind * 0.25 else {
        throw QuarterMotionQA.Failure.route
      }
    }
    print(String(format:"Idris shelter · wet %.3f to %.3f · wind %.3f to %.3f",
      rainWetness,harbour.idrisClimate.moisture,uncoveredWind,simd_length(harbour.idrisClimate.wind)))
    print(String(format:"Idris wind at roof entry %.3f",arrivalWind))
    try sample(harbour,"idris-shelter-drying",workstation)
    // The resident turns in the final 1.3 seconds of the normal endpoint dwell.
    let duration = simd_distance(resident.start,resident.end)/resident.speed
    let half = duration+resident.dwell
    func phase() -> Float {
      (harbour.time-harbour.regionalLife.encounters[0].delay+resident.phase)
        .truncatingRemainder(dividingBy:2*half)
    }
    for _ in 0..<600 {
      if phase() >= half-1.25 { break }
      tick(&harbour,count:1)
    }
    guard phase() >= half-1.25, phase() < half else { throw QuarterMotionQA.Failure.route }
    for frame in 0..<3 {
      guard let actor = harbour.regionalLife.local.first(where: { $0.index == 0 }),
            simd_distance(actor.pose.position,resident.end) < 0.03 else {
        throw QuarterMotionQA.Failure.route
      }
      try sample(harbour,"idris-shelter-turn-\(frame)",workstation)
      if frame < 2 { tick(&harbour,count:30) }
    }
    // Clothes continue to dry when the rain breaks, even outside.
    harbour.weather.advance(67)
    tick(&harbour, count: 720)
    if PhotoCastPreview.isEnabled(in: layout) && harbour.idrisClimate.moisture >= 0.60 {
      throw QuarterMotionQA.Failure.route
    }
    print(String(format: "Idris · wet %.3f · after rain %.3f · cast %@",
                 idrisWetness,
                 harbour.idrisClimate.moisture, PhotoCastPreview.isEnabled(in: layout) ? "photo rigs" : "baseline"))
  }
}
