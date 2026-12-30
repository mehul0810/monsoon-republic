import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonWorld
import MonsoonMissions
import simd

enum QuarterMotionQA {
  enum Failure: Error { case route, image, gpu }

  static func measuredPasses(detail: AdaptiveDetail.Tier, reflected: Bool) -> [Int] {
    var indices = [0]
    if detail != .constrained { indices.append(contentsOf:[1,2]) }
    if reflected { indices.append(3) }
    indices.append(contentsOf:[4,5])
    return indices
  }
  enum Route { case through, captureStudies, doorwayGreeting, lastLaunch }

  /// Explicit survey only. Sample every stored texel through a reader tied
  /// to this update, including both sides of the azimuth seam.
  static func verifyWeatherUpdates(queue: any MTLCommandQueue) throws -> [Float] {
    let device = queue.device
    let library = try QuarterShader.makeLibrary(device, extra: """
      kernel void verifyWeatherUpdate(texture2d<half,access::read> sky [[texture(0)]],
          device float *errors [[buffer(0)]], constant float4 &params [[buffer(1)]],
          uint2 xy [[thread_position_in_grid]]) {
        float2 uv=(float2(xy)+0.5)/float2(sky.get_width(),sky.get_height());
        float y=mix(skyLow,1.,uv.y), a=(uv.x-.5)*skyTau;
        float r=sqrt(max(0.,1.-y*y));
        float3 expected=weatherSky(float3(cos(a)*r,y,sin(a)*r),
                                   float4(params.x,0.,0.,params.z),params.y,params.w>.5);
        float3 delta=abs(float3(sky.read(xy).rgb)-expected);
        errors[xy.y*sky.get_width()+xy.x]=all(isfinite(delta)) ? max(delta.x,max(delta.y,delta.z)) : 100.;
      }
      """)
    guard let writer = library.makeFunction(name:"quarterReflectedSky"),
          let reader = library.makeFunction(name:"verifyWeatherUpdate") else { throw Failure.gpu }
    let pass = try HDRLightingLookupPass(queue:queue,kernel:writer,width:512,height:128,
                                         maximumTextureBytes:512 * 1024)
    let pipeline = try device.makeComputePipelineState(function:reader)
    let count = pass.width * pass.height
    let bytes = count * MemoryLayout<Float>.stride
    guard let output = device.makeBuffer(length:bytes,options:.storageModeShared) else { throw Failure.gpu }
    let states: [SIMD4<Float>] = [[0,0,0,0], [1,0.65,41,1], [0.5,0,173,0], [0,0,222,1]]
    return try states.map { state in
      memset(output.contents(),0xff,bytes)
      guard let command = queue.makeCommandBuffer(),
            let update = pass.encodeUpdate(parameters:state,command:command) else { throw Failure.gpu }
      func read() -> SerialComputeGrid.Admission? {
        pass.encodeRead(after:update,command:command,pipeline:pipeline,
          group:MTLSize(width:8,height:8,depth:1),
          buffers:[.init(output,index:0,minimumBytes:bytes,access:.write)],
          constants:[.init(index:1,bytes:withUnsafeBytes(of:state) { Array($0) })])
      }
      // A successful read must consume its token even before commit.
      guard read()?.threads == count, read() == nil else { throw Failure.gpu }
      command.commit()
      command.waitUntilCompleted()
      guard command.status == .completed else { throw Failure.gpu }
      let errors = UnsafeBufferPointer(start:output.contents().assumingMemoryBound(to:Float.self),count:count)
      guard errors.allSatisfy({ $0.isFinite && $0 <= 0.002 }), let peak = errors.max() else {
        throw Failure.image
      }
      return peak
    }
  }

