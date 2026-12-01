import AegisCore
import Foundation
import MonsoonWorld
import simd

enum PhotoCastSurvey {
  static func run(
    _ layout: StreetLayout, sample: (QuarterSession, String, QuarterViewpoint) throws -> Void
  ) throws {
    func view(_ pose: Pose, height: Float, rear: Bool = false) -> QuarterViewpoint {
      let p = pose.position
      let f = pose.forward
      let eye = p + f * (rear ? -1.68 : 1.90) + SIMD2(-f.y, f.x) * 0.79
      let floor = QuarterSession.floor(at: p)
      return QuarterViewpoint(eye: [eye.x, floor + height + 0.20, eye.y], target: [p.x, floor + height, p.y])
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
    kavya.weather.advance(43)
    tick(&kavya, count: 720)
    let wet = kavya
    var controlled = wet
    controlled.kavyaClimate = dry.kavyaClimate
    try sample(controlled, "kavya-rain-dry-cloth", view(wet.scene.player, height: 0.96))
    try sample(wet, "kavya-rain-wet-cloth", view(wet.scene.player, height: 0.96))
    try sample(controlled, "kavya-rain-calm-hair", view(wet.scene.player, height: 1.20, rear: true))
    try sample(wet, "kavya-rain-wind-hair", view(wet.scene.player, height: 1.20, rear: true))
    // Seed the actor at an authored interior, then tick the same controller in shelter.
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw QuarterMotionQA.Failure.route }
    let shelter = (room.bounds.lower + room.bounds.upper) * 0.5
    guard PhotoCastPreview.sheltered(shelter, layout: layout) else { throw QuarterMotionQA.Failure.route }
    kavya.scene.player.position = shelter
    tick(&kavya, count: 720)
    if PhotoCastPreview.enabled {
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
    harbour.weather.advance(43)
    tick(&harbour, count: 720)
    guard let wetIdris = harbour.regionalLife.local.first(where: { $0.index == 0 }) else {
      throw QuarterMotionQA.Failure.route
    }
    var dryIdris = harbour
    dryIdris.idrisClimate = CastClimate()
    try sample(dryIdris, "idris-rain-dry-cloth", idrisView(wetIdris))
    try sample(harbour, "idris-rain-wet-cloth", idrisView(wetIdris))
    if PhotoCastPreview.enabled && harbour.idrisClimate.moisture <= 0.75 {
      throw QuarterMotionQA.Failure.route
    }
    let idrisWetness = harbour.idrisClimate.moisture
    // Clothes continue to dry when the rain breaks, even outside.
    harbour.weather.advance(67)
    tick(&harbour, count: 720)
    if PhotoCastPreview.enabled && harbour.idrisClimate.moisture >= 0.60 {
      throw QuarterMotionQA.Failure.route
    }
    print(String(format: "Idris · wet %.3f · after rain %.3f · cast %@",
                 idrisWetness,
                 harbour.idrisClimate.moisture, PhotoCastPreview.enabled ? "photo rigs" : "baseline"))
  }
}
