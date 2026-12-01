import AegisCore
import Foundation
import Metal
import MonsoonMissions

enum QuarterMotionQA {
  enum Failure: Error { case route, image, gpu }
  static func replay(
    layout: StreetLayout, visitResident: Bool = true,
    sample: (QuarterSession, String?) throws -> Void
  ) throws {
    var s = QuarterSession(layout)
    guard let room = layout.interiors[4] else { throw Failure.route }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    var frame = 0
    func steps(_ count: Int, _ name: String? = nil) throws {
      for i in 1...count {
        s.advance(StreetSimulation.fixedStep)
        objective.advance(s.scene)
        frame += 1
        if i == count && name != nil {
          try sample(s, name)
        } else if frame.isMultiple(of: 12) {
          try sample(s, nil)
        }
      }
    }
    func hold(_ key: UInt16, _ count: Int, _ name: String? = nil) throws {
      s.input.key(key, pressed: true)
      try steps(count, name)
      s.input.key(key, pressed: false)
    }
    try steps(1, "idle")
    if visitResident {
      var shower = s
      shower.weather.advance(60)
      try sample(shower, "street-shower")
      shower.weather.advance(48)
      try sample(shower, "after-shower")
    }
    var wide = s
    wide.input.key(9, pressed: true)
    wide.advance(StreetSimulation.fixedStep)
    try sample(wide, "idle-wide")
    s.look(dx: Float.pi / 0.0028, dy: -18)
    try steps(1, "idle-front")
    s.zoom(20)
    try steps(1, "face-close")
    s.zoomScale = 1
    s.look(dx: -1.5 * Float.pi / 0.0028, dy: 18)
    try hold(2, 68, "walk-a")
    try hold(2, 9, "walk-b")
    s.input.shift = true
    try hold(2, 48, "sprint")
    s.input.shift = false
    if visitResident {
      var motion = s
      motion.look(dx: 1.6 / 0.0028, dy: 0)
      motion.input.key(49, pressed: true)
      for _ in 0..<22 { motion.advance(StreetSimulation.fixedStep) }
      guard motion.jumpHeight > 0.55 else { throw Failure.route }
      try sample(motion, "jump")
      for _ in 0..<45 { motion.advance(StreetSimulation.fixedStep) }
      guard motion.jumpHeight == 0 else { throw Failure.route }
      motion.input.key(6, pressed: true)
      for _ in 0..<30 { motion.advance(StreetSimulation.fixedStep) }
      try sample(motion, "squat")
      motion.input.key(6, pressed: false)
      for _ in 0..<240 { motion.advance(StreetSimulation.fixedStep) }
      try sample(motion, "pavement-pass")
    }
    if visitResident {
      try hold(2, 84)
      guard s.dev.phase == .seated else { throw Failure.route }
      var observer = s
      observer.look(dx: Float.pi / 2 / 0.0028, dy: 0)
      try sample(observer, "dev-seated")
      try hold(2, 32, "shop-approach")
    } else {
      try hold(2, 116, "shop-approach")
    }
    var frontage = s
    frontage.look(dx: 0.91 / 0.0028, dy: 0)
    try sample(frontage, "shop-oblique")
    s.look(dx: Float.pi / 2 / 0.0028, dy: 0)
    if visitResident {
      try steps(8, "dev-rising")
      for _ in 0..<160 where s.dev.stride < 0.72 { try steps(1) }
      try sample(s, "dev-walk-a")
      try steps(27, "dev-walk-b")
      guard s.canGreetDev else { throw Failure.route }
      try hold(14, 1)
      try steps(43, "dev-welcome")
      guard s.dev.acknowledged && s.dev.gesture > 0.9 else { throw Failure.route }
    }
    try hold(13, 68, "threshold")
    guard objective.stage == .driveToMarker else { throw Failure.route }
    s.input.key(8, pressed: true)
    try steps(40, "crouch-idle")
    try hold(13, 28, "crouch-walk")
    s.input.key(8, pressed: false)
    try steps(38)
    if visitResident {
      for _ in 0..<350 where s.dev.phase != .sitting { try steps(1) }
      guard s.dev.phase == .sitting else { throw Failure.route }
      try steps(28)
      var observer = s
      let delta = s.dev.position - s.scene.player.position
      observer.look(dx: (atan2(delta.x, -delta.y) - s.yaw + 0.72) / 0.0028, dy: 0)
      try sample(observer, "dev-sitting")
    }
    // Follow the shop aisle to the counter, pause a partial pour, then return through the real doorway.
    for _ in 0..<240 where s.scene.player.position.x < 19.16 { try hold(13, 1) }
    for _ in 0..<110 where s.scene.player.position.y > 4.12 { try hold(0, 1) }
    try steps(16, "counter-approach")
    if visitResident {
      var shelter = s
      shelter.weather = QuarterWeather()
      shelter.weather.advance(60)
      try sample(shelter, "sheltered-counter")
    }
    guard s.canServeTea else { throw Failure.route }
    s.input.key(3, pressed: true)
    for _ in 0..<140 where s.teaFill < 0.28 { try steps(1) }
    guard s.dispensing && s.teaFill < 0.75 else { throw Failure.route }
    try sample(s, "pour")
    s.input.key(5, pressed: true)
    try steps(1, "counter-study")
    s.input.key(5, pressed: false)
    s.input.key(3, pressed: false)
    let partial = s.teaFill
    try steps(16)
    guard s.teaFill == partial else { throw Failure.route }
    try hold(3, 125, "chai-ready")
    guard s.teaFill == 1 else { throw Failure.route }
    for _ in 0..<110 where s.scene.player.position.y < 6.99 { try hold(2, 1) }
    // Return to the original road, then approach the car using camera-relative W.
    for _ in 0..<600 where s.scene.player.position.x > -0.98 { try hold(1, 1) }
    s.look(dx: -Float.pi / 2 / 0.0028, dy: 0)
    try hold(13, 70, "car-approach")
    try hold(14, 1)
    try steps(27, "enter")
    var beside = s
    beside.look(dx: -1.38 / 0.0028, dy: -79)
    beside.zoom(4)
    try sample(beside, "door-side-study")
    try steps(25, "seated")
    guard s.scene.driving else { throw Failure.route }
    var parked = s
    parked.zoom(6)
    parked.look(dx: 2.55 / 0.0028, dy: 22)
    try sample(parked, "front-quarter")
    parked.look(dx: -1.99 / 0.0028, dy: -22)
    try sample(parked, "rear-quarter")
    try hold(13, 245, "drive")
    for _ in 0..<180 where objective.stage != .complete { try hold(13, 1) }
    guard objective.stage == .complete else { throw Failure.route }
    // Continue straight on a replay branch for the cross-street view, keeping the original parking turn.
    var intersection = s
    intersection.input.key(13, pressed: true)
    for _ in 0..<240 where intersection.scene.car.position.y > -61 {
      intersection.advance(StreetSimulation.fixedStep)
    }
    guard intersection.scene.car.position.y <= -61 else { throw Failure.route }
    intersection.look(dx: 0.62 / 0.0028, dy: 0)
    try sample(intersection, "intersection")
    s.input.key(2, pressed: true)
    try hold(13, 12, "turn")
    s.input.key(2, pressed: false)
    try steps(12, "coast")
    s.input.key(1, pressed: true)
    try steps(8, "brake")
    for _ in 0..<180 where s.scene.speed > 0 { try steps(1) }
    guard s.scene.speed == 0 else { throw Failure.route }
    try steps(45, "reverse")
    guard s.scene.speed < 0 else { throw Failure.route }
    s.input.key(1, pressed: false)
    for _ in 0..<180 where s.scene.speed != 0 { try steps(1) }
    s.look(dx: 1.40 / 0.0028, dy: 0)
    try steps(1, "car-side")
    try hold(14, 1)
    try steps(24, "exit")
    try steps(30, "on-foot-again")
    guard !s.scene.driving else { throw Failure.route }
    try hold(15, 1, "restart")
    guard s.scene.player.position == layout.playerStart, !s.scene.goalReached else {
      throw Failure.route
    }
  }
  static func run(
    renderer: QuarterPlayRenderer, layout: StreetLayout, width: Int, height: Int,
    export: SmokeFrameExport?
  ) throws {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
    d.usage = .renderTarget
    d.storageMode = export == nil ? .private : .shared
    guard let image = renderer.device.makeTexture(descriptor: d) else {
      throw QuarterDrawError.allocation
    }
    var timings = [Double]()
    try replay(layout: layout, visitResident: export != nil) { state, name in
      guard export == nil || name != nil else { return }
      guard let cmd = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
      try renderer.encode(state, into: image, command: cmd)
      cmd.commit()
      cmd.waitUntilCompleted()
      guard cmd.status == .completed else { throw Failure.gpu }
      let ms = (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
      if ms > 0 && ms.isFinite { timings.append(ms) }
      if let export, let name {
        var p = [UInt32](repeating: 0, count: width * height)
        p.withUnsafeMutableBytes {
          image.getBytes(
            $0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0)
        }
        guard Set(p).count > 64 else { throw Failure.image }
        try export.write(p, width: width, height: height, name: name + ".png")
      }
    }
    if let stats = FrameStatistics(milliseconds: timings, budget: 1000 / 60) {
      print(
        String(
          format:
            "Quarter play renderer | %@ | %d×%d offscreen | %d sampled commands | GPU p50 %.3f ms, p95 %.3f, max %.3f",
          renderer.device.name, width, height, stats.count, stats.medianMilliseconds,
          stats.p95Milliseconds, stats.maxMilliseconds))
    }
    print(
      "Shop, cutting chai, car, marker, exit and reset completed through the playable input mapper."
    )
  }
}