  static func replay(
    layout: StreetLayout, route: Route = .captureStudies, storm: Bool = false, launchMotion: Bool = false,
    launchStepBegan: (() -> Void)? = nil,
    eachStep: ((QuarterSession, StreetRouteObjective) throws -> Void)? = nil,
    glanceSample: ((QuarterSession, Int, QuarterViewpoint) throws -> Void)? = nil,
    driverSample: ((QuarterSession, Int, QuarterViewpoint) throws -> Void)? = nil,
    steeringSample: ((QuarterSession, String, QuarterViewpoint) throws -> Void)? = nil,
    sample: (QuarterSession, String?) throws -> Void
  ) throws {
    let captureStudies = route == .captureStudies
    let regional = layout.footprint == RegionalAtlas.bounds
    func walkBudget(_ frames: Int) -> Int { regional ? Int((Float(frames) * 1.40).rounded(.up)) : frames }
    var s = QuarterSession(layout)
    if storm { s.weather.advance(53) }
    guard let room = layout.interiors[4] else { throw Failure.route }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    var frame = 0
    func steps(_ count: Int, _ name: String? = nil) throws {
      for i in 1...count {
        let before = s.restartCount
        s.advance(StreetSimulation.fixedStep)
        if s.restartCount != before { objective.reset() }
        objective.advance(s.scene)
        try eachStep?(s, objective)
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
    func gaitStudy(_ state: QuarterSession, _ name: String, cycle: Float) throws {
      var observer = state
      observer.gait = cycle * 2 * .pi
      observer.yaw = observer.facing + .pi / 2
      observer.pitch = 0.12
      observer.zoomScale = 0.90
      try sample(observer, name)
    }
    try steps(1, "idle")
    if route == .doorwayGreeting || route == .lastLaunch {
      // Walk straight from spawn using the default shoulder camera. Once Dev sees
      // Kavya at the sill, step back onto the pavement and let him come to her.
      s.input.key(13, pressed: true)
      for _ in 0..<walkBudget(480) where s.dev.phase == .seated { try steps(1) }
      s.input.key(13, pressed: false)
      guard s.dev.phase == .rising else { throw Failure.route }
      try sample(s, "noticed")
      s.input.key(1, pressed: true)
      for _ in 0..<walkBudget(60) where s.scene.player.position.x > room.bounds.lower.x - 1.15 { try steps(1) }
      s.input.key(1, pressed: false)
      // Face Dev again with a real forward step, stopping outside the entrance.
      s.input.key(13, pressed: true)
      for _ in 0..<walkBudget(40) where s.scene.player.position.x < room.bounds.lower.x - 0.25 { try steps(1) }
      s.input.key(13, pressed: false)
      for _ in 0..<300 {
        if case .greet(.dev) = s.interaction { break }
        try steps(1)
      }
      try steps(36, "prompt")
      guard case .greet(.dev) = s.interaction, objective.stage == .visitRoom,
        s.scene.player.position.x < room.bounds.lower.x else { throw Failure.route }
      if let glanceSample {
        // A separate copy keeps the normal visit route intact. The observer
        // stays fixed as the real controller greets, pauses and backs away.
        var visitor = s
        let p = visitor.scene.player.position
        let forward = visitor.scene.player.forward
        let side = SIMD2(-forward.y, forward.x)
        let target = V3(p.x, QuarterSession.floor(at: p) + 1.37, p.y)
        let offset = forward * 1.75 + side * 0.9
        let observer = QuarterViewpoint(eye: target + V3(offset.x, 0.08, offset.y), target: target)
        // Aim the player's camera away from the speaker before the greeting,
        // so returning to Dev can be distinguished from ordinary camera look.
        visitor.look(dx: -0.70 / 0.0028, dy: 0)
        for tick in 0..<200 {
          if tick == 60 {
            let toDev = visitor.dev.position - visitor.scene.player.position
            let speakerYaw = atan2(toDev.x, -toDev.y)
            let separation = abs((speakerYaw - visitor.yaw).remainder(dividingBy: 2 * .pi))
            guard separation > 0.25 else { throw Failure.route }
            print(String(format: "Dev glance study · camera/speaker yaw separation %.3f rad", separation))
            visitor.input.key(14, pressed: true)
          }
          if tick == 61 { visitor.input.key(14, pressed: false) }
          if tick == 150 { visitor.input.key(1, pressed: true) }
          visitor.advance(StreetSimulation.fixedStep)
          if tick == 61 && !visitor.event.hasPrefix("Dev:") { throw Failure.route }
          if tick.isMultiple(of: 2) { try glanceSample(visitor, tick / 2, observer) }
        }
      }
      try hold(14, 1)
      try steps(15, "gesture")
      try steps(28, "reply")
      guard s.dev.acknowledged && s.dev.gesture > 0.9 else { throw Failure.route }
    } else {
      if captureStudies {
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
      if captureStudies {
        var portrait = s
        for _ in 0..<180 where QuarterExpression.eyelid(at: portrait.time) < 0.98 {
          portrait.advance(StreetSimulation.fixedStep)
        }
        guard QuarterExpression.eyelid(at: portrait.time) >= 0.98 else { throw Failure.route }
        try sample(portrait, "face-blink")
        for _ in 0..<14 { portrait.advance(StreetSimulation.fixedStep) }
        guard QuarterExpression.eyelid(at: portrait.time) == 0 else { throw Failure.route }
        try sample(portrait, "face-reopened")
      }
      s.zoomScale = 1
      s.look(dx: -1.5 * Float.pi / 0.0028, dy: 18)
      try hold(2, walkBudget(68), "walk-a")
      try hold(2, walkBudget(9), "walk-b")
      if captureStudies {
        try gaitStudy(s, "walk-side-contact", cycle: 0)
        try gaitStudy(s, "walk-side-swing", cycle: 0.26)
        var runner = s
        runner.input.option = true
        runner.input.key(2, pressed: true)
        for _ in 0..<(regional ? 60 : 30) {
          if regional && runner.gaitBlend > 0.999 { break }
          runner.advance(StreetSimulation.fixedStep)
        }
        guard runner.gaitBlend > 0.999 else { throw Failure.route }
        try gaitStudy(runner, "run-side-contact", cycle: 0)
        try gaitStudy(runner, "run-side-swing", cycle: 0.24)
      }
      s.input.shift = true
      try hold(2, walkBudget(48), "sprint")
      if captureStudies {
        try gaitStudy(s, "sprint-side-contact", cycle: 0.1)
        try gaitStudy(s, "sprint-side-swing", cycle: 0.22)
      }
      s.input.shift = false
      if captureStudies {
        var motion = s
        motion.look(dx: 1.6 / 0.0028, dy: 0)
        motion.input.key(49, pressed: true)
        for _ in 0..<22 { motion.advance(StreetSimulation.fixedStep) }
        guard motion.jumpHeight > 0.55 else { throw Failure.route }
        try sample(motion, "jump")
        var capturedLanding = false
        for _ in 0..<45 {
          motion.advance(StreetSimulation.fixedStep)
          if !capturedLanding, motion.legPosePhase < -0.85 {
            try gaitStudy(motion, "landing-compression", cycle: 0)
            capturedLanding = true
          }
        }
        guard capturedLanding else { throw Failure.route }
        guard motion.jumpHeight == 0 else { throw Failure.route }
        motion.input.key(6, pressed: true)
        for _ in 0..<30 { motion.advance(StreetSimulation.fixedStep) }
        try sample(motion, "squat")
        motion.input.key(6, pressed: false)
        for _ in 0..<240 { motion.advance(StreetSimulation.fixedStep) }
        try sample(motion, "pavement-pass")
      }
      s.input.key(2, pressed: true)
      for _ in 0..<walkBudget(300) where s.scene.player.position.x < room.bounds.lower.x - 0.42 { try steps(1) }
      guard s.scene.player.position.x >= room.bounds.lower.x - 0.42 else { throw Failure.route }
      if captureStudies {
        guard s.dev.phase == .seated else { throw Failure.route }
        var observer = s
        observer.look(dx: Float.pi / 2 / 0.0028, dy: 0)
        try sample(observer, "dev-seated")
      }
      for _ in 0..<walkBudget(60) where s.scene.player.position.x < room.bounds.lower.x + 0.12 { try steps(1) }
      s.input.key(2, pressed: false)
      guard s.scene.player.position.x >= room.bounds.lower.x + 0.12 else { throw Failure.route }
      try sample(s, "shop-approach")
      var frontage = s
      frontage.look(dx: 0.91 / 0.0028, dy: 0)
      try sample(frontage, "shop-oblique")
      s.look(dx: Float.pi / 2 / 0.0028, dy: 0)
      if captureStudies {
        try steps(8, "dev-rising")
        for _ in 0..<160 where s.dev.stride < 0.72 { try steps(1) }
        try sample(s, "dev-walk-a")
        try steps(27, "dev-walk-b")
        for _ in 0..<150 {
          if case .greet(.dev) = s.interaction { break }
          try steps(1)
        }
        guard case .greet(.dev) = s.interaction else { throw Failure.route }
        try hold(14, 1)
        try steps(43, "dev-welcome")
        guard s.dev.acknowledged && s.dev.gesture > 0.9 else { throw Failure.route }
      }
    }
    try hold(13, walkBudget(98), "threshold")
    guard objective.stage == .driveToMarker else { throw Failure.route }
    s.input.key(8, pressed: true)
    try steps(40, "crouch-idle")
    try hold(13, walkBudget(28), "crouch-walk")
    if captureStudies { try gaitStudy(s, "crouch-side-swing", cycle: 0.25) }
    s.input.key(8, pressed: false)
    try steps(38)
    if captureStudies {
      for _ in 0..<350 where s.dev.phase != .sitting { try steps(1) }
      guard s.dev.phase == .sitting else { throw Failure.route }
      try steps(28)
      var observer = s
      let delta = s.dev.position - s.scene.player.position
      observer.look(dx: (atan2(delta.x, -delta.y) - s.yaw + 0.72) / 0.0028, dy: 0)
      try sample(observer, "dev-sitting")
    }
    // Follow the shop aisle to the counter, pause a partial pour, then return through the real doorway.
    for _ in 0..<walkBudget(380) where s.scene.player.position.x < 19.16 { try hold(13, 1) }
    for _ in 0..<walkBudget(180) where s.scene.player.position.y > 4.12 { try hold(0, 1) }
    try steps(16, "counter-approach")
    if captureStudies {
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
    if route == .lastLaunch {
      guard s.offersDelivery else { throw Failure.route }
      try hold(14,1,"chai-packed")
      guard s.harbourRun.stage == .delivering else { throw Failure.route }
    }
    for _ in 0..<walkBudget(180) where s.scene.player.position.y < 6.99 { try hold(2, 1) }
    // Return to the original road, then approach the car using camera-relative W.
    for _ in 0..<walkBudget(850) where s.scene.player.position.x > -0.98 { try hold(1, 1) }
    guard s.scene.player.position.x <= -0.98 else { throw Failure.route }
    s.look(dx: -Float.pi / 2 / 0.0028, dy: 0)
    try hold(13, walkBudget(103), "car-approach")
    try hold(14, 1)
    guard let entry = s.transfer?.entry else { throw Failure.route }
    for _ in 0..<300 where (s.transfer?.progress ?? 1) * entry.duration < entry.approachTime + 0.36
    { try steps(1) }
    try sample(s, "driver-latch")
    if captureStudies {
      var observer = s
      observer.look(dx: (-2.49 - observer.yaw) / 0.0028, dy: (0.02 - observer.pitch) / 0.0025)
      observer.zoom(5)
      try sample(observer, "driver-latch-study")
    }
    for _ in 0..<60 where (s.transfer?.progress ?? 1) * entry.duration < entry.approachTime + 0.58 {
      try steps(1)
    }
    try sample(s, "latch-release")
    for _ in 0..<90 where (s.transfer?.progress ?? 1) * entry.duration < entry.approachTime + 1.16 {
      try steps(1)
    }
    try sample(s, "enter")
    var beside = s
    beside.look(dx: -1.38 / 0.0028, dy: -79)
    beside.zoom(4)
    try sample(beside, "door-side-study")
    for _ in 0..<150 where s.transfer != nil { try steps(1) }
    try steps(1, "seated")
    guard s.scene.driving else { throw Failure.route }
    if route == .lastLaunch {
      try HarbourRunQA.finish(&s,motion:launchMotion,stepBegan:launchStepBegan) { state, name in try sample(state, name) }
      return
    }
    if let driverSample {
      // Branch after the real entry animation, keeping the regular route intact.
      // The second view is outside the windshield; it does not alter player input.
      var driver = s
      driver.weather = QuarterWeather()
      driver.daylightSeconds = 0
      let car = driver.scene.car
      let forward = car.forward
      let side = SIMD2(-forward.y, forward.x)
      let seat = car.position + side * DriverEntry.seat.x - forward * DriverEntry.seat.z
      let floor = QuarterSession.floor(at: car.position)
      let eyeXZ = car.position + forward * 1.8 + side * 0.25
      let observer = QuarterViewpoint(
        eye: V3(eyeXZ.x, floor + 1.62, eyeXZ.y),
        target: V3(seat.x, floor + 1.22, seat.y))
      for tick in 0..<360 {
        switch tick {
        case 30..<60: driver.look(dx: 0.75 / (0.0028 * 30), dy: 0)
        case 90..<150: driver.look(dx: -1.5 / (0.0028 * 60), dy: 0)
        case 180..<210: driver.look(dx: 0.75 / (0.0028 * 30), dy: 0)
        case 210..<240: driver.look(dx: 0, dy: 0.35 / (0.0025 * 30))
        case 270..<330: driver.look(dx: 0, dy: -0.70 / (0.0025 * 60))
        case 330..<360: driver.look(dx: 0, dy: 0.35 / (0.0025 * 30))
        default: break
        }
        driver.advance(StreetSimulation.fixedStep)
        guard driver.scene.driving, driver.transfer == nil else { throw Failure.route }
        if tick.isMultiple(of: 2) { try driverSample(driver, tick / 2, observer) }
      }
    }
    if let steeringSample {
      // A separate stationary seated branch uses the same A/D controls as play.
      var driver = s
      driver.weather = QuarterWeather()
      driver.daylightSeconds = 0
      guard abs(driver.scene.speed) < 0.001 else { throw Failure.route }
      let car = driver.scene.car
      let forward = car.forward
      let side = SIMD2(-forward.y, forward.x)
      let wheel = car.position + side * DriverSteeringPose.center.x - forward * DriverSteeringPose.center.z
      let floor = QuarterSession.floor(at: car.position)
      let cameraXZ = wheel - side * 0.24 + forward * 0.40
      let observer = QuarterViewpoint(
        eye: V3(cameraXZ.x, floor + 1.28, cameraXZ.y),
        target: V3(wheel.x, floor + DriverSteeringPose.center.y, wheel.y))
      var low: Float = 0
      var high: Float = 0
      for tick in 0..<200 {
        switch tick {
        case 20: driver.input.key(2, pressed: true)   // D
        case 70: driver.input.key(2, pressed: false)
        case 90: driver.input.key(0, pressed: true)   // A
        case 160: driver.input.key(0, pressed: false)
        default: break
        }
        driver.advance(StreetSimulation.fixedStep)
        guard driver.scene.driving, driver.transfer == nil,
          simd_distance(driver.scene.car.position, car.position) < 0.001 else { throw Failure.route }
        low = min(low, driver.steerAngle)
        high = max(high, driver.steerAngle)
        if tick.isMultiple(of: 2) {
          try steeringSample(driver, String(format: "driver-steer-%04d", tick / 2), observer)
        }
      }
      guard low < -0.3, high > 0.3, abs(driver.steerAngle) < 0.02 else { throw Failure.route }
      // Independent moving branches preserve the stationary 100-frame sequence.
      // Boarded state came from the real E interaction; relocate the car to the
      // unobstructed avenue used by the driving regression before applying input.
      for (label, direction) in [("left", Float(-1)), ("right", Float(1))] {
        var rolling = s
        rolling.weather = QuarterWeather()
        rolling.daylightSeconds = 0
        rolling.scene.car = Pose(position: [0, 35], heading: 0)
        rolling.yaw = 0
        let start = rolling.scene.car.position
        rolling.input.key(direction < 0 ? 0 : 2, pressed: true)
        for _ in 0..<30 { rolling.advance(StreetSimulation.fixedStep) }
        rolling.input.key(13, pressed: true)
        for _ in 0..<48 { rolling.advance(StreetSimulation.fixedStep) }
        guard rolling.scene.driving, rolling.transfer == nil, rolling.scene.speed > 0.5,
          simd_distance(rolling.scene.car.position, start) > 0.3,
          direction * rolling.scene.car.heading > 0.06 else { throw Failure.route }
        let car = rolling.scene.car
        let forward = car.forward
        let side = SIMD2(-forward.y, forward.x)
        let seat = car.position + side * DriverEntry.seat.x - forward * DriverEntry.seat.z
        let floor = QuarterSession.floor(at: car.position)
        let eye = car.position + forward * 1.8 + side * 0.25
        let observer = QuarterViewpoint(
          eye: V3(eye.x, floor + 1.62, eye.y),
          target: V3(seat.x, floor + 1.22, seat.y))
        try steeringSample(rolling, "driver-steer-rolling-" + label, observer)
      }
    }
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
    guard s.scene.player.position == layout.playerStart, !s.scene.goalReached,
          objective.stage == .visitRoom else {
      throw Failure.route
    }
  }
  /// Tour on the ordinary movement path. Use the east service street to cross the
  /// old district; the exterior captures are taken from the player-controlled camera.
  static func tourCity(_ layout: StreetLayout, frontageStudies: Bool = false, sample: (QuarterSession, String) throws -> Void) throws {
    var visitor = QuarterSession(layout)
    func leg(_ axis: Int, _ target: Float) throws {
      let direction: Float = target >= visitor.scene.player.position[axis] ? 1 : -1
      let key: UInt16 = axis == 0 ? (direction > 0 ? 13 : 1) : (direction > 0 ? 2 : 0)
      visitor.input.key(key, pressed: true)
      for _ in 0..<16000 where direction*(target-visitor.scene.player.position[axis]) > 0.025 {
        visitor.advance(StreetSimulation.fixedStep)
      }
      visitor.input.key(key, pressed: false)
      guard abs(visitor.scene.player.position[axis]-target)<0.08 else { throw Failure.route }
    }
    func observe(_ name: String, yaw: Float) throws {
      var view = visitor
      view.look(dx: (yaw-view.yaw)/0.0028, dy: (0.08-view.pitch)/0.0025)
      view.daylightSeconds = 0
      view.weather = QuarterWeather()
      try sample(view,name)
    }
    try leg(1,26)
    try leg(0,177)
    try leg(1,-63)
    try leg(0,160)
    try observe("city-east-housing", yaw: -0.56)
    if frontageStudies {
      // Branch from the existing route so these pedestrian studies cannot change
      // the original tour or its saved city-east-housing view.
      var frontage = visitor
      func frontageStep() throws {
        frontage.advance(StreetSimulation.fixedStep)
        // Tamarind Court occupies x=132...166, z=-88.5...-69.5. Stay outside it.
        guard frontage.scene.player.position.y > -68.5 else { throw Failure.route }
      }
      func frontageWalk(_ axis: Int, _ target: Float) throws {
        let direction: Float = target >= frontage.scene.player.position[axis] ? 1 : -1
        let key: UInt16 = axis == 0 ? (direction > 0 ? 13 : 1) : (direction > 0 ? 2 : 0)
        frontage.input.key(key, pressed: true)
        for _ in 0..<1800 where direction * (target - frontage.scene.player.position[axis]) > 0.025 {
          try frontageStep()
        }
        frontage.input.key(key, pressed: false)
        guard abs(frontage.scene.player.position[axis] - target) < 0.08 else { throw Failure.route }
      }
      func frontageView(_ name: String, yaw: Float, wetDusk: Bool = false) throws {
        var view = frontage
        view.look(dx: (yaw - view.yaw) / 0.0028, dy: (0.08 - view.pitch) / 0.0025)
        view.daylightSeconds = wetDusk ? 360 : 0
        view.weather = QuarterWeather()
        if wetDusk { view.weather.advance(60) }
        try sample(view, name)
      }
      try frontageWalk(1, -67.5)
      try frontageWalk(0, 152)
      try frontageView("tamarind-oblique-east", yaw: -0.32)
      let passStart = frontage.scene.player.position.x
      frontage.input.key(1, pressed: true)
      for step in 0..<120 {
        try frontageStep()
        if step == 60 {
          try frontageView("tamarind-front-day", yaw: 0)
          try frontageView("tamarind-front-wet-dusk", yaw: 0, wetDusk: true)
        }
        if step.isMultiple(of: 2) {
          try frontageView(String(format: "tamarind-pass-%04d", step / 2), yaw: 0)
        }
      }
      frontage.input.key(1, pressed: false)
      guard passStart - frontage.scene.player.position.x > 1 else { throw Failure.route }
      try frontageWalk(0, 139)
      try frontageView("tamarind-oblique-west", yaw: 0.32)
    }
    try leg(0,-188)
    try observe("city-loom-hall", yaw: -0.68)
    try leg(0,-177)
    try leg(1,177)
    try leg(0,-188)
    try observe("city-flower-exchange", yaw: -0.62)
    try leg(0,177)
    try leg(1,61)
    try leg(0,158)
    try observe("city-east-green", yaw: -0.49)
  }

  /// Both public interiors are reached on foot, including a real detour around the parked auto.
  static func visitLandmarks(
    _ layout: StreetLayout, sample: (QuarterSession, String?) throws -> Void
  ) throws {
    var visitor = QuarterSession(layout)
    func walk(_ key: UInt16, _ axis: Int, _ target: Float) throws {
      let direction: Float = target > visitor.scene.player.position[axis] ? 1 : -1
      visitor.input.key(key, pressed: true)
      for _ in 0..<1800 where direction * (target - visitor.scene.player.position[axis]) > 0.023 {
        visitor.advance(StreetSimulation.fixedStep)
      }
      visitor.input.key(key, pressed: false)
      guard abs(target - visitor.scene.player.position[axis]) < 0.05 else { throw Failure.route }
    }
    func inspect(_ name: String, _ yaw: Float, _ pitch: Float = 0.21) throws {
      var view = visitor
      view.look(dx: (yaw - view.yaw) / 0.0028, dy: (pitch - view.pitch) / 0.0025)
      try sample(view, name)
    }
    try walk(2, 1, 8.40)
    try walk(13, 0, 5.90)
    try inspect("tea-display", 1.64, 0.10)
    var duskDisplay = visitor
    duskDisplay.daylightSeconds = 360
    duskDisplay.look(dx: (1.64 - duskDisplay.yaw) / 0.0028, dy: (0.10 - duskDisplay.pitch) / 0.0025)
    try sample(duskDisplay, "tea-display-evening")
    try walk(1, 0, 2.5)
    try walk(0, 1, -16.5)
    try inspect("hospital-and-van", 0.80, -0.095)
    try walk(1, 0, -4.5)
    try inspect("hospital-wide", 1.32, -0.25)
    try walk(13, 0, 6.8)
    try inspect("hospital-front", 1.56, -0.23)
    try walk(13, 0, 14.6)
    try inspect("hospital-reception", 1.74)
    guard
      layout.interiors[QuarterLandmarks.hospital]?.bounds.contains(
        visitor.scene.player.position, margin: -0.6) == true
    else { throw Failure.route }
    try walk(1, 0, 2.5)
    try walk(2, 1, -8.2)
    try walk(1, 0, -3.5)
    try inspect("auto-at-kerb", -0.52)
    try walk(1, 0, -8.5)
    try walk(0, 1, -11.8)
    try walk(1, 0, -13.4)
    try inspect("ticket-counter", -.pi / 2)
    guard
      layout.interiors[QuarterLandmarks.tickets]?.bounds.contains(
        visitor.scene.player.position, margin: -0.6) == true
    else { throw Failure.route }
    try walk(13, 0, -8.5)
  }
  private static func locomotionFrames(
    layout: StreetLayout, sample: (QuarterSession, String) throws -> Void
  ) throws {
    var session = QuarterSession(layout)
    session.scene.player.position = [-1, 34]
    session.yaw = .pi
    session.facing = session.yaw
    session.pitch = 0.11
    session.zoomScale = 0.76
    session.shoulderView = false
    // Same input, time, camera offset and dry avenue for each recorded revision.
    for step in 0..<480 {
      switch step {
      case 18: session.input.key(13, pressed: true)
      case 138: session.input.option = true
      case 222: session.input.shift = true
      case 294:
        session.input.key(13, pressed: false)
        session.input.option = false
        session.input.shift = false
      case 336:
        session.input.key(8, pressed: true)
        session.input.key(13, pressed: true)
      case 396:
        session.input.key(8, pressed: false)
        session.input.key(13, pressed: false)
      case 420: session.input.key(49, pressed: true)
      case 421: session.input.key(49, pressed: false)
      default: break
      }
      session.advance(StreetSimulation.fixedStep)
      if step.isMultiple(of: 2) {
        var observer = session
        observer.yaw = .pi / 2
        try sample(observer, String(format: "motion-%04d", step / 2))
      }
    }
    // Each pace starts from the same open stretch. Turn right, reverse, then stop.
    // Keep the camera offset and input timeline identical across compared builds.
    for pace in ["walk", "run", "sprint"] {
      var turning = QuarterSession(layout)
      turning.scene.player.position = [-1, 34]
      turning.yaw = .pi
      turning.facing = turning.yaw
      turning.pitch = 0.11
      turning.zoomScale = 0.90
      turning.shoulderView = false
      turning.input.option = pace == "run"
      turning.input.shift = pace == "sprint"
      for step in 0..<210 {
        switch step {
        case 12: turning.input.key(13, pressed: true)
        case 54:
          turning.input.key(13, pressed: false)
          turning.input.key(2, pressed: true)
        case 108:
          turning.input.key(2, pressed: false)
          turning.input.key(0, pressed: true)
        case 168: turning.input.key(0, pressed: false)
        default: break
        }
        turning.advance(StreetSimulation.fixedStep)
        if step.isMultiple(of: 2) {
          var observer = turning
          observer.yaw = .pi * 0.7
          try sample(observer, String(format: "turn-%@-%04d", pace, step / 2))
        }
      }
    }
    // Exercise ordinary mouse look, then walk and turn, while the observing
    // camera stays at the same front three-quarter angle after each simulation step.
    var looking = QuarterSession(layout)
    looking.scene.player.position = [-1, 34]
    looking.yaw = .pi
    looking.facing = looking.yaw
    looking.pitch = 0.11
    looking.shoulderView = false
    for step in 0..<300 {
      switch step {
      case 12..<42: looking.look(dx: 0.75 / (0.0028 * 30), dy: 0)
      case 42..<102: looking.look(dx: -1.5 / (0.0028 * 60), dy: 0)
      case 102..<132: looking.look(dx: 0.75 / (0.0028 * 30), dy: 0)
      case 132..<152: looking.look(dx: 0, dy: 0.5 / (0.0025 * 20))
      case 152..<192: looking.look(dx: 0, dy: -0.8 / (0.0025 * 40))
      case 192..<212: looking.look(dx: 0, dy: 0.3 / (0.0025 * 20))
      case 222: looking.input.key(13, pressed: true)
      case 252:
        looking.input.key(13, pressed: false)
        looking.input.key(2, pressed: true)
      case 282: looking.input.key(2, pressed: false)
      default: break
      }
      looking.advance(StreetSimulation.fixedStep)
      if step.isMultiple(of: 2) {
        var observer = looking
        observer.yaw = 0.25
        observer.pitch = 0.05
        observer.zoomScale = 0.60
        try sample(observer, String(format: "look-%04d", step / 2))
      }
    }
  }

  /// Both the close-up camera and the hand-clearance check use this controller route.
  static func handMotion(layout: StreetLayout,
      sample: (QuarterSession, String, Int) throws -> Void) throws {
    for (index, pace) in ["walk", "run", "sprint"].enumerated() {
      var state = QuarterSession(layout)
      state.scene.player.position = [-1, 34]
      state.yaw = .pi
      state.facing = state.yaw
      state.input.option = pace == "run"
      state.input.shift = pace == "sprint"
      state.input.key(13, pressed: true)
      for _ in 0..<60 { state.advance(StreetSimulation.fixedStep) }
      let start = state.scene.player.position
      for tick in 0..<120 {
        state.advance(StreetSimulation.fixedStep)
        guard state.stride > 0.98, abs(state.gaitBlend - Float(index)) < 0.02 else { throw Failure.route }
        try sample(state, pace, tick)
      }
      guard simd_distance(start, state.scene.player.position) > 1 else { throw Failure.route }
    }
  }

  // Sample the full market frontage at the live regional pace. Include two
  // seconds for acceleration, with identical ticks in the capture and replay.
  static let marketSampleTicks = Int(ceil((88 / Double(RegionalLocomotion.walkSpeed) + 2)
    / (60 * StreetSimulation.fixedStep)))

  // Exact bits for the controlled walk and local actors, in stable route order.
  static func marketState(_ session: QuarterSession) -> [UInt32] {
    let p = session.scene.player.position
    let market = session.regionalLife.market
    var words = [p.x.bitPattern,p.y.bitPattern,session.yaw.bitPattern,session.time.bitPattern]
    if let car = market.car {
      words += [1,car.distance.bitPattern,car.speed.bitPattern,car.braking ? 1 : 0]
    } else { words.append(0) }
    for actor in market.walkers {
      let pose = actor.pose
      words += [UInt32(actor.index),pose.position.x.bitPattern,pose.position.y.bitPattern,
                pose.heading.bitPattern,pose.cycle.bitPattern]
    }
    return words
  }

  @MainActor static func run(
    renderer: QuarterPlayRenderer, layout: StreetLayout, width: Int, height: Int,
    export: SmokeFrameExport?, profileRenderPasses: Bool = false, study: DistrictFrameStudy = .district,
    regionalSurvey: Bool = false, capturePassMotion: Bool = false, replayMode: VarshaCaptureMode = .ordinary
  ) throws {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
    d.usage = .renderTarget
    d.storageMode = export == nil ? .private : .shared
    guard let image = renderer.device.makeTexture(descriptor: d) else {
      throw QuarterDrawError.allocation
    }
    let environment = ProcessInfo.processInfo.environment
    let districtExport = export != nil && study == .district && !regionalSurvey
    let gripOnly = districtExport && environment["MONSOON_DRIVER_GRIP_ONLY_QA"] == "1"
    let steeringOnly = districtExport && environment["MONSOON_DRIVER_STEER_QA"] == "1"
    let driverStudies = districtExport && (gripOnly || environment["MONSOON_DRIVER_GLANCE_QA"] == "1")
    var timings = [Double]()
    var clipChecks = 0, clipCulled = 0, avoided = 0
    let traceCity = environment["MR_VISIBILITY_COUNTS"] == "1"
    var cpuEncode = [Double]()
    var passes = Array(repeating:CityDrawPlan.Report(),count:CityDrawPlan.Pass.allCases.count)
    func reportCity() {
      guard traceCity, let cpu = FrameStatistics(milliseconds:cpuEncode,budget:1000/60) else { return }
      print(String(format:"City CPU encode | %d samples p50 %.3f p95 %.3f max %.3f ms",
                   cpu.count,cpu.medianMilliseconds,cpu.p95Milliseconds,cpu.maxMilliseconds))
      for pass in CityDrawPlan.Pass.allCases {
        let row = passes[pass.rawValue]
        print("City",pass,"draws",row.draws,"vertices",row.submittedVertices,
              "groups",row.checked,"skipped",row.skipped,"avoided",row.avoidedVertices)
      }
    }
    var turnEncodeTimes = [Double]()
    var turnGPUTimes = [Double]()
    var regionalEncodeTimes = [Double]()
    var measureRegionalEncode = false
    let passNames = ["Sun shadow", "Contact depth", "Contact occlusion", "Road reflection", "HDR scene", "SDR resolve"]
    let seamProfile = regionalSurvey && environment["MR_SEAM_PROFILE"] == "1"
    let adaptiveSeams = regionalSurvey && environment["MR_SEAM_ADAPTIVE"] == "1"
    guard !seamProfile || !profileRenderPasses,
          !adaptiveSeams || (!seamProfile && environment["MR_METAL4_SCENE"] != "1"),
          !(adaptiveSeams || seamProfile) || environment["MR_MARKET_CONTROLS"] == "1"
    else { throw Failure.route }
    // Diagnostic only. These counters serialize stages and disallow bloom.
    // Never use this run for ordinary route pacing or image acceptance.
    let launchProfile = regionalSurvey && environment["MONSOON_LAUNCH_QA"] == "1"
      && environment["MR_LAUNCH_PASS_TIMING"] == "1"
    guard !launchProfile || (!seamProfile && environment["MR_METAL4_SCENE"] != "1") else { throw Failure.route }
    if launchProfile { print("Diagnostic launch stage counters · bloom disabled") }
    let profiler = profileRenderPasses || seamProfile || launchProfile
      ? try SerialRenderPassProfiler(device: renderer.device, maximumPasses: passNames.count)
      : nil
    var vertexTimings = [[Double]](repeating: [], count: passNames.count)
    var fragmentTimings = [[Double]](repeating: [], count: passNames.count)
    var expectedPassSamples = [Int](repeating: 0, count: passNames.count)
    renderer.useMetal4Scene = regionalSurvey && environment["MR_METAL4_SCENE"] == "1"
    // Separate queues finish before the output command starts. Its GPU timestamps
    // alone cannot drive resolution or represent the complete scene.
    if renderer.useMetal4Scene && (RegionalResolution.enabled || profileRenderPasses || seamProfile || environment["MR_PROFILE_4K"] == "1") {
      throw Failure.route
    }
    let clockLabel = renderer.useMetal4Scene ? "encode through completion" : "GPU"
    guard let body = CameraVisibilityProxy(lower: [-0.37,0,-0.37], upper: [0.37,2.05,0.37]) else {
      throw Failure.route
    }
    let controls = environment["MR_MARKET_CONTROLS"] == "1"
    if controls {
      let otherRoutes = ["PHYSICS","PHONE","PHOTO_CAST","REGIONAL_HOMES","PATIL","ERRANDS","SANGAM_SHOP","HOUSEHOLDS"]
      guard !otherRoutes.contains(where: { environment["MONSOON_\($0)_QA"] == "1" }),
            regionalSurvey, export != nil, RegionalAtlas.landscape,
            environment["MR_REGIONAL_VIEWS"] == "1", environment["MR_MARKET_WALK"] == "1"
      else { throw Failure.route }
    }
    var coastBytes = 0, coastSectors = 0
    var lastLaunchCompletion: TimeInterval?
    var launchStart: TimeInterval?
    var launchCompletion: (elapsed:Double,encode:Double,avoided:Int)?
    var disabledMirror: [UInt32]?
    // Keep PNG compression out of motion windows. Read back the same frame
    // immediately, then encode after replay. The optional 1080p control
    // also holds the two checkpoints directly preceding drive and stern.
    // Eight HD frames use less memory than the regular six 4K frames.
    var launchImageLimit = 6
    var pendingLaunchImages: [(pixels: [UInt32], width: Int, height: Int, name: String)] = []
    var deferredNames = Set<String>()
    func render(_ state: QuarterSession, _ name: String?, fittedFeet: Bool = true, verifyWalk: Bool = false,
                timingOnly: Bool = false, timingTarget: (any MTLTexture)? = nil, recordTiming: Bool = true,
                observation: QuarterViewpoint? = nil, accumulate: Bool = false,
                spatial: HDRSpatialUpscalePass? = nil, adaptive: RegionalResolution? = nil, reconstruction: RegionalReconstruction? = nil, requireNative: Bool = false) throws {
      guard export == nil || name != nil || timingOnly else { return }
      if gripOnly || steeringOnly {
        let keepGrip = gripOnly && name?.hasPrefix("driver-grip-") == true
        let keepSteering = steeringOnly && name?.hasPrefix("driver-steer-") == true
        if !keepGrip && !keepSteering { return }
      }
      defer {
        // Completed command samples after the frame pool drains, not an OS
        // process peak or an estimate of the transient upload reservation.
        if DenseCoast.enabled && regionalSurvey {
          coastBytes = max(coastBytes,Int(renderer.device.currentAllocatedSize))
          coastSectors = max(coastSectors,renderer.regionalBudget.sectors)
        }
      }
      // A command-line survey has no display run loop draining temporary
      // Metal objects. Release each frame after completion and readback.
      try autoreleasepool {
        guard let cmd = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
        let encodeStart = ProcessInfo.processInfo.systemUptime
        let target = timingTarget ?? image
        let selected = adaptive?.select(target) ?? spatial
        guard !requireNative || selected == nil else { throw Failure.gpu }
        let seam = name?.hasPrefix("region-seam-") == true
        let frameProfiler = seamProfile && !seam ? nil : profiler
        let frameDetail = adaptive?.tier ?? .full
        let reflected = try renderer.encode(state, into: target, command: cmd, profiler: frameProfiler, upscale: selected, reconstruction: reconstruction, detail: frameDetail,
                                            roadReflectionMode: name == "region-no-mirror" ? .disabled : (name == "quay-mirror" ? .fullFrame : .bounded),
                                            fitTerrainFeet: fittedFeet, observation: observation, accumulateTea: accumulate,
                                            allowRegionalBloom:adaptive?.allowsBloom ?? false)
        if name == "quay-mirror" && !reflected { throw Failure.gpu }
        if controls && (name == "region-monsoon" || name == "region-drying") && !reflected { throw Failure.gpu }
        if (name == "region-no-mirror" || name == "region-dry") && reflected { throw Failure.gpu }
        if regionalSurvey && (name?.hasPrefix("region-") == true || name?.hasPrefix("walk-") == true || verifyWalk) {
          let p = state.scene.player.position
          let anchor = V3(p.x, QuarterSession.floor(at:p, layout:layout), p.y)
          guard let eye = renderer.encodedEye, body.clears(eye: eye, anchor: anchor, margin: 0.1)
          else { throw Failure.image }
          if verifyWalk && controls && environment["MR_PERFORMER_STUDY"] == "1" && !renderer.sampledSoles {
            throw Failure.route
          }
        }
        let encodeMilliseconds = (ProcessInfo.processInfo.systemUptime - encodeStart) * 1000
        if measureRegionalEncode { regionalEncodeTimes.append(encodeMilliseconds) }
        cmd.commit()
        if let frame = renderer.submittedFrame {
          guard frame.waitForCompletion(timeout: .now() + 5) else { throw Failure.gpu }
        } else { cmd.waitUntilCompleted() }
        guard cmd.status == .completed else { throw Failure.gpu }
        if let start = launchStart {
          launchCompletion = ((ProcessInfo.processInfo.systemUptime-start)*1000,encodeMilliseconds,renderer.clipVertices)
          launchStart = nil
        }
        if environment["MR_REGION_CULLING"] == "lod" { renderer.collectLODCounts() }
        let ms = renderer.useMetal4Scene
          ? (ProcessInfo.processInfo.systemUptime - encodeStart) * 1000
          : (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
        if let adaptive {
          let accepted = adaptive.submitted(cmd)
          if environment["MR_LAUNCH_HEIGHT"] != nil && environment["MONSOON_LAUNCH_QA"] == "1" && !accepted {
            throw Failure.gpu
          }
          print("Adaptive sample input=\(selected?.inputWidth ?? target.width)x\(selected?.inputHeight ?? target.height) output=\(target.width)x\(target.height) gpuMS=\(ms) detail=\(adaptive.tier) bloom=\(renderer.usedRegionalBloom)")
        }
        if recordTiming && ms > 0 && ms.isFinite {
          timings.append(ms)
          if traceCity {
            cpuEncode.append(encodeMilliseconds)
            for i in passes.indices { passes[i].add(renderer.cityPasses[i]) }
            if let name, name.hasPrefix("launch-") {
              let draws = renderer.cityPasses.map { String($0.draws) }.joined(separator:"/")
              print("City frame",name,"encodeMS",encodeMilliseconds,"gpuMS",ms,"draws",draws)
            }
          }
          clipChecks += renderer.clipTested
          clipCulled += renderer.clipRejected
          avoided += renderer.clipVertices
        }
        if name?.hasPrefix("turn-") == true {
          turnEncodeTimes.append(encodeMilliseconds)
          if ms > 0 && ms.isFinite { turnGPUTimes.append(ms) }
        }
        if seam, let name {
          print("Seam timing", name, "encodeMS", encodeMilliseconds, clockLabel, ms,
                "bounds", renderer.clipTested, "rejected", renderer.clipRejected,
                "avoidedElements", renderer.clipVertices)
        }
        if let frameProfiler {
          let measured = try frameProfiler.readCompletedCommand()
          if launchProfile {
            // Keep GPU idle gaps separate from command execution. The gap
            // includes checkpoint export, simulation and host scheduling.
            let gap = lastLaunchCompletion.map { (cmd.gpuStartTime - $0)*1000 } ?? 0
            lastLaunchCompletion = cmd.gpuEndTime
            print("Launch diagnostic",timings.count,"gapMS",gap,"encodeMS",encodeMilliseconds)
          }
          let indices = measuredPasses(detail:frameDetail,reflected:reflected)
          guard measured.count == indices.count else { throw Failure.gpu }
          for (index, stage) in zip(indices, measured) {
            if launchProfile {
              print("Launch stage",timings.count,index,"vertexMS",stage.vertexMilliseconds ?? -1,
                    "fragmentMS",stage.fragmentMilliseconds ?? -1)
            }
            if seam, let name {
              print("Seam stage", name, index, "vertexMS", stage.vertexMilliseconds ?? -1,
                    "fragmentMS", stage.fragmentMilliseconds ?? -1)
            }
            expectedPassSamples[index] += 1
            if let value = stage.vertexMilliseconds { vertexTimings[index].append(value) }
            if let value = stage.fragmentMilliseconds { fragmentTimings[index].append(value) }
          }
        }
        if let export, let name {
          let width = target.width, height = target.height
          var p = [UInt32](repeating: 0, count: width * height)
          p.withUnsafeMutableBytes {
            target.getBytes(
              $0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
              mipmapLevel: 0)
          }
          var colors = Set<UInt32>()
          for pixel in p {
            colors.insert(pixel)
            if colors.count > 64 { break }
          }
          guard colors.count > 64 else { throw Failure.image }
          if RegionalAtlas.landscape && (verifyWalk || name == "region-market" || name == "region-monsoon") {
            guard MarketSurveyImage.showsStreet(p, width: width, height: height) else { throw Failure.image }
          }
          if controls && name == "region-no-mirror" { disabledMirror = p }
          if controls && name == "region-monsoon" {
            guard let previous = disabledMirror, previous.count == p.count else { throw Failure.image }
            let changes = zip(previous,p).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
            print("Wet market mirror changed \(changes) of \(p.count) pixels")
            guard changes >= 64, changes < p.count/4 else { throw Failure.image }
            disabledMirror = nil
          }
          if deferredNames.contains(name) {
            guard pendingLaunchImages.count < launchImageLimit, p.count <= (launchImageLimit == 8 ? 1920 * 1080 : 3840 * 2160) else { throw Failure.image }
            pendingLaunchImages.append((p, width, height, name))
          } else {
            try export.write(p, width: width, height: height, name: name + ".png")
          }
        }
      }
    }
    if study == .varshaRoute {
      guard let export else { throw Failure.image }
      var bookmark = try VarshaCapture(replayMode, export: export)
      var rendered = 0
      var remaining: Set<String> = [
        "shop-oblique", "threshold", "pour", "chai-ready", "seated", "drive", "exit", "restart"
      ]
      var stages: ArraySlice<StreetRouteObjective.Stage> = [.visitRoom, .driveToMarker, .complete, .visitRoom]
      var previous: StreetRouteObjective.Stage?
      let studyHands = replayMode == .ordinary && environment["MR_CONTACT_VIEWS"] == "1"
      let motion = replayMode == .ordinary && environment["MR_PERFORMANCE_REPLAY"] == "1"
      let response = replayMode == .ordinary && environment["MR_HUMAN_RESPONSE"] == "1"
      let districtViews = replayMode == .ordinary && environment["MR_DISTRICT_VIEWS"] == "1"
      guard !(studyHands || motion || response || districtViews) || !profileRenderPasses else { throw Failure.route }
      var motionStep = 0
      var contact = 0
      try replay(layout: layout, route: .through, eachStep: { state, objective in
        // Optional four-second inspection at half the simulation cadence.
        // Observe without changing input, save state, or the main timing set.
        if motion && motionStep < 240 && (motionStep > 0 || state.teaReach > 0) {
          if motionStep.isMultiple(of: 2) {
            let view = QuarterViewpoint(eye:[20.10,1.53,4.78], target:[19.37,1.42,4.10])
            try render(state, String(format:"performance-%03d",motionStep/2),
                       recordTiming:false, observation:view)
          }
          motionStep += 1
        }
        // Observe the live reach, interrupted withdrawal, late pour and release.
        // Never alter simulation inputs or include these diagnostics in timings.
        if studyHands && contact < 4 {
          let checkpoint: String?
          switch contact {
          case 0 where state.teaReach >= 0.7: checkpoint = "reach"
          case 1 where state.teaFill > 0 && state.teaReach < 0.6: checkpoint = "pause"
          case 2 where state.teaFill > 0.92 && state.dispensing: checkpoint = "expression"
          case 3 where state.teaFill == 1 && state.teaReach == 0: checkpoint = "release"
          default: checkpoint = nil
          }
          if let checkpoint {
            let view: QuarterViewpoint
            switch checkpoint {
            case "expression":
              view = QuarterViewpoint(eye:[19.83,1.675,4.23], target:[19.30,1.619,4.05])
            case "release":
              view = QuarterViewpoint(eye:[19.90,1.16,4.99], target:[19.38,1.04,4.30])
            default:
              view = QuarterViewpoint(eye:[19.94,1.61,4.82], target:[19.32,1.465,4.05])
            }
            try render(state, checkpoint, recordTiming:false, observation:view)
            contact += 1
          }
        }
        if previous != objective.stage {
          guard stages.popFirst() == objective.stage else { throw Failure.route }
          previous = objective.stage
        }
      }) { state, name in
        guard let name, remaining.remove(name) != nil else { return }
        guard let previous else { throw Failure.route }
        if try bookmark.shouldRender(name, scene: state.scene, stage: previous) {
          try render(state, name)
          if districtViews,
             name == "drive" || name == "shop-oblique" || name == "threshold" {
            for condition in DistrictStudy.conditions {
              var probe = state
              probe.daylightSeconds = condition.clock
              probe.weather = QuarterWeather()
              probe.weather.advance(condition.shower)
              try render(probe, name+"-"+condition.name, recordTiming:false)
              if name == "shop-oblique" {
                let street = QuarterViewpoint(eye:[6.92,1.10,10.8],target:[8.15,0.36,5.5])
                try render(probe,"gutter-"+condition.name,recordTiming:false,observation:street)
              }
            }
          }
          if name == "pour", response {
            // Hold input, camera and pose fixed. These are isolated material
            // controls, independent of the actor's actual shelter history.
            let view = QuarterViewpoint(eye:[19.94,1.61,4.82], target:[19.32,1.465,4.05])
            var probe = state
            var shower = QuarterWeather()
            shower.advance(53)
            var air = CastClimate()
            for _ in 0..<720 { air.advance(weather:shower,covered:false,dt:1/60) }
            let dry = CastClimate()
            guard air.moisture > 0.8 else { throw Failure.route }
            for (label,climate) in [("dry",dry),("wind",CastClimate(windFrom:air,moistureFrom:dry)),
                ("damp",CastClimate(windFrom:dry,moistureFrom:air)),("rain",air)] {
              probe.kavyaClimate = climate
              try render(probe,"human-"+label,recordTiming:false,observation:view)
            }
            for _ in 0..<720 { air.advance(weather:shower,covered:true,dt:1/60) }
            guard air.moisture < 0.5 else { throw Failure.route }
            probe.kavyaClimate = air
            try render(probe,"human-shelter",recordTiming:false,observation:view)
            probe.daylightSeconds = 330
            probe.weather = shower
            try render(probe,"human-dusk",recordTiming:false,observation:view)
          }
          if name == "pour", replayMode == .ordinary, environment["MR_PORTRAIT_VIEWS"] == "1" {
            try render(state, "head-day", recordTiming:false, observation:QuarterViewpoint(
              eye:[19.83,1.675,4.23], target:[19.30,1.619,4.05]))
          }
          rendered += 1
        }
      }
      guard (!motion || motionStep == 240), (!studyHands || contact == 4) else { throw Failure.route }
      guard remaining.isEmpty, stages.isEmpty, bookmark.pending == nil else { throw Failure.route }
      if TeaStudy.capture && replayMode == .ordinary {
        var sound = TeaSound()
        var maxMarks = 0
        var views: Set<String> = ["shop-oblique","threshold","counter-study","chai-ready"]
        try replay(layout: layout, route: .through, storm: true, eachStep: { state, _ in
          if state.time < 40 && state.restartCount == 0 { try sound.append(state) }
          maxMarks = max(maxMarks,state.teaStudy.trail.marks.count)
        }) { state, name in
          guard let name, views.remove(name) != nil else { return }
          try render(state, "storm-"+name)
          if environment["MR_TEA_ASSET_VIEWS"] == "1" && name == "threshold" {
            try render(state, "joinery", recordTiming:false, observation:QuarterViewpoint(
              eye: [11.95,1.58,3.15], target: [19.42,1.55,6.75]))
          }
          if name == "counter-study" {
            let close = QuarterViewpoint(eye: [19.16,1.32,4.79], target: [19.78,1.177,4.25])
            try render(state, "detail", observation: close, accumulate:true)
            if TeaHistory.requested {
              guard !renderer.teaPaired else { throw Failure.image }
              try render(state, "pair-first", recordTiming:false, observation:close, accumulate:true)
              guard renderer.teaPaired else { throw Failure.image }
              try render(state, "pair-second", recordTiming:false, observation:close, accumulate:true)
              guard renderer.teaPaired else { throw Failure.image }
              try render(state, "pair-cut", recordTiming:false, accumulate:true)
              guard !renderer.teaPaired else { throw Failure.image }
              try render(state, "pair-return", recordTiming:false, observation:close, accumulate:true)
              guard !renderer.teaPaired else { throw Failure.image }
            }
            if environment["MR_PORTRAIT_VIEWS"] == "1" {
              try render(state, "head-rain", recordTiming:false, observation:QuarterViewpoint(
                eye:[19.83,1.675,4.23], target:[19.30,1.619,4.05]))
            }
            if environment["MR_TEA_ASSET_VIEWS"] == "1" {
              try render(state, "portrait", recordTiming:false, observation:QuarterViewpoint(
                eye: [19.94,1.61,4.82], target: [19.32,1.465,4.05]))
              if environment["MR_TEA_FACE_VIEW"] == "1" {
                try render(state, "face", recordTiming:false, observation:QuarterViewpoint(
                  eye: [19.71,1.565,4.15], target: [19.30,1.55,4.05]))
              }
            }
          }
        }
        guard views.isEmpty, !sound.pcm.isEmpty else { throw Failure.route }
        try sound.wave().write(to: export.directory.appendingPathComponent("rain.wav"), options: .withoutOverwriting)
        print("Opaque building pipeline",renderer.usesSolidShading)
        print("Tea study: 5 extra views, enabled",TeaStudy.enabled,"GPU ms",timings,"peak marks",maxMarks,"audio bytes",sound.pcm.count)
      }
      print("Varsha 250 m: visited eight checkpoints, rendered \(rendered) views and restarted.")
      return
    }
    if study == .hands {
      try handMotion(layout: layout) { state, pace, tick in
        guard tick.isMultiple(of: 2) else { return }
        let p = state.scene.player.position
        let hip = V3(p.x, QuarterSession.floor(at: p) + 0.90, p.y)
        for side: Float in [-1, 1] {
          let target = hip + V3(0.20 * side, 0, 0.05)
          let eye = target + V3(0.67 * side, 0.04, 0.24)
          let name = String(format: "hand-%@-%@-%04d", pace, side > 0 ? "left" : "right", tick / 2)
          try render(state, name, observation: QuarterViewpoint(eye: eye, target: target))
        }
      }
      return
    }
    if study == .locomotion {
      try locomotionFrames(layout: layout) { try render($0, $1) }
      func report(_ label: String, _ samples: [Double]) {
        guard !samples.isEmpty else { return }
        let ordered = samples.sorted()
        let median = ordered[(ordered.count - 1) / 2]
        let p95 = ordered[(ordered.count - 1) * 95 / 100]
        print(String(format: "%@ %d samples, median %.3f ms, p95 %.3f ms",
                     label, ordered.count, median, p95))
      }
      report("Turn encode", turnEncodeTimes)
      report("Turn GPU", turnGPUTimes)
      return
    }
    if regionalSurvey && environment["MR_STREAM_TRAVEL_QA"] == "1" {
      guard traceCity, !renderer.useMetal4Scene, !profileRenderPasses else { throw Failure.route }
      let requireReady = environment["MR_REQUIRE_READY_EDGES"] == "1"
      var hits = 0, synchronous = 0, frames = 0, peakSectors = 0, geometry = 0, metal = 0
      try RegionalCrossingQA.drive(layout:layout) { state, label, crossed in
        let before = crossed ? renderer.groundSurvey?.0 : nil
        try render(state,nil,timingOnly:true)
        frames += 1
        guard timings.count == frames, cpuEncode.count == frames else { throw Failure.gpu }
        let usage = renderer.regionalBudget
        peakSectors = max(peakSectors,usage.sectors)
        geometry = max(geometry,usage.bytes)
        metal = max(metal,Int(renderer.device.currentAllocatedSize))
        guard crossed, let cpu = cpuEncode.last, let gpu = timings.last else { return }
        if let before, let after = renderer.groundSurvey?.0 {
          hits += after.consumed-before.consumed
          synchronous += after.synchronous-before.synchronous
        }
        print("Ground crossing",label,"frame",frames,"encodeMS",cpu,"gpuMS",gpu)
      }
      guard peakSectors <= 25, let gpu = FrameStatistics(milliseconds:timings,budget:1000/60) else { throw Failure.route }
      print("Ground route",frames,"peak sectors",peakSectors,"geometry",geometry,"sampled Metal",metal,
            "gpu p50",gpu.medianMilliseconds,"gpu p95",gpu.p95Milliseconds)
      if let (stats,usage) = renderer.groundSurvey {
        print("Road preview",stats,"peak staging",usage.peakEstimatedByteCount,
              "peak leases",usage.peakLiveLeaseCount,"crossing hits",hits,"on demand",synchronous)
        guard stats.peakJobs <= RegionalGroundAhead.limit, usage.peakLiveLeaseCount <= RegionalGroundAhead.limit,
              stats.uploadFailures == 0, stats.rolledBack == 0,
              hits+synchronous == 30, !requireReady || synchronous == 0 else { throw Failure.route }
      } else if requireReady { throw Failure.route }
      renderer.discardGroundPreview()
      reportCity()
      return
    }
    if regionalSurvey && environment["MONSOON_LAUNCH_QA"] == "1", export != nil {
      var checkpoints: Set<String> = ["idle","prompt","reply","pour","chai-packed","driver-latch","seated",
        "first-turn","east-road","quay-approach","parked","idris","handle","handed-over","stern-line","stern-slack","bow-line","bow-slack","leaving","channel","reset"]
      if PhotoCastPreview.isEnabled(in:layout) { checkpoints.insert("phone") }
      checkpoints.formUnion(HarbourRunQA.crossings.map { "seam-\($0)" })
      var seen = Set<String>()
      let crossings = Set(HarbourRunQA.crossings.filter { $0 % 200 == 1 }.map { "seam-\($0)" })
      var ready = 0, synchronous = 0
      let size = try HarbourRunQA.outputSize(environment["MR_LAUNCH_HEIGHT"])
      let target: (any MTLTexture)?
      if let size {
        guard !renderer.useMetal4Scene, HarbourRunQA.crossings.isEmpty else { throw Failure.route }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
          width:size.x,height:size.y,mipmapped:false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let output = renderer.device.makeTexture(descriptor:descriptor) else { throw Failure.gpu }
        target = output
      } else { target = nil }
      let policy = target != nil && RegionalResolution.enabled ? RegionalResolution(device:renderer.device) : nil
      // Named checkpoints inside a motion window are one command, one
      // feedback sample and one image. Never advance the policy twice.
      let shared = ["handle":"motion-handoff","bow-line":"motion-bow","bow-slack":"motion-bow",
                    "stern-line":"motion-stern","stern-slack":"motion-stern"]
      if target != nil && environment["MR_DEFER_MOTION_PNG"] == "1" {
        deferredNames = Set(shared.keys.map { "launch-" + $0 })
        deferredNames.insert("launch-idris")
        if environment["MR_DEFER_TRANSITION_PNG"] == "1", let target,
           target.width <= 1920, target.height <= 1080 {
          launchImageLimit = 8
          deferredNames.formUnion(["launch-east-road","launch-handed-over"])
        }
      }
      var motionCounts = [String:Int]()
      // Serial QA only. Stop before readback and PNG export. This interval
      // includes the simulation tick but has no drawable or display wait.
      try replay(layout:layout,route:.lastLaunch,launchMotion:target != nil,launchStepBegan:{
        launchStart = ProcessInfo.processInfo.systemUptime
        launchCompletion = nil
      }) { state, label in
        guard let label else { return }
        let capture = checkpoints.contains(label)
        let motion = label.hasPrefix("motion-") ? label : shared[label]
        guard capture || (target != nil && motion != nil) else { return }
        let before = crossings.contains(label) ? renderer.groundSurvey?.0 : nil
        let count = timings.count
        try render(state,capture ? "launch-" + label : nil,timingOnly:!capture,timingTarget:target,adaptive:policy)
        if target != nil {
          guard timings.count == count+1, let ms = timings.last,
                policy == nil || policy?.lastDecision != nil else { throw Failure.gpu }
          if let motion {
            guard let frame = launchCompletion, frame.elapsed.isFinite, frame.elapsed > 0 else { throw Failure.gpu }
            print("Launch serial",motion,"stepToCompletionMS",frame.elapsed,"encodeMS",frame.encode,"avoided",frame.avoided)
            launchCompletion = nil
            motionCounts[motion,default:0] += 1
            print("Launch motion",motion,motionCounts[motion,default:0],"gpuMS",ms)
          }
        }
        guard capture else { return }
        if let before, let after = renderer.groundSurvey?.0 {
          ready += after.consumed-before.consumed
          synchronous += after.synchronous-before.synchronous
        }
        seen.insert(label)
      }
      guard seen == checkpoints else { throw Failure.route }
      if !deferredNames.isEmpty {
        guard let export, Set(pendingLaunchImages.map { $0.name }) == deferredNames else { throw Failure.image }
        for image in pendingLaunchImages {
          try export.write(image.pixels, width: image.width, height: image.height, name: image.name + ".png")
        }
      }
      if target != nil {
        guard motionCounts == ["motion-drive":90,"motion-handoff":43,"motion-bow":42,
                               "motion-stern":42,"motion-departure":90],
              timings.count == 307 + checkpoints.count - shared.count else { throw Failure.route }
      }
      if !HarbourRunQA.crossings.isEmpty, let (stats,usage) = renderer.groundSurvey {
        print("Road preview",stats,"peak staging",usage.peakEstimatedByteCount,
              "peak leases",usage.peakLiveLeaseCount,"current",usage.liveLeaseCount,
              "crossing hits",ready,"on demand",synchronous)
        guard stats.peakJobs <= RegionalGroundAhead.limit, usage.peakLiveLeaseCount <= RegionalGroundAhead.limit,
              stats.uploadFailures == 0, stats.rolledBack == 0,
              ready+synchronous == 5*crossings.count else { throw Failure.route }
        if environment["MR_REQUIRE_READY_EDGES"] == "1", synchronous > 0 { throw Failure.route }
      } else if environment["MR_REQUIRE_READY_EDGES"] == "1" {
        throw Failure.route
      }
      reportCity()
      print("Last Launch replay · \(seen.count) player-camera checkpoints")
      return
    }
    if regionalSurvey && environment["MONSOON_SKY_QA"] == "1" {
      let errors = try verifyWeatherUpdates(queue:renderer.queue)
      print("HDR sky peak errors",errors)
      return
    }
    if regionalSurvey && environment["MONSOON_PHYSICS_QA"] == "1", export != nil {
      try QuarterPhysicsSurvey.run(layout) { state, name, viewpoint in
        try render(state, name, observation: viewpoint)
      }
      return
    }
    let phoneSurvey = environment["MONSOON_PHONE_QA"] == "1"
    if regionalSurvey && (phoneSurvey || environment["MONSOON_PHOTO_CAST_QA"] == "1"), export != nil {
      let full = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm_srgb, width: 3840, height: 2160, mipmapped: false)
      full.usage = .renderTarget
      full.storageMode = .private
      guard let target = renderer.device.makeTexture(descriptor: full) else { throw Failure.gpu }
      func capture(_ state: QuarterSession, _ name: String, _ viewpoint: QuarterViewpoint?) throws {
        if ["phone-screen", "phone-rain", "phone-night", "kavya-face-daylight", "kavya-face-rain"].contains(name) {
          full.storageMode = .shared
          guard let detailTarget = renderer.device.makeTexture(descriptor: full) else { throw Failure.gpu }
          try render(state, name, timingTarget: detailTarget, observation: viewpoint)
          return
        }
        try render(state, name, observation: viewpoint)
        let profile = ["kavya-rain-wet-cloth", "idris-rain-wet-cloth", "phone-idle", "phone-held",
                       "kavya-motion-030", "kavya-motion-245"]
        guard profile.contains(name) else { return }
        for _ in 0..<4 { try render(state, nil, timingOnly: true, timingTarget: target, observation: viewpoint) }
        let start = timings.count
        for _ in 0..<24 { try render(state, nil, timingOnly: true, timingTarget: target, observation: viewpoint) }
        let samples = Array(timings[start...])
        guard samples.count == 24, let stats = FrameStatistics(milliseconds: samples, budget: 1000/60)
        else { throw Failure.gpu }
        print(String(format: "%@ · 3840×2160 · 24 warm \(clockLabel) commands · p50 %.3f, p95 %.3f, max %.3f ms · Metal allocated %.1f MiB · %d palette joints",
                     name, stats.medianMilliseconds, stats.p95Milliseconds, stats.maxMilliseconds,
                     Double(renderer.device.currentAllocatedSize) / 1_048_576, renderer.sampledSkeletalJointCount))
      }
      if phoneSurvey { try PhoneSurvey.run(layout, sample: capture) }
      else { try PhotoCastSurvey.run(layout) { try capture($0, $1, $2) } }
      return
    }
    if regionalSurvey && environment["MONSOON_REGIONAL_HOMES_QA"] == "1", export != nil {
      try RegionalHomeSurvey.run(layout) { try render($0, $1) }
      return
    }
    if regionalSurvey && environment["MONSOON_PATIL_QA"] == "1", export != nil {
      try PatilWindowSurvey.run(layout) { try render($0,$1) }
      return
    }
    if regionalSurvey && environment["MONSOON_ERRANDS_QA"] == "1", export != nil {
      try HouseholdErrandSurvey.run(layout) { try render($0,$1) }
      return
    }
    let sangamShop = environment["MONSOON_SANGAM_SHOP_QA"] == "1"
    if regionalSurvey && (sangamShop || environment["MONSOON_HOUSEHOLDS_QA"] == "1"), export != nil {
      let profile = environment["MONSOON_HOUSEHOLD_PROFILE"] == "1"
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
        width: 3840, height: 2160, mipmapped: false)
      descriptor.usage = .renderTarget
      descriptor.storageMode = .private
      let target = profile ? renderer.device.makeTexture(descriptor: descriptor) : nil
      if profile && target == nil { throw Failure.gpu }
      func sample(_ state: QuarterSession, _ name: String, _ view: QuarterViewpoint?) throws {
        try render(state, name, observation: view)
        guard let target, sangamShop || ["household-home-family", "household-worker-commute", "household-worker-at-counter"].contains(name) else { return }
        try render(state, nil, timingOnly: true, timingTarget: target, observation: view)
        let start = timings.count
        for _ in 0..<24 { try render(state, nil, timingOnly: true, timingTarget: target, observation: view) }
        let samples = Array(timings[start...])
        guard samples.count == 24, let stats = FrameStatistics(milliseconds: samples, budget: 1000/60) else { throw Failure.gpu }
        print(String(format: "%@ · 3840×2160 · 24 warm \(clockLabel) commands · %d nearby household residents · p50 %.3f, p95 %.3f, max %.3f ms",
                     name, state.householdLife.local.count, stats.medianMilliseconds, stats.p95Milliseconds, stats.maxMilliseconds))
      }
      if sangamShop {
        try SangamShopSurvey.run(layout, sample: sample)
      } else {
        try HouseholdSurvey.run(layout) { try sample($0, $1, nil) }
      }
      return
    }
    if regionalSurvey, let export {
      let full = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm_srgb, width: 3840, height: 2160, mipmapped: false)
      full.usage = .renderTarget
      full.storageMode = .private
      guard let fullResolution = renderer.device.makeTexture(descriptor: full) else { throw Failure.gpu }
      if !DenseCoast.enabled { try RegionalSurvey.overview(export) }
      if environment["MR_REGIONAL_VIEWS"] == "1" {
        // Diagnostic cameras use the same streaming window as the nearby actor.
        // Keep their GPU times out of the existing 38-view traversal.
        let lane = RegionalAtlas.surface([1161,283])
        let tower = RegionalAtlas.ground([1184,210])
        let shed = RegionalAtlas.ground([1881,403.9])
        let station = RegionalAtlas.ground([720,-1264])
        let road = RegionalAtlas.carriageway([1990,324]).height
        var views: [(String,V3,V3)] = [
          ("fort",[-2190,260,-1280],[-2390,160,-1465]),
          ("farms",[-268,216,-1330],[-402,60,-1550]),
          ("mole",[2206,6.6,439],[2244,1.7,529]),
          ("tidal",[-2020,325,615],[-2080,0,-52]),
          ("ridge",[1290,1720,-1860],[1650,640,-2690]),
          ("bay",[932,207,724],[760,0,332]),
          ("service",[1162,lane+1.72,293.6],[1183,lane+1.6,290]),
          ("shopfront",[1173,lane+1.56,283],[1167,lane+1.68,279]),
          ("market",[1161,lane+1.65,283],[1176,lane+2,277]),
          ("monsoon",[1161,lane+1.65,283],[1176,lane+2,277]),
          ("arcade",[1170,lane+3,295],[1170,lane+3,277]),
          ("towers",[1218,tower+18,306],[1184,tower+14,210]),
          ("port",[1872,shed+6,355],[1881,shed+4,403.9]),
          ("station",[734,station+4,-1229],[720,station+4,-1264]),
          // Look upstream from over the channel, clear of the east bank.
          ("rapids",[-380,58,-2186],[-280,31,-2260]),
          ("road",[1990,road+3.5,324],[1950,road+0.8,313.84]),
          ("dusk",[1872,shed+6,355],[1881,shed+4,403.9])
        ]
        if environment["MR_DISTRICT_STUDY"] == "1" && !RegionalAtlas.rebuilt {
          views += views.filter { $0.0 == "towers" || $0.0 == "station" }
            .map { ($0.0+"-evening",$0.1,$0.2) }
          for name in ["forecast-clear","forecast-rain","forecast-drying"] {
            views.append((name,[734,station+4,-1229],[720,station+4,-1264]))
          }
          for name in ["commute","commute-later"] {
            views.append((name,[116.7,1.66,62],[120.1,1.11,76]))
          }
        }
        if RegionalAtlas.landscape && environment["MR_REGIONAL_TRADE_VIEWS"] == "1" {
          let siding = RegionalAtlas.meshGround([655,-1278])
          let gallery = RegionalAtlas.meshGround([-2398,-1288])
          let quay = RegionalAtlas.ground([1970,438])
          views += [
            ("siding",[676,siding+5,-1259],[655,siding+2,-1278]),
            ("gallery",[-2390,gallery+10,-1255],[-2398,gallery+6,-1289]),
            ("gantry",[2014,quay+19,490],[1981,quay+12,438]),
            ("flyover",[1322,tower+26,325],[1245,tower+16,255])
          ]
        }
        if DenseCoast.enabled {
          views.removeAll { !DenseCoast.bounds.contains([$0.1.x,$0.1.z]) }
        }
        if DenseCoast.enabled || environment["MR_COAST_VIEWS"] == "1" {
          let approach = RegionalAtlas.meshGround([1106,189])
          let porch = RegionalAtlas.meshGround([1165,325])
          let south = RegionalAtlas.meshGround([1193,369])
          views += [
            ("approach",[1106,approach+2,189],[1106,lane+4,279]),
            ("promenade",[1165,porch+1.66,325],[1177,porch+4,330]),
            ("rainfront",[1165,porch+1.66,325],[1177,porch+4,330]),
            ("crossing",[1193,south+1.65,369],[1214,south+5,378]),
            ("lanes",[1193,south+8,350],[1193,lane+4,277]),
            ("quarter",[1245,lane+104,433],[1181,lane+1,276]),
            ("palms",[1156,lane+4,293],[1173,porch+5,330])
          ]
        }
        for (name,eye,target) in views {
          var probe = QuarterSession(layout)
          probe.scene.player.position = [eye.x,eye.z]
          // Keep the player behind low survey lenses. Still draw the avatar
          // and its shadows. The walk below uses the interactive follow camera.
          let direction = SIMD2<Float>(target.x-eye.x, target.z-eye.z)
          if eye.y - QuarterSession.floor(at: probe.scene.player.position, layout: layout) < 2.3 {
            guard simd_length_squared(direction) > 0.001 else { throw Failure.route }
            probe.scene.player.position -= simd_normalize(direction) * 2.5
          }
          if name.hasPrefix("forecast-") {
            probe.weather = QuarterWeather(seed:10)
            probe.weather.advance(name == "forecast-rain" ? 32 : name == "forecast-drying" ? 61 : 0)
          }
          if name == "commute-later" {
            for _ in 0..<90 { probe.advance(StreetSimulation.fixedStep) }
          }
          if name == "dusk" || name == "monsoon" || name == "rainfront" || name.hasSuffix("-evening") {
            probe.weather.advance(60)
            probe.daylightSeconds = 360
          }
          if RegionalAtlas.CoastMarket.detailed && ["market","arcade","monsoon","shopfront","service"].contains(name) {
            probe.regionalLife.market.step(Float(StreetSimulation.fixedStep), scene:probe.scene)
          }
          if environment["MR_VEHICLE_MOTION_STUDY"] == "1", name == "towers" {
            let sequence = try RegionalReconstruction(device:renderer.device,width:image.width,
                                                      height:image.height,useTemporal:true)
            sequence.vehicleMotion = true
            var drive = QuarterSession(layout)
            let origin = SIMD2<Float>(2175,369)
            drive.scene.player.position = origin + [-4,0]
            let y = QuarterSession.floor(at:origin)
            let camera = QuarterViewpoint(eye:[origin.x+8,y+2,origin.y],target:[origin.x,y+0.8,origin.y])
            for i in 0...3 {
              drive.scene.car = Pose(position:origin+[0,i == 3 ? 0 : Float(i)*0.25],heading:.pi)
              sequence.reset = i == 0 || i == 3
              try render(drive,"vehicle-motion-\(i)",recordTiming:false,observation:camera,reconstruction:sequence)
              guard let pass = sequence.temporal, pass.lastReset == sequence.reset,
                    let copy = renderer.queue.makeCommandBuffer(),
                    let data = renderer.device.makeBuffer(length:pass.inputWidth*pass.inputHeight*4,options:.storageModeShared),
                    let blit = copy.makeBlitCommandEncoder() else { throw Failure.gpu }
              blit.copy(from:pass.motion,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),
                        sourceSize:MTLSize(width:pass.inputWidth,height:pass.inputHeight,depth:1),
                        to:data,destinationOffset:0,destinationBytesPerRow:pass.inputWidth*4,
                        destinationBytesPerImage:data.length)
              blit.endEncoding()
              copy.commit()
              copy.waitUntilCompleted()
              guard copy.status == .completed else { throw Failure.gpu }
              let values = data.contents().assumingMemoryBound(to:Float16.self)
              let moving = (0..<(data.length/4)).filter { abs(values[2*$0]) > 1 }.count
              print("Rigid car motion · frame \(i) · \(moving) pixels over one input pixel")
              guard sequence.reset ? moving == 0 : moving >= 32 else { throw Failure.gpu }
            }
          }
          if environment["MR_RECONSTRUCTION_STUDY"] == "1", name == "towers" {
            guard profiler == nil else { throw Failure.route }
            let w = image.width, h = image.height
            let camera = QuarterViewpoint(eye:eye,target:target)
            let baseline = try HDRSpatialUpscalePass(device:renderer.device,inputWidth:w/2,inputHeight:h/2,
              outputWidth:w,outputHeight:h,maximumOutputBytes:64 << 20)
            try render(probe,"spatial-reference",recordTiming:false,observation:camera,spatial:baseline)
            let bridge = try RegionalReconstruction(device:renderer.device,width:w,height:h,useTemporal:false)
            try render(probe,"spatial-metal4",recordTiming:false,observation:camera,reconstruction:bridge)
            let sequence = try RegionalReconstruction(device:renderer.device,width:w,height:h,useTemporal:true)
            let samples: [SIMD2<Float>] = [[0,0],[-0.25,0.25],[0.25,-0.25],[0.125,0.375]]
            for i in 0...8 {
              let offset = V3(i == 8 ? 0 : Float(i)*0.16,0,0)
              sequence.jitter = samples[i % samples.count]
              sequence.reset = i == 0 || i == 8
              try render(probe,"temporal-\(i)",recordTiming:false,
                observation:QuarterViewpoint(eye:eye+offset,target:target+offset),reconstruction:sequence)
              guard sequence.temporal?.lastReset == sequence.reset else { throw Failure.gpu }
            }
            // Reject mismatched targets before encoding. Native recovery uses a fresh command.
            guard let invalid = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
            do {
              try renderer.encode(probe,into:fullResolution,command:invalid,reconstruction:sequence,observation:camera)
              throw Failure.gpu
            } catch QuarterDrawError.command {}
            try render(probe,"reconstruction-recovery",recordTiming:false,observation:camera)
            print("Regional reconstruction · Metal 4 spatial and nine temporal frames · reset and rejection passed")
          }
          if RegionalResolution.enabled && RegionalAtlas.landscape && name == "towers" {
            let adaptive = RegionalResolution(device:renderer.device)
            let camera = QuarterViewpoint(eye:eye,target:target)
            full.storageMode = .shared
            guard let audit = renderer.device.makeTexture(descriptor:full) else { throw Failure.gpu }
            full.storageMode = .private
            for index in 0..<22 {
              let label = [0:"adaptive-start", 6:"adaptive-middle", 10:"adaptive-floor", 13:"adaptive-middle-detail", 21:"adaptive-end"][index]
              try render(probe,label,timingOnly:true,timingTarget:audit,recordTiming:false,
                         observation:camera,adaptive:adaptive)
            }
            // Inject a scaler refusal and exercise the same-size native and resize paths.
            adaptive.abandon()
            try render(probe,"adaptive-restored",timingTarget:audit,recordTiming:false,
                       observation:camera,adaptive:adaptive,requireNative:true)
            try render(probe,"adaptive-recovery",recordTiming:false,observation:camera,
                       adaptive:adaptive,requireNative:true)
          }
          if name == "towers", environment["MR_FRAME_OVERLAP"] == "1" {
            guard renderer.schedulesScene, image.storageMode == .shared else { throw Failure.route }
            let cameras = [QuarterViewpoint(eye:eye,target:target),
                           QuarterViewpoint(eye:eye+[4,0,0],target:target)]
            func pixels(_ texture: any MTLTexture) -> [UInt32] {
              var result = [UInt32](repeating:0,count:texture.width*texture.height)
              result.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!,bytesPerRow:texture.width*4,
                                 from:MTLRegionMake2D(0,0,texture.width,texture.height),mipmapLevel:0)
              }
              return result
            }
            var control = [[UInt32]]()
            for camera in cameras {
              try render(probe,nil,timingOnly:true,recordTiming:false,observation:camera)
              control.append(pixels(image))
            }
            guard control[0] != control[1] else { throw Failure.image }
            let start = ProcessInfo.processInfo.systemUptime
            for _ in 0..<4 {
              try autoreleasepool {
                var pair = [(Metal4Frame, any MTLCommandBuffer, any MTLTexture)]()
                for camera in cameras {
                  guard let cmd = renderer.queue.makeCommandBuffer(),
                        let destination = renderer.device.makeTexture(descriptor:d) else { throw Failure.gpu }
                  try renderer.encode(probe,into:destination,command:cmd,observation:camera)
                  guard let frame = renderer.submittedFrame else { throw Failure.gpu }
                  pair.append((frame,cmd,destination))
                }
                // Keep both output commands uncommitted until both frames own slots.
                for (_,cmd,_) in pair { cmd.commit() }
                for (index,item) in pair.enumerated() {
                  guard item.0.waitForCompletion(timeout:.now()+5), item.1.status == .completed,
                        pixels(item.2) == control[index] else { throw Failure.image }
                }
              }
            }
            print("Regional overlap · 4 pairs matched both cameras · \((ProcessInfo.processInfo.systemUptime-start)*1000) ms including readback")
          }
          if name == "market", environment["MR_PERFORMER_STUDY"] == "1" {
            guard renderer.performerReady else { throw Failure.route }
            var study = probe
            for i in 0..<3 {
              if i > 0 {
                for _ in 0..<18 {
                  study.regionalLife.market.step(Float(StreetSimulation.fixedStep), scene:study.scene)
                }
              }
              guard let shopper = study.regionalLife.market.walkers.first(where: { $0.index == 1 })
              else { throw Failure.route }
              let p = shopper.pose.position
              let center = V3(p.x,QuarterSession.floor(at:p)+0.86,p.y)
              let camera = QuarterViewpoint(eye:center+[2.1,0.42,1.15],target:center)
              try render(study,"market-performer-\(i)",recordTiming:false,observation:camera)
              if i == 0 {
                let head = center + V3(0,0.67,0)
                let portrait = QuarterViewpoint(eye:head+[0.77,0.06,0.42],target:head)
                try render(study,"market-performer-detail",recordTiming:false,observation:portrait)
              }
              print("Performer sample",i,shopper.pose.pace,shopper.pose.cycle)
            }
          }
          if name == "port", environment["MR_PERFORMER_STUDY"] == "1" {
            let camera = QuarterViewpoint(eye:eye,target:target)
            try render(probe,nil,timingOnly:true,recordTiming:false,observation:camera)
            guard !renderer.performerReady else { throw Failure.route }
            var back = probe
            back.scene.player.position = [1161,283]
            back.regionalLife.market.step(Float(StreetSimulation.fixedStep),scene:back.scene)
            try render(back,nil,timingOnly:true,recordTiming:false,
                       observation:QuarterViewpoint(eye:[1161,lane+1.65,283],target:[1176,lane+2,277]))
            guard renderer.performerReady else { throw Failure.route }
            print("Performer market exit and re-entry passed")
          }
          if controls && name == "monsoon" {
            try render(probe,"region-no-mirror",recordTiming:false,observation:QuarterViewpoint(eye:eye,target:target))
          }
          try render(probe,"region-"+name,recordTiming:false,
                     observation:QuarterViewpoint(eye:eye,target:target))
          if controls && name == "monsoon" {
            probe.weather.advance(48)
            guard probe.weather.rain == 0 && probe.weather.wetness > 0.8 else { throw Failure.route }
            try render(probe,"region-drying",recordTiming:false,observation:QuarterViewpoint(eye:eye,target:target))
            probe.weather.advance(70)
            guard probe.weather.wetness == 0 else { throw Failure.route }
            try render(probe,"region-dry",recordTiming:false,observation:QuarterViewpoint(eye:eye,target:target))
          }
        }
      }
      if renderer.useMetal4Scene, environment["MR_REGIONAL_VIEWS"] == "1" {
        print("Metal 4 regional depth passes · \(renderer.metal4DepthCount)")
        print("Metal 4 regional HDR passes · \(renderer.metal4ColorCount) main · \(renderer.metal4MirrorCount) mirror")
        guard renderer.metal4DepthCount >= 2, renderer.metal4ColorCount > 0 else { throw Failure.gpu }
      }
      if environment["MR_REGION_CULLING"] == "lod", environment["MR_REGIONAL_VIEWS"] == "1" {
        print("Regional LOD · \(renderer.lodReducedDraws) coarse draws · \(renderer.lodSavedVertices) vertices avoided")
        guard renderer.lodReducedDraws > 0, renderer.lodSavedVertices > 0 else { throw Failure.gpu }
      }
      if environment["MR_REGION_CULLING"] == "gpu", environment["MR_REGIONAL_VIEWS"] == "1" {
        print("Regional GPU culling · \(renderer.indirectPasses) indirect passes")
        guard renderer.indirectPasses > 0 else { throw Failure.gpu }
      }
      if environment["MR_MARKET_WALK"] == "1" {
        // Measure controller-driven movement separately from the regional samples.
        var walk = QuarterSession(layout)
        walk.scene.player.position = [1157,283]
        walk.look(dx:(Float.pi/2-walk.yaw)/0.0028,dy:0)
        walk.input.key(13,pressed:true)
        let first = timings.count
        for frame in 0..<60 {
          walk.advance(StreetSimulation.fixedStep)
          let name = frame % 20 == 0 || frame == 59 ? "walk-\(frame)" : nil
          try render(walk,name,verifyWalk:true,timingOnly:name == nil)
        }
        walk.input.key(13,pressed:false)
        if controls {
          // Sector 20 ends at the sixth shop. Walk across it
          // in both directions with the same follow camera and ordinary culling.
          let resolution = adaptiveSeams ? RegionalResolution(device: renderer.device) : nil
          for east in [true, false] {
            var crossing = MarketCrossing(layout, east: east)
            for sample in 0..<11 {
              crossing.advance()
              let direction = east ? "east" : "west"
              let tick = min(sample * 4, 39)
              try render(crossing.walk, "region-seam-\(direction)-\(tick)", recordTiming:false,
                         adaptive: resolution)
              try crossing.check(anchor: renderer.sectorAnchor, eye: renderer.encodedEye)
            }
            try crossing.finish()
          }
        }
        if environment["MR_MARKET_PRESENTATION"] == "1" {
          try MarketPresentation.run(renderer: renderer, layout: layout, output: export.directory)
        }
        let samples = Array(timings[first...])
        timings.removeSubrange(first...)
        let distance = walk.scene.player.position.x-1157
        guard distance > 0.4, samples.count == 60,
              let gpu = FrameStatistics(milliseconds:samples,budget:1000/30) else { throw Failure.route }
        if RegionalAtlas.CoastMarket.detailed {
          guard walk.regionalLife.market.walkers.count == 4, walk.regionalLife.market.car != nil else {
            throw Failure.route
          }
        }
        print(String(format:"Market walk %.3f metres · 60 \(clockLabel) samples · p50 %.3f p95 %.3f max %.3f ms",
                     distance,gpu.medianMilliseconds,gpu.p95Milliseconds,gpu.maxMilliseconds))
      }
      if environment["MR_SHOP_ROUTE"] == "1" {
        var visit = QuarterSession(layout)
        let x: Float = 1167
        let floor = RegionalAtlas.surface([x,279])
        visit.scene.player.position = [1160,283]
        for _ in 0..<360 { visit.advance(StreetSimulation.fixedStep) }
        let front = QuarterViewpoint(eye:[1168,floor+1.61,284.8],target:[1167,floor+1.9,278])
        if environment["MR_SILK_VIEWS"] == "1" && RegionalAtlas.CoastMarket.showcase {
          let display = QuarterViewpoint(eye:[1169.4,floor+1.54,280.95],target:[1170.18,floor+1.52,278.83])
          let folds = QuarterViewpoint(eye:[1169.19,floor+1.48,276.2],target:[1171.15,floor+1.61,275.19])
          visit.scene.player.position = [1167,278]
          try render(visit,"silk-glass",recordTiming:false,observation:display)
          try render(visit,"silk-folds",recordTiming:false,observation:folds)
          visit.scene.player.position = [1160,283]
        }
        visit.daylightSeconds = 204
        try render(visit,"region-sunset",recordTiming:false,observation:front)
        visit.daylightSeconds = 350
        try render(visit,"region-night",recordTiming:false,observation:front)
        if RegionalAtlas.CoastMarket.showcase {
          for (index,shop) in RegionalAtlas.CoastMarket.openShops.enumerated() {
            let y = RegionalAtlas.CoastMarket.floorLevels[index]
            let view = QuarterViewpoint(eye:[shop,y+1.59,277.6],target:[shop+(index==0 ? 1.6 : -2.55),y+1.42,272.2])
            visit.scene.player.position = [shop,278.54]
            try render(visit,index == 0 ? "room-silk" : "room-books",recordTiming:false,observation:view,accumulate:true)
            guard !renderer.teaPaired else { throw Failure.image }
            visit.advance(StreetSimulation.fixedStep)
            try render(visit,index == 0 ? "paired-silk" : "paired-books",recordTiming:false,observation:view,accumulate:true)
            guard renderer.teaPaired else { throw Failure.image }
          }
        }
        var route = QuarterSession(layout)
        route.scene.player.position = [1140,283]
        route.look(dx:(Float.pi/2-route.yaw)/0.0028,dy:0)
        route.input.key(13,pressed:true)
        let audit = RegionalAtlas.CoastMarket.surfaceStudy && environment["MR_SURFACE_AUDIT"] == "1"
        let initial = route
        var recorded = [[UInt32]]()
        let start = timings.count
        let interval = marketSampleTicks
        for step in 0..<(60*interval) {
          route.advance(StreetSimulation.fixedStep)
          if step.isMultiple(of:interval) {
            if audit { recorded.append(marketState(route)) }
            let p = route.scene.player.position
            let eye = V3(p.x,RegionalAtlas.surface(p)+1.65,p.y)
            let name = step.isMultiple(of:12*interval) ? "street-\(step)" : nil
            try render(route,name,timingOnly:name == nil,observation:QuarterViewpoint(eye:eye,target:eye+[11,0.4,-4]),accumulate:true)
            guard !renderer.teaPaired else { throw Failure.image }
          }
        }
        route.input.key(13,pressed:false)
        if audit {
          var playback = initial
          guard recorded.count == 60 else { throw Failure.route }
          for step in 0..<(60*interval) {
            playback.advance(StreetSimulation.fixedStep)
            if step.isMultiple(of:interval) {
              let snapshot = marketState(playback)
              guard snapshot == recorded[step/interval] else {
                print("Market replay diverged at tick \(step+1)")
                throw Failure.route
              }
              print("Market state \(step+1) \(snapshot)")
            }
          }
          // Explicit serial comparison, outside both timing populations.
          let scaled: HDRSpatialUpscalePass?
          do {
            scaled = try HDRSpatialUpscalePass(device: renderer.device,inputWidth:width*3/4,
              inputHeight:height*3/4,outputWidth:width,outputHeight:height,maximumOutputBytes:16*1024*1024)
          } catch HDRSpatialUpscalePass.Failure.unsupported {
            scaled = nil
          }
          if let scaled {
            try render(visit,"surface-scaled",recordTiming:false,observation:front,spatial:scaled)
            guard !renderer.teaPaired else { throw Failure.image }
          } else { print("Market spatial upscaling unsupported. Using native render.") }
          try render(visit,"surface-native",recordTiming:false,observation:front)
          guard !renderer.teaPaired else { throw Failure.image }
        }
        let travel = route.scene.player.position.x-1140
        let samples = Array(timings[start...])
        timings.removeSubrange(start...)
        guard travel >= 88, samples.count == 60,
              let gpu = FrameStatistics(milliseconds:samples,budget:1000/30) else { throw Failure.route }
        print(String(format:"Street traversal %.2f m · 60 sampled frames · \(clockLabel) median %.3f ms p95 %.3f ms",
                     travel,gpu.medianMilliseconds,gpu.p95Milliseconds))
      }
      if DenseCoast.enabled {
        // The legacy 38-view drive intentionally leaves this map. Keep the
        // market controls above and exercise this layout's own native start.
        var state = QuarterSession(layout)
        guard state.isDenseCoast, state.scene.player.position == DenseCoast.start,
              let door = state.parkedCarApproach else { throw Failure.route }
        try render(state,"coast-start",recordTiming:false)
        // Begin this leg outside boarding range on the driver's side.
        state.scene.player.position = door + [0,1.5]
        state.input.key(13,pressed:true)
        for _ in 0..<60 {
          state.advance(StreetSimulation.fixedStep)
          if simd_distance(state.scene.player.position,door) < 0.16 { break }
        }
        state.input.key(13,pressed:false)
        guard simd_distance(state.scene.player.position,door) < 0.2 else { throw Failure.route }
        state.input.key(14,pressed:true)
        state.advance(StreetSimulation.fixedStep)
        state.input.key(14,pressed:false)
        for _ in 0..<90 { state.advance(StreetSimulation.fixedStep) }
        guard state.scene.driving else { throw Failure.route }
        state.input.key(13,pressed:true)
        for _ in 0..<150 { state.advance(StreetSimulation.fixedStep) }
        state.input.key(13,pressed:false)
        let travel = simd_distance(state.scene.car.position,DenseCoast.vehicle)
        guard travel > 2 else { throw Failure.route }
        try render(state,"coast-drive",recordTiming:false)
        state.input.key(15,pressed:true)
        state.advance(StreetSimulation.fixedStep)
        guard !state.scene.driving, state.scene.player.position == DenseCoast.start,
              state.scene.car.position == DenseCoast.vehicle else { throw Failure.route }
        try render(state,"coast-restart",recordTiming:false)
        let budget = renderer.regionalBudget
        if environment["MR_REGIONAL_VIEWS"] == "1" && coastSectors != 25 { throw Failure.route }
        let allocated = Double(renderer.device.currentAllocatedSize)/1048576
        print("Dense Coast · \(DenseCoast.buildings.count) buildings · \(budget.sectors) resident sectors · \(budget.bytes) geometry bytes")
        print(String(format:"Door, drive %.2f m, restart passed · Metal allocated %.1f MiB",travel,allocated))
        print(String(format:"Completed frames · up to %d sectors · max sampled Metal %.1f MiB",
                     coastSectors,Double(coastBytes)/1048576))
        return
      }
      let passCapture: ((QuarterSession,Int) throws -> Void)? = capturePassMotion ? { state, frame in
        try render(state, String(format: "pass-motion-%04d", frame), recordTiming: false)
      } : nil
      try RegionalSurvey.drive(layout, capturePassMotion: passCapture) { state, name in
        try render(state,name)
        let budget = renderer.regionalBudget
        if name == "kesar-pass" || name == "pass-on-foot" {
          print("\(name) · \(budget.rocks) scanned rock instances · \(budget.rockTextureBytes) rock texture bytes")
        }
        print("\(name) · \(renderer.regionalBudget.sectors) resident sectors · \(renderer.regionalBudget.bytes) geometry bytes")
        if name == "kesar-pass" || name == "pass-on-foot" {
          for target in [image, fullResolution] {
            let start = timings.count
            // Prepare resolution-dependent resources before timing the same pose.
            try render(state,nil,timingOnly:true,timingTarget:target)
            timings.removeSubrange(start...)
            measureRegionalEncode = true
            for _ in 0..<24 { try render(state,nil,timingOnly:true,timingTarget:target) }
            measureRegionalEncode = false
            let warm = Array(timings[start...])
            timings.removeSubrange(start...)
            guard warm.count == 24, regionalEncodeTimes.count == 24,
                  let gpu = FrameStatistics(milliseconds:warm,budget:1000/60),
                  let cpu = FrameStatistics(milliseconds:regionalEncodeTimes,budget:1000/60) else {
              throw Failure.gpu
            }
            print(String(format:"%@ · %d×%d · 24 warm commands · \(clockLabel) p50 %.3f, p95 %.3f, max %.3f ms · encode p50 %.3f, p95 %.3f, max %.3f ms · %d sector geometry bytes",
                         name,target.width,target.height,gpu.medianMilliseconds,gpu.p95Milliseconds,gpu.maxMilliseconds,
                         cpu.medianMilliseconds,cpu.p95Milliseconds,cpu.maxMilliseconds,renderer.regionalBudget.bytes))
            regionalEncodeTimes.removeAll(keepingCapacity:true)
          }
          if environment["MR_PROFILE_4K"] == "1" {
            // Serial only. Every command has drained before reusing the scaler.
            // Never combine offscreen GPU times with display cadence evidence.
            for inputWidth in [2560,1920] {
              do {
                let pass = try HDRSpatialUpscalePass(device:renderer.device,inputWidth:inputWidth,
                  inputHeight:inputWidth*9/16,outputWidth:3840,outputHeight:2160,maximumOutputBytes:64<<20)
                try render(state,nil,timingOnly:true,timingTarget:fullResolution,recordTiming:false,spatial:pass)
                let start = timings.count
                for _ in 0..<24 {
                  try render(state,nil,timingOnly:true,timingTarget:fullResolution,spatial:pass)
                }
                let samples = Array(timings[start...])
                timings.removeSubrange(start...)
                guard samples.count == 24,
                      let gpu = FrameStatistics(milliseconds:samples,budget:1000.0/30) else { throw Failure.gpu }
                print(String(format:"%@ · MetalFX %d×%d → 3840×2160 · 24 warm commands · \(clockLabel) p50 %.3f, p95 %.3f ms · %@",
                  name,inputWidth,pass.inputHeight,gpu.medianMilliseconds,gpu.p95Milliseconds,
                  gpu.p95Milliseconds <= 1000.0/30 ? "within GPU budget only" : "over 30 FPS GPU budget"))
              } catch HDRSpatialUpscalePass.Failure.unsupported {
                print("Spatial MetalFX unavailable for this size. Retaining native output.")
              }
            }
            try render(state,nil,timingOnly:true,timingTarget:fullResolution,recordTiming:false)
          }
        }
      }
      try RegionalSurvey.harbourArrival(layout) { state, name in
        try render(state,name)
        if name == "quay-low-wet-dusk", environment["MR_MIRROR_STUDY"] == "1" {
          try render(state, "quay-mirror", recordTiming: false)
        }
        if name.hasPrefix("quay-sector-") { return }
        let start = timings.count
        for _ in 0..<24 { try render(state,nil,timingOnly:true) }
        let warm = Array(timings[start...])
        timings.removeSubrange(start...)
        guard warm.count == 24, let stats = FrameStatistics(milliseconds:warm,budget:1000/60) else {
          throw Failure.gpu
        }
        print(String(format:"%@ · 24 warm \(clockLabel) commands · p50 %.3f, p95 %.3f, max %.3f ms · %d sector geometry bytes",
                     name,stats.medianMilliseconds,stats.p95Milliseconds,stats.maxMilliseconds,renderer.regionalBudget.bytes))
      }
      for vehicle: ParkedVehicle in [.ambulance, .freight] {
        try RegionalSurvey.serviceBay(layout, vehicle: vehicle) { try render($0, $1, recordTiming: false) }
      }
      try RegionalSurvey.parcelPickup(layout) { try render($0, $1, recordTiming: false) }
      try RegionalSurvey.stationBus(layout) { try render($0, $1, recordTiming: false) }
      try RegionalSurvey.meetResidents(layout) { try render($0,$1) }
      if renderer.useMetal4Scene {
        print("Metal 4 survey totals · \(renderer.metal4DepthCount) depth · \(renderer.metal4ColorCount) main · \(renderer.metal4MirrorCount) mirror")
        if environment["MR_MIRROR_STUDY"] == "1" && renderer.metal4MirrorCount == 0 { throw Failure.gpu }
      }
      if let stats=FrameStatistics(milliseconds:timings,budget:1000/60) {
        print(String(format:"Regional captures · %d×%d · %d completed \(clockLabel) samples · p50 %.3f, p95 %.3f, max %.3f ms · Metal allocated %.1f MiB",
          width,height,stats.count,stats.medianMilliseconds,stats.p95Milliseconds,stats.maxMilliseconds,
          Double(renderer.device.currentAllocatedSize)/1048576))
      }
      if environment["MONSOON_FOOTWAYS_QA"] == "1" {
        try RegionalSurvey.walkFootways(layout) { state, name in
          try render(state, name, recordTiming: false)
        }
      }
      return
    }
    // Opt-in ordinary route exercises the same shared AEGIS serial policy as
    // the interactive host. Warm the governor on the initial view before the
    // measured scripted route; record startup transitions in the separate log.
    let adaptiveRoute = RegionalResolution.enabled && export == nil && !profileRenderPasses
      && !regionalSurvey && layout.footprint == RegionalAtlas.bounds
      ? RegionalResolution(device: renderer.device) : nil
    if let adaptiveRoute {
      print("Adaptive startup · 8 unmeasured warm commands")
      for _ in 0..<8 {
        try render(QuarterSession(layout), nil, recordTiming: false, adaptive: adaptiveRoute)
      }
      print("Adaptive measured route begins")
    }
    try replay(layout: layout, route: export == nil ? .through : .captureStudies,
               driverSample: !driverStudies ? nil : { state, frame, observer in
      try render(state, String(format: "driver-glance-normal-%04d", frame), recordTiming: false)
      try render(state, String(format: "driver-glance-front-%04d", frame), recordTiming: false,
                 observation: observer)
      if frame == 0 {
        // Fixed, seat-height studies of the actual wheel and seated hands.
        // The windshield study remains outside; the two cabin studies use the
        // unchanged cabin geometry and can reveal real occlusion.
        let car = state.scene.car
        let forward = car.forward
        let side = SIMD2(-forward.y, forward.x)
        let wheel = car.position + side * DriverSteeringPose.center.x - forward * DriverSteeringPose.center.z
        let floor = QuarterSession.floor(at: car.position)
        let target = V3(wheel.x, floor + DriverSteeringPose.center.y, wheel.y)
        for (label, offset, height) in [
          ("driver-grip-cabin-driver", side * 0.24 + forward * 0.40, Float(1.28)),
          ("driver-grip-cabin-passenger", -side * 0.24 + forward * 0.40, Float(1.28)),
          ("driver-grip-through-windshield", forward * 1.30, Float(1.26)),
        ] {
          let p = wheel + offset
          try render(state, label, recordTiming: false,
                     observation: QuarterViewpoint(eye: V3(p.x, floor + height, p.y), target: target))
        }
      }
    }, steeringSample: !steeringOnly ? nil : { state, name, observer in
      try render(state, name, recordTiming: false, observation: observer)
    }) { state, name in
      try render(state, name, adaptive: adaptiveRoute)
      if export != nil, let name, ["walk-b", "threshold", "pour", "drive"].contains(name) {
        var day = state
        day.weather = QuarterWeather()
        try render(day, name + "-daylight")
        var evening = day
        evening.daylightSeconds = 360
        try render(evening, name + "-evening")
      }
    }
    if gripOnly || steeringOnly { return }
    if export != nil {
      for (label, x, facing) in [("curb-up", Float(7.60), Float.pi / 2), ("curb-down", 7.68, -.pi / 2)] {
        var study = QuarterSession(layout)
        study.scene.player.position = [x, 4.3]
        study.facing = facing
        study.yaw = .pi
        study.pitch = 0.12
        study.zoomScale = 0.76
        study.shoulderView = false
        study.stride = 1
        try render(study, label + "-root-height", fittedFeet: false)
        try render(study, label + "-fitted")
      }
      // Sample the same continuous route used by the optional presentation lap.
      try replay(layout: layout, route: .doorwayGreeting, glanceSample: { state, frame, observer in
        try render(state, String(format: "door-glance-%04d", frame), recordTiming: false, observation: observer)
      }) { state, name in
        guard let name, ["noticed", "prompt", "gesture", "reply", "threshold", "seated"].contains(name) else { return }
        try render(state, "door-greet-" + name)
        if name == "prompt" || name == "reply" {
          let cue = name == "prompt" ? state.interaction.prompt ?? "" : state.event
          print("Automated doorway interaction · " + name + " · " + cue)
        }
      }
      try tourCity(layout, frontageStudies: true) { state, name in
        try render(state, name, recordTiming: !name.hasPrefix("tamarind-"))
      }
      try visitLandmarks(layout) { try render($0, $1) }
      try visitNeighbors(layout) { s, label in
        try render(s, label)
        print(s.cityClock.display + " · " + label + " · " + (s.eventTime > 0 ? s.event : "Routine resumed"))
      }
    }
    if traceCity {
      reportCity()
      print("Clip checks",clipChecks,"rejections",clipCulled,"avoided elements",avoided)
    }
    if let stats = FrameStatistics(milliseconds: timings, budget: 1000 / 60) {
      print(
        String(
          format:
            "Quarter play renderer | %@ | %d×%d offscreen | %d sampled commands | GPU p50 %.3f ms, p95 %.3f, max %.3f",
          renderer.device.name, width, height, stats.count, stats.medianMilliseconds,
          stats.p95Milliseconds, stats.maxMilliseconds))
    }
    if profiler != nil {
      print("Metal stage boundary timings. Stages may overlap.")
      for (index, pass) in passNames.enumerated() {
        for (stage, samples) in [("vertex", vertexTimings[index]), ("fragment", fragmentTimings[index])] {
          if let stats = FrameStatistics(milliseconds: samples, budget: 1000 / 60) {
            print(String(format: "%@ %@ | %d/%d commands | p50 %.3f ms | p95 %.3f | p99 %.3f | max %.3f",
                         pass, stage, stats.count, expectedPassSamples[index], stats.medianMilliseconds,
                         stats.p95Milliseconds, stats.p99Milliseconds, stats.maxMilliseconds))
          } else {
            print("\(pass) \(stage) | 0/\(expectedPassSamples[index]) valid samples | unavailable")
          }
        }
      }
    }
    print(
      "Shop, cutting chai, car, marker, exit and reset completed through the playable input mapper."
    )
  }
}
