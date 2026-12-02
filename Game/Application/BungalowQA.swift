import AegisCore
import Metal
import MonsoonWorld
import simd

/// Offscreen same-build inspection views; these do not replace a native playtest.
enum BungalowQA {
  enum Failure: Error { case gpu, blank(String), fixture(BungalowActivities.Fixture), character(String), hygiene(String), visit(String) }
  struct FixtureView {
    let fixture: BungalowActivities.Fixture
    let name: String
    let approach: SIMD2<Float>
    let view: QuarterViewpoint
  }
  static let fixtureViews: [FixtureView] = [
    .init(fixture:.television,name:"television",approach:[47.45,-2.10],
          view:.init(eye:[45.25,1.78,-3.18],target:[47.85,1.28,-0.89])),
    .init(fixture:.kitchenTap,name:"kitchen-tap",approach:[53.7,-5.70],
          view:.init(eye:[53.27,1.56,-5.73],target:[53.70,1.05,-7.23])),
    .init(fixture:.cooktop,name:"cooktop",approach:[54.70,-3.32],
          view:.init(eye:[53.95,1.59,-3.50],target:[54.76,1.01,-4.25])),
    .init(fixture:.bed,name:"bed",approach:[44.30,4.90],
          view:.init(eye:[46.50,1.76,4.25],target:[44.30,0.66,6.70])),
    .init(fixture:.wardrobe,name:"wardrobe-panel",approach:[44.5,4.55],
          view:.init(eye:[44.50,1.65,5.38],target:[44.50,1.21,3.60])),
    .init(fixture:.basin,name:"washbasin",approach:[53.65,6.11],
          view:.init(eye:[52.85,1.66,5.65],target:[53.66,0.98,7.31])),
    .init(fixture:.toilet,name:"toilet",approach:[57.18,5.03],
          view:.init(eye:[56.28,1.49,4.99],target:[57.18,0.52,6.37])),
    .init(fixture:.shower,name:"shower",approach:[57.62,4.45],
          view:.init(eye:[55.69,1.66,3.93],target:[58.53,1.31,4.45])),
    .init(fixture:.livingLight,name:"living-light",approach:[47.62,-3.08],
          view:.init(eye:[47.89,1.71,-3.22],target:[42.65,1.11,-5.27])),
    .init(fixture:.kitchenLight,name:"kitchen-light",approach:[52.57,-3.11],
          view:.init(eye:[52.71,1.72,-3.70],target:[55.84,1.10,-6.10])),
    .init(fixture:.bedroomLight,name:"bedroom-light",approach:[47.36,4.46],
          view:.init(eye:[47.86,1.73,3.69],target:[44.44,0.99,5.53])),
    .init(fixture:.bathroomLight,name:"bathroom-light",approach:[52.53,4.43],
          view:.init(eye:[52.56,1.74,4.12],target:[56.12,1.16,6.78])),
  ]

  static func face(_ fixture: BungalowActivities.Fixture, from approach: SIMD2<Float>,
                   in session: inout QuarterSession) {
    let delta = fixture.point - approach
    session.scene.player.position = approach
    session.yaw = atan2(delta.x, -delta.y)
    session.facing = session.yaw
    session.scene.player.heading = session.yaw
  }

  /// Stage the approaches, then use the live HUD bindings, guest route, timers
  /// and default cinematic camera for each moment of a complete visit.
  private static func teaVisit(frame: (QuarterSession, String, QuarterViewpoint?) throws -> Void) throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:[],layers:[],expressions:[])
    func tick(_ count: Int) {
      for _ in 0..<count { session.advance(StreetSimulation.fixedStep) }
    }
    func meet(_ offset: SIMD2<Float>) {
      let guest = session.bungalowNeighbors.people[0]
      session.scene.player.position = guest.position + offset
      session.yaw = atan2(-offset.x,offset.y)
      session.facing = session.yaw
      session.scene.player.heading = session.yaw
    }
    func press(_ key: UInt16, _ label: String) throws {
      guard keys.prompts(in:session).contains(where: { $0.key == key && $0.label == label }),
            keys.press(key,in:&session) else { throw Failure.visit(label) }
      keys.release(key)
    }
    for turn in 1...3 {
      meet([0,-0.9])
      try press(14,"Talk to Idris")
      tick(1)
      guard session.bungalowNeighbors.people[0].bond == turn else { throw Failure.visit("conversation") }
      if turn < 3 { tick(250) }
    }
    meet([0,-0.9])
    try press(BungalowKeyControls.inviteKey,"Invite Idris inside")
    session.scene.player.position = [38,-12]
    for _ in 0..<5000 where session.bungalowNeighbors.people[0].visit != .visiting { tick(1) }
    guard session.visitShot == nil else { throw Failure.visit("remote camera") }
    meet([0.12,1.05])
    try press(BungalowKeyControls.teaKey,"Offer tea")
    guard session.visitShot?.kind == .welcome(0), session.visitShotViewpoint() != nil else { throw Failure.visit("welcome camera") }
    tick(24)
    try frame(session,"tea-welcome",nil)
    try press(49,"Skip scene")
    guard session.visitShot == nil, session.visitTea.stage == .offered else { throw Failure.visit("skip") }
    session.scene.player.position = [48,-11]
    session.yaw = 0
    try press(BungalowKeyControls.teaKey,"Pick garden mint")
    face(.kitchenTap,from:[53.7,-5.70],in:&session)
    try press(BungalowKeyControls.teaKey,"Fill the kettle")
    tick(20)
    try frame(session,"tea-fill",.init(eye:[53.27,1.53,-5.68],target:[53.7,1.05,-7.26]))
    face(.cooktop,from:[54.70,-3.32],in:&session)
    try press(BungalowKeyControls.teaKey,"Brew tea")
    tick(425)
    guard session.visitTea.stage == .ready else { throw Failure.visit("brew timer") }
    try frame(session,"tea-ready",.init(eye:[54.1,1.52,-3.41],target:[55.15,1.15,-4.25]))
    try press(BungalowKeyControls.teaKey,"Collect brewed tea")
    meet([0.12,1.05])
    try frame(session,"tea-tray",nil)
    try press(BungalowKeyControls.teaKey,"Serve tea")
    guard session.visitShot?.kind == .serve(0), session.visitShotViewpoint() != nil else { throw Failure.visit("serving camera") }
    for _ in 0..<110 where session.isApproachingTeaGuest { tick(1) }
    guard !session.isApproachingTeaGuest, session.homePerformance.clip == .giveCup else {
      throw Failure.visit("giver steps into reach")
    }
    tick(18)
    try frame(session,"tea-reach",nil)
    tick(31)
    try frame(session,"tea-handoff",nil)
    tick(55)
    try frame(session,"tea-guest-reply",nil)
    tick(100)
    guard session.visitShot == nil, session.visitTea.stage == .served else { throw Failure.visit("return to play") }
    face(.kitchenTap,from:[53.7,-5.70],in:&session)
    try press(BungalowKeyControls.teaKey,"Clean up tea")
    guard session.visitTea.stage == .idle, session.bungalowNeighbors.teaGuestID == nil else { throw Failure.visit("clean up") }
    try press(BungalowKeyControls.teaKey,"Fill the kettle")
    face(.cooktop,from:[54.70,-3.32],in:&session)
    try press(BungalowKeyControls.teaKey,"Brew tea")
    tick(425)
    try press(BungalowKeyControls.teaKey,"Collect brewed tea")
    session.scene.player.position = [53.8,-2.9]
    try press(BungalowKeyControls.teaKey,"Drink tea")
    tick(52)
    guard session.visitTea.stage == .drunk, session.homePerformance.clip == .eatFood else { throw Failure.visit("sip") }
    try frame(session,"tea-sip",.init(eye:[54.1,1.63,-4.16],target:[53.8,1.34,-2.9]))
  }

  static func run(renderer: QuarterPlayRenderer, export: SmokeFrameExport,
                  fullResolution: Bool = false) throws {
    // Fixed choices bound target, readback, and image encoding allocation.
    let (width, height) = fullResolution ? (3840, 2160) : (1024, 576)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
      width:width,height:height,mipmapped:false)
    descriptor.storageMode = .shared
    descriptor.usage = .renderTarget
    guard let target = renderer.device.makeTexture(descriptor:descriptor) else { throw Failure.gpu }
    let shots: [(String,SIMD2<Float>,Float)] = [
      ("front",[50,-14],.pi), ("front-street",[50,-14],0), ("road-dusk",[50,-14],0),
      ("road-rain",[50,-14],0),
      ("rear-garden",[51,10.2],.pi*0.84), ("front-verge",[57,-14],-0.95), ("living",[46,-4.4],-.pi/2),
      ("kitchen",[53,-4.4],.pi/2), ("bedroom",[46.43,5.11],-2.19),
      ("wardrobe",[44.5,4.7],0), ("bathroom",[54,3],.pi/2),
      ("backyard",[50,10],.pi/2), ("veranda-rain",[50,-9.1],.pi),
      ("house-rain",[50,-5],.pi),
      ("wardrobe-far",[47.7,2.0],-2.08), ("wardrobe-near",[46.65,4.55],-1.23),
    ]
    var renderedFrameCount = 0
    func frame(_ session: QuarterSession, _ name: String, view: QuarterViewpoint? = nil, applyHomeFace: Bool = true) throws {
      guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
      try renderer.encode(session,into:target,command:command,observation:view,applyHomeFace:applyHomeFace)
      command.commit()
      command.waitUntilCompleted()
      guard command.status == .completed else { throw Failure.gpu }
      var pixels = [UInt32](repeating:0,count:width*height)
      pixels.withUnsafeMutableBytes {
        target.getBytes($0.baseAddress!,bytesPerRow:width*4,
          from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
      }
      var samples = Set<UInt32>()
      for y in 0..<64 { for x in 0..<64 {
        samples.insert(pixels[(y * height / 64) * width + x * width / 64])
      }}
      guard samples.count > 64 else { throw Failure.blank(name) }
      try export.write(pixels,width:width,height:height,name:name+".png")
      renderedFrameCount += 1
      if ["front-turn","road-rain","road-dusk","living","rear-garden"].contains(name),
         command.gpuEndTime > command.gpuStartTime {
        print(String(format:"GPU %@: %.2f ms at %d×%d", name,
                     (command.gpuEndTime-command.gpuStartTime)*1000,width,height))
      }
    }
    func hygienePass() throws {
      let clips = Set(HomeAction.allCases.compactMap { $0.clip?.rawValue }.filter(renderer.supportsHomeClip))
      .union(BungalowWardrobeDressing.clipIDs.filter(renderer.supportsHomeClip))
      let layers = BungalowAppearance.Layer.allCases.filter(renderer.supportsHomeLayer)
      let expressions = Set(BungalowAppearance.Expression.allCases.filter(renderer.supportsHomeExpression))
      func controls() -> BungalowKeyControls { BungalowKeyControls(clips:clips,layers:layers,expressions:expressions) }
      func hygieneStart(_ action: HomeAction, in session: inout QuarterSession) throws {
        var keys = controls()
        guard let prompt = keys.prompts(in:session).first(where:{ $0.command == .routine(action) }),
              keys.press(prompt.key,in:&session), session.activeHomeAction == action
        else { throw Failure.character(action.rawValue) }
      }

      func hygieneScene(urge: Float) -> QuarterSession {
        var scene = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                                   hygiene:BungalowHygiene(urge:urge))
        scene.scene.player.position = [50,-6.34]
        return scene
      }

      let hygieneView = QuarterViewpoint(eye:[50.66,1.36,-7.68],target:[50,0.60,-6.34])
      var accident = hygieneScene(urge:0.99999)
      try frame(accident,"hygiene-before",view:hygieneView)
      accident.advance(StreetSimulation.fixedStep)
      guard accident.hygiene.isWornWet(accident.homeAppearance), accident.hygiene.puddles.count == 1,
            accident.hygiene.puddles.first?.position == accident.scene.player.position else { throw Failure.hygiene("capacity accident") }
      try frame(accident,"hygiene-accident",view:hygieneView)
      var hygieneKeys = controls()
      hygieneKeys.press(BungalowKeyControls.cleanupKey,in:&accident)
      guard accident.hygiene.puddles.isEmpty, accident.hygiene.isWornWet(accident.homeAppearance)
      else { throw Failure.hygiene("floor cleanup") }
      try frame(accident,"hygiene-floor-clean",view:hygieneView)

      if !layers.isEmpty {
        face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&accident)
        hygieneKeys.press(14,in:&accident)
        guard hygieneKeys.preview == .wardrobe else { throw Failure.hygiene("change clothes at wardrobe") }
        hygieneKeys.press(BungalowKeyControls.dryClothesKey,in:&accident)
        guard !accident.hygiene.isWornWet(accident.homeAppearance) else { throw Failure.hygiene("dry clothes") }
      }

      if clips.contains("squat") {
        var emergency = hygieneScene(urge:0.8)
        try hygieneStart(.emergencyRelief,in:&emergency)
        for _ in 0..<45 { emergency.advance(StreetSimulation.fixedStep) }
        guard emergency.hygieneGarmentProgress(.outerBottom) > 0,
              emergency.hygieneFluidOutput == 0 else { throw Failure.hygiene("outer garment stage") }
        try frame(emergency,"hygiene-outer-lowering",view:hygieneView)
        for _ in 0..<65 { emergency.advance(StreetSimulation.fixedStep) }
        guard emergency.hygieneGarmentProgress(.innerBottom) > 0 else { throw Failure.hygiene("inner garment stage") }
        try frame(emergency,"hygiene-inner-lowering",view:hygieneView)
        for _ in 0..<50 { emergency.advance(StreetSimulation.fixedStep) }
        guard emergency.reliefLayersAtKnees, emergency.hygienePlacedGarments.isEmpty,
              emergency.hygieneFluidOutput > 0 else { throw Failure.hygiene("relief output") }
        try frame(emergency,"hygiene-emergency-relief",view:hygieneView)
        for _ in 0..<270 { emergency.advance(StreetSimulation.fixedStep) }
        guard !emergency.reliefLayersAtKnees, emergency.hygiene.urge < 0.01,
              emergency.hygiene.puddles.count == 1, !emergency.hygiene.isWornWet(emergency.homeAppearance)
        else { throw Failure.hygiene("emergency relief finish") }
        try frame(emergency,"hygiene-relief-complete",view:hygieneView)
      }
      if clips.contains("useToilet") {
        var toilet = hygieneScene(urge:0.8)
        face(.toilet,from:HomeAction.useToilet.stance,in:&toilet)
        try hygieneStart(.useToilet,in:&toilet)
        for _ in 0..<150 { toilet.advance(StreetSimulation.fixedStep) }
        guard toilet.reliefLayersAtKnees, toilet.hygienePlacedGarments.isEmpty,
              toilet.hygieneFluidOutput > 0 else { throw Failure.hygiene("toilet knee-height clothing") }
        let view = fixtureViews.first(where: { $0.fixture == .toilet })!.view
        try frame(toilet,"hygiene-toilet-knee-height",view:view)
        for _ in 0..<270 { toilet.advance(StreetSimulation.fixedStep) }
        guard toilet.activeHomeAction == nil, toilet.hygiene.puddles.isEmpty
        else { throw Failure.hygiene("toilet routine restoration") }
      }
      if clips.contains("shower") {
        var shower = hygieneScene(urge:0.4)
        shower.scene.player.position = HomeAction.shower.stance
        try hygieneStart(.shower,in:&shower)
        let view = fixtureViews.first(where: {$0.fixture == .shower})!.view
        for _ in 0..<24 { shower.advance(StreetSimulation.fixedStep) }
        try frame(shower,"hygiene-shower-removal",view:view)
        for stage in 2...5 {
          for _ in 0..<24 { shower.advance(StreetSimulation.fixedStep) }
          try frame(shower,"hygiene-shower-removal-" + String(stage),view:view)
        }
        for _ in 0..<100 { shower.advance(StreetSimulation.fixedStep) }
        guard shower.bungalowActivities.showerOn else { throw Failure.hygiene("shower starts") }
        try frame(shower,"hygiene-shower-active",view:view)
        try frame(shower,"hygiene-shower-pile",view:.init(eye:[56.10,1.80,3.60],target:[57.35,0.35,4.45]))
        shower.performHomeAction(.exit)
        for _ in 0..<35 { shower.advance(StreetSimulation.fixedStep) }
        try frame(shower,"hygiene-shower-restoring",view:view)
        for _ in 0..<220 { shower.advance(StreetSimulation.fixedStep) }
        guard shower.activeHomeAction == nil, !shower.bungalowActivities.showerOn else { throw Failure.hygiene("shower exit") }

      }
    }
    if ProcessInfo.processInfo.environment["MONSOON_HYGIENE_QA"] == "1" {
      try hygienePass()
      return
    }

    for (name, position, yaw) in shots {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = position
      session.scene.player.heading = yaw
      session.yaw = yaw
      session.facing = yaw
      if name.hasSuffix("-dusk") { session.daylightSeconds = 360 }
      if name.hasSuffix("-rain") { session.weather.advance(50) }
      session.advance(StreetSimulation.fixedStep)
      if name == "rear-garden" {
        try frame(session,name,view:.init(eye:[48.8,1.62,8.9],target:[57,1.3,18.2]))
      } else {
        try frame(session,name)
      }
      if name == "front" {
        session.look(dx:965,dy:0)
        session.advance(StreetSimulation.fixedStep)
        try frame(session,"front-turn")
      }
    }
    var suite = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    suite.scene.player.position = [48.12, 4.98]
    try frame(suite,"suite-entry",view:.init(eye:[46.80,1.41,5.13],target:[41.18,1.31,5.56]))
    suite.scene.player.position = [46.84, 4.12]
    try frame(suite,"suite-bedside",view:.init(eye:[46.71,1.47,4.31],target:[43.66,1.14,6.81]))
    suite.scene.player.position = [48.24, 6.31]
    try frame(suite,"suite-ensuite",view:.init(eye:[47.42,1.58,6.27],target:[51.95,1.24,6.32]))
    suite.scene.player.position = [55.9,1.0]
    try frame(suite,"suite-bathroom",view:.init(eye:[55.64,1.57,3.10],target:[55.59,1.07,7.26]))
    for shot in fixtureViews {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      face(shot.fixture,from:shot.approach,in:&session)
      session.advance(StreetSimulation.fixedStep)
      guard case .bungalowFixture(shot.fixture, _) = session.interaction else { throw Failure.fixture(shot.fixture) }
      try frame(session,shot.name+"-before",view:shot.view)
      session.input.key(14,pressed:true)
      session.advance(StreetSimulation.fixedStep)
      session.input.key(14,pressed:false)
      if shot.fixture == .wardrobe {
        for _ in 0..<40 { session.advance(StreetSimulation.fixedStep) }
      }
      if shot.fixture == .basin {
        for _ in 0..<180 {
          if session.bungalowActivities.washSeconds > 0 { break }
          session.advance(StreetSimulation.fixedStep)
        }
        guard session.bungalowActivities.washSeconds > 0 else { throw Failure.fixture(.basin) }
      }
      try frame(session,shot.name+"-after",view:shot.view)
    }

    // Verify what the actual draw pass sampled, including the pose after an E
    // action. A pack-free development build continues to exercise the usual views.
    if renderer.sampledHomeClip != nil {
      func capture(_ session: QuarterSession, _ expected: String, _ label: String,
                   _ eye: SIMD3<Float>, _ target: SIMD3<Float>) throws {
        try frame(session,label,view:.init(eye:eye,target:target))
        guard renderer.sampledHomeClip == expected else { throw Failure.character(expected) }

      }
      var player = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      player.scene.player.position = [46.73,4.88]
      player.facing = 0
      player.yaw = 0
      let front = V3(46.73,1.40,1.85), focus = V3(46.73,1.04,4.88)
      try capture(player,"idle","kavya-idle",front,focus)
      player.input.key(13,pressed:true)
      for _ in 0..<26 { player.advance(StreetSimulation.fixedStep) }
      player.input.key(13,pressed:false)
      try capture(player,"walk","kavya-walk",front,focus)
      var gait = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      gait.scene.player.position = [50.4,-15.1]
      gait.facing = .pi / 2
      gait.yaw = .pi / 2
      gait.input.key(13,pressed:true)
      for _ in 0..<24 { gait.advance(StreetSimulation.fixedStep) }
      let steadyStart = gait.scene.player.position
      for step in 1...8 {
        for _ in 0..<8 { gait.advance(StreetSimulation.fixedStep) }
        let p = gait.scene.player.position
        try capture(gait,"walk","kavya-gait-" + String(step),
                    V3(p.x+0.46,1.14,p.y-3.12), V3(p.x,0.84,p.y))
      }
      gait.input.key(13,pressed:false)
      let pace = simd_distance(steadyStart,gait.scene.player.position) / Float(64 * StreetSimulation.fixedStep)
      print(String(format:"Bungalow steady walk: %.3f m/s over 64 fixed simulation ticks.",pace))

      var sprint = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      sprint.scene.player.position = [42.7,-15.8]
      sprint.facing = .pi / 2
      sprint.yaw = .pi / 2
      sprint.input.shift = true
      sprint.input.key(13,pressed:true)
      for _ in 0..<32 { sprint.advance(StreetSimulation.fixedStep) }
      for beat in 1...12 {
        for _ in 0..<3 { sprint.advance(StreetSimulation.fixedStep) }
        let p = sprint.scene.player.position
        let focus = V3(p.x,0.80,p.y)
        try capture(sprint,"sprint","kavya-sprint-side-" + String(beat),V3(p.x+0.32,1.03,p.y+3.05),focus)
        if beat.isMultiple(of:3) {
          try capture(sprint,"sprint","kavya-sprint-rear-" + String(beat),V3(p.x-2.18,1.13,p.y-2.2),focus)
        }
      }
      sprint.input.key(13,pressed:false)

      // Exercise the real pace keys and sample the middle of each crossfade.
      var paced = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      paced.scene.player.position = [37,-20]
      paced.facing = .pi / 2; paced.yaw = .pi / 2
      paced.input.key(13,pressed:true)
      for _ in 0..<40 { paced.advance(StreetSimulation.fixedStep) }
      for (source,target) in [("walk","jog"),("jog","run"),("run","sprint"),
                              ("sprint","run"),("run","jog"),("jog","walk")] {
        switch target {
        case "walk": paced.input.key(37,pressed:false); paced.input.option = false; paced.input.shift = false
        case "jog": paced.input.key(37,pressed:true); paced.input.option = false; paced.input.shift = false
        case "run": paced.input.key(37,pressed:true); paced.input.option = true; paced.input.shift = false
        default: paced.input.key(37,pressed:true); paced.input.option = true; paced.input.shift = true
        }
        for _ in 0..<120 {
          paced.advance(StreetSimulation.fixedStep)
          if paced.homePerformance.clip.rawValue == target && paced.homePerformance.gaitBlend?.clip.rawValue == source { break }
        }
        guard paced.homePerformance.clip.rawValue == target,
              paced.homePerformance.gaitBlend?.clip.rawValue == source else { throw Failure.character("gait \(source) to \(target)") }
        for _ in 0..<5 { paced.advance(StreetSimulation.fixedStep) }
        let p = paced.scene.player.position
        try capture(paced,target,"kavya-transition-"+source+"-"+target,
                    V3(p.x+0.3,1.13,p.y+2.7),V3(p.x,0.85,p.y))
        guard renderer.sampledHomeGaitClip == source else { throw Failure.character("gait blend \(source)") }
        for _ in 0..<24 { paced.advance(StreetSimulation.fixedStep) }
      }

      // Capture the same actual seat action on approach, lowering and rising.
      for action: HomeAction in [.sitSofa,.sitSofaRelaxed,.sitBed] {
        guard let clip = action.clip, renderer.supportsHomeClip(clip.rawValue) else { continue }
        var seat = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
        seat.scene.player.position = action.stance
        seat.performHomeAction(action)
        let total = Int((action.transitionDuration * 60).rounded())
        let chunk = max(1,total / 4)
        let p = action.stance
        let eye: V3 = action == .sitBed ? [46.7,1.20,4.40] : [45.05,1.20,p.y-0.6]
        let focus = V3(p.x,0.70,p.y) + action.poseOffset * 0.5
        for beat in 1...4 {
          for _ in 0..<chunk { seat.advance(StreetSimulation.fixedStep) }
          try capture(seat,clip.rawValue,"kavya-seat-"+action.rawValue+"-down-"+String(beat),eye,focus)
        }
        seat.performHomeAction(.exit)
        for beat in 1...3 {
          for _ in 0..<chunk { seat.advance(StreetSimulation.fixedStep) }
          try capture(seat,clip.rawValue,"kavya-seat-"+action.rawValue+"-up-"+String(beat),eye,focus)
        }
        for _ in 0..<(chunk+3) { seat.advance(StreetSimulation.fixedStep) }
        guard seat.activeHomeAction == nil else { throw Failure.character("seat recovery") }
      }

      if renderer.supportsHomeClip("jumpHigh") && renderer.supportsHomeClip("stretch") {
        for high in [false,true] {
          var jumping = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
          jumping.scene.player.position = [42.7,-15.8]
          jumping.input.shift = high
          jumping.input.key(49,pressed:true)
          jumping.input.key(49,pressed:false)
          for _ in 0..<(high ? 21 : 18) { jumping.advance(StreetSimulation.fixedStep) }
          let label = high ? "high" : "hop"
          let clip = high ? "jumpHigh" : "jump"
          let p = jumping.scene.player.position
          let floor = QuarterSession.floor(at:p)
          try capture(jumping,clip,"kavya-"+label+"-apex",
                      V3(p.x+3.0,floor+1.45,p.y-0.20),V3(p.x,floor+1.05,p.y))
          for _ in 0..<90 {
            if jumping.jumpHeight == 0 { break }
            jumping.advance(StreetSimulation.fixedStep)
          }
          guard jumping.jumpHeight == 0 else { throw Failure.character("landing") }
          for _ in 0..<3 { jumping.advance(StreetSimulation.fixedStep) }
          try capture(jumping,clip,"kavya-"+label+"-landing",
                      V3(p.x+3.0,floor+1.20,p.y-0.20),V3(p.x,floor+0.90,p.y))
        }
        var stretch = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
        stretch.scene.player.position = [46.73,4.88]
        stretch.input.key(38,pressed:true)
        stretch.input.key(38,pressed:false)
        for _ in 0..<60 { stretch.advance(StreetSimulation.fixedStep) }
        let p = stretch.scene.player.position
        let floor = QuarterSession.floor(at:p)
        try capture(stretch,"stretch","kavya-stretch",
                    V3(p.x,floor+1.45,p.y-3.0),V3(p.x,floor+1.12,p.y))
        for _ in 0..<80 { stretch.advance(StreetSimulation.fixedStep) }
        guard stretch.homePerformance.clip == .idle else { throw Failure.character("stretch recovery") }
      }

      let poseClips = BungalowStationaryPose.clipIDs.filter(renderer.supportsHomeClip)
      if poseClips.count == BungalowStationaryPose.Kind.allCases.count {
        for kind in BungalowStationaryPose.Kind.allCases {
          var posing = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
          posing.scene.player.position = [38,-20]
          posing.facing = .pi / 2; posing.yaw = .pi / 2
          var controls = BungalowKeyControls(clips:Set(poseClips),layers:[],expressions:[])
          guard !controls.press(kind.key,in:&posing) else { throw Failure.character("pose key") }
          posing.input.key(kind.key,pressed:true)
          posing.advance(StreetSimulation.fixedStep)
          posing.input.key(kind.key,pressed:false)
          let p = posing.scene.player.position
          let eye = V3(p.x+0.25,1.12,p.y+2.5)
          let target = V3(p.x,kind == .handsKnees ? 0.48 : 0.83,p.y)
          for _ in 0..<44 { posing.advance(StreetSimulation.fixedStep) }
          try capture(posing,kind.rawValue,"pose-"+kind.rawValue+"-enter",eye,target)
          for _ in 0..<60 { posing.advance(StreetSimulation.fixedStep) }
          try capture(posing,kind.rawValue,"pose-"+kind.rawValue+"-held",eye,target)
          if kind == .handsKnees {
            try capture(posing,kind.rawValue,"pose-handsKnees-front",V3(p.x+2.0,0.95,p.y+0.35),
                        V3(p.x+0.25,0.42,p.y))
          }
          guard posing.stationaryPose.progress == 1 else { throw Failure.character("pose hold") }
          guard !controls.press(kind.key,in:&posing) else { throw Failure.character("pose reversal key") }
          posing.input.key(kind.key,pressed:true)
          posing.advance(StreetSimulation.fixedStep)
          posing.input.key(kind.key,pressed:false)
          for _ in 0..<44 { posing.advance(StreetSimulation.fixedStep) }
          try capture(posing,kind.rawValue,"pose-"+kind.rawValue+"-return",eye,target)
          for _ in 0..<60 { posing.advance(StreetSimulation.fixedStep) }
          guard posing.stationaryPose.isNeutral else { throw Failure.character("pose standing") }
        }
      }

      let sink = BungalowActivities.Fixture.basin
      face(sink,from:[53.65,6.11],in:&player)
      player.advance(StreetSimulation.fixedStep)
      player.input.key(14,pressed:true)
      player.advance(StreetSimulation.fixedStep)
      player.input.key(14,pressed:false)
      for _ in 0..<180 {
        if player.bungalowActivities.washSeconds > 0 { break }
        player.advance(StreetSimulation.fixedStep)
      }
      guard player.bungalowActivities.washSeconds > 0 else { throw Failure.fixture(.basin) }
      let washEye = V3(55.40,1.48,6.34), washTarget = V3(53.56,1.10,7.01)
      for _ in 0..<36 { player.advance(StreetSimulation.fixedStep) }
      try capture(player,"washHands","kavya-wash-early",washEye,washTarget)
      for _ in 0..<40 { player.advance(StreetSimulation.fixedStep) }
      try capture(player,"washHands","kavya-wash",washEye,washTarget)
      for _ in 0..<48 { player.advance(StreetSimulation.fixedStep) }
      try capture(player,"washHands","kavya-wash-late",washEye,washTarget)
    }

    let clips = Set(HomeAction.allCases.compactMap { $0.clip?.rawValue }.filter(renderer.supportsHomeClip))
      .union(BungalowWardrobeDressing.clipIDs.filter(renderer.supportsHomeClip))
      .union(renderer.supportsHomeBookPickup ? ["bookReach"] : [])
    let layers = BungalowAppearance.Layer.allCases.filter(renderer.supportsHomeLayer)
    let expressions = Set(BungalowAppearance.Expression.allCases.filter(renderer.supportsHomeExpression))
    func controls() -> BungalowKeyControls {
      BungalowKeyControls(clips:clips,layers:layers,expressions:expressions,variants:renderer.supportedHomeVariants)
    }
    if !layers.isEmpty {
      var style = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&style)
      var wardrobe = controls()
      guard wardrobe.press(14,in:&style), wardrobe.preview == .wardrobe,
            let view = style.homeAppearanceView(.wardrobe) else { throw Failure.character("wardrobe key or view") }
      func toggle(_ layer: BungalowAppearance.Layer, keys: inout BungalowKeyControls, player: inout QuarterSession) throws {
        guard let index = layers.firstIndex(of:layer) else { throw Failure.character(layer.rawValue) }
        let worn = player.homeAppearance.isVisible(layer)
        keys.press(BungalowKeyControls.numberKeys[index],in:&player)
        for _ in 0..<650 where player.wardrobeDressing != nil { player.advance(StreetSimulation.fixedStep) }
        guard player.wardrobeDressing == nil, player.homeAppearance.isVisible(layer) != worn
        else { throw Failure.character(layer.rawValue) }
      }
      func styles(_ layer: BungalowAppearance.Layer, prefix: String,
                  keys: BungalowKeyControls, player: QuarterSession) throws {
        let items = BungalowAppearance.availableItems(for:layer,variants:keys.variants)
        guard items.count > 1 else { return }
        var copy = player
        var preview = keys
        // Toggle twice to select the layer without affecting visibility.
        try toggle(layer,keys:&preview,player:&copy)
        try toggle(layer,keys:&preview,player:&copy)
        for _ in items.dropFirst() {
          preview.press(124,in:&copy)
          for _ in 0..<650 where copy.wardrobeDressing != nil { copy.advance(StreetSimulation.fixedStep) }
          guard copy.wardrobeDressing == nil else { throw Failure.character("wardrobe style") }
          let name = copy.homeAppearance.selectedItem(for:layer).id
          try frame(copy,prefix + name,view:view)

        }
      }
      try frame(style,"appearance-worn",view:view)
      if layers.contains(.outerTop), renderer.supportsHomeClip("takeOuterTop"),
         let index = layers.firstIndex(of:.outerTop) {
        var animated = style
        var liveKeys = wardrobe
        liveKeys.press(BungalowKeyControls.numberKeys[index],in:&animated)
        guard animated.wardrobeDressing != nil else { throw Failure.character("wardrobe animation") }
        for _ in 0..<90 { animated.advance(StreetSimulation.fixedStep) }
        try frame(animated,"appearance-dressing-outerTop",view:view)
        guard renderer.sampledHomeClip == "takeOuterTop" else { throw Failure.character("wardrobe removal pose") }
        for _ in 0..<650 where animated.wardrobeDressing != nil { animated.advance(StreetSimulation.fixedStep) }
        guard animated.wardrobeDressing == nil else { throw Failure.character("wardrobe completion") }
      }

      for layer in layers {
        var changed = style
        var keys = wardrobe
        try toggle(layer,keys:&keys,player:&changed)
        try frame(changed,"appearance-removed-" + layer.rawValue,view:view)

        try styles(layer,prefix:"appearance-",keys:wardrobe,player:style)
      }
      var inner = style
      var keys = wardrobe
      for layer: BungalowAppearance.Layer in [.outerTop,.outerBottom] {
        try toggle(layer,keys:&keys,player:&inner)
      }
      try frame(inner,"appearance-inner-worn",view:view)

      for layer: BungalowAppearance.Layer in [.innerTop,.innerBottom] {
        try styles(layer,prefix:"appearance-inner-",keys:keys,player:inner)
      }
      for layer: BungalowAppearance.Layer in [.innerTop,.innerBottom] {
        try toggle(layer,keys:&keys,player:&inner)
      }
      try frame(inner,"appearance-layers-removed",view:view)

      for layer: BungalowAppearance.Layer in [.innerTop,.innerBottom,.outerTop,.outerBottom] {
        try toggle(layer,keys:&keys,player:&inner)
      }
      try frame(inner,"appearance-layers-restored",view:view)

    }
    if expressions.contains(where:{ $0 != .neutral }) {
      var player = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&player)
      var keys = controls()
      guard keys.press(3,in:&player), keys.preview == .face,
            let faceView = player.homeAppearanceView(.face) else { throw Failure.character("face key or view") }
      for _ in 0..<40 { player.advance(StreetSimulation.fixedStep) }
      for (index,expression) in BungalowAppearance.Expression.allCases.enumerated() where expressions.contains(expression) {
        var changed = player
        keys.press(BungalowKeyControls.numberKeys[index],in:&changed)
        guard changed.homeAppearance.expression == expression else { throw Failure.character(expression.rawValue) }
        let frames: Int
        switch expression {
        case .neutral: frames = 0
        case .blink: frames = 10
        case .smile: frames = 90
        case .glance: frames = 45
        }
        for _ in 0..<frames { changed.advance(StreetSimulation.fixedStep) }
        try frame(changed,"appearance-face-" + expression.rawValue,view:faceView)

      }
    }
    func start(_ action: HomeAction, in session: inout QuarterSession) throws {
      var keys = controls()
      guard let prompt = keys.prompts(in:session).first(where:{ $0.command == .routine(action) }),
            keys.press(prompt.key,in:&session), session.activeHomeAction == action
      else { throw Failure.character(action.rawValue) }
    }

    for action in HomeAction.allCases {
      guard action != .emergencyRelief, let clip = action.clip, clips.contains(clip.rawValue) else { continue }
      var resident = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      resident.scene.player.position = action.stance
      if action == .eatFood {
        resident.scene.player.position = HomeAction.cookFood.stance
        try start(.cookFood,in:&resident)
        for _ in 0..<380 { resident.advance(StreetSimulation.fixedStep) }
      }
      resident.scene.player.position = action.stance
      try start(action,in:&resident)
      for _ in 0..<Int(60 * action.transitionDuration + 28) { resident.advance(StreetSimulation.fixedStep) }
      let point = resident.scene.player.position
      let focus = V3(point.x,0.88,point.y) + resident.homePoseOffset
      let camera: V3
      switch action {
      case .sitSofa,.sitSofaRelaxed: camera = [45.05,1.43,-4.66]
      case .sleepBed,.sitBed: camera = [46.70,1.65,4.40]
      case .cookFood,.eatFood: camera = [52.95,1.62,-3.55]
      case .washDishes: camera = [55.34,1.64,-5.49]
      case .useToilet,.shower: camera = [55.5,1.59,4.99]
      case .swim: camera = [50.5,1.35,12.0]
      case .exit,.emergencyRelief: continue
      }
      try frame(resident,"routine-" + action.rawValue,view:.init(eye:camera,target:focus))
      let expectedClip = resident.hygieneReliefPlayback.flatMap { renderer.supportsHomeClip($0.name) ? $0.name : nil }
        ?? clip.rawValue
      guard renderer.sampledHomeClip == expectedClip else { throw Failure.character(expectedClip) }

      if action == .cookFood || action == .washDishes {
        let faceTarget = V3(point.x,1.55,point.y-0.06) + resident.homePoseOffset
        let faceView = QuarterViewpoint(eye:faceTarget + [0.08,0.04,-0.65],target:faceTarget)
        try frame(resident,"routine-face-neutral-" + action.rawValue,view:faceView,applyHomeFace:false)
        try frame(resident,"routine-face-active-" + action.rawValue,view:faceView)
        guard renderer.sampledHomeFaceClip == BungalowExpressionOverlay.target(for:action)?.clip
        else { throw Failure.character("routine face " + action.rawValue) }

      }
      if action == .eatFood {
        // Include the preparation, lift and return from the same bite cycle.
        // The slightly elevated side view keeps both the near hand and lips visible.
        let mealView = QuarterViewpoint(eye:[53.67,1.56,-3.76],target:[54.69,1.31,-3.52])
        for beat in 1...4 {
          for _ in 0..<8 { resident.advance(StreetSimulation.fixedStep) }
          try frame(resident,"routine-eat-bite-" + String(beat),view:mealView)

        }
        // Capture the middle of the second 1.2-second bite.
        for _ in 0..<36 where resident.homePerformance.time < 1.8 {
          resident.advance(StreetSimulation.fixedStep)
        }
        try frame(resident,"routine-eat-midbite",view:mealView)

      }
    }
    try hygienePass()
    try teaVisit { resident, name, camera in try frame(resident,name,view:camera) }
    if renderer.supportsHomeBookPickup {
      var reader = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      reader.scene.player.position = BungalowPickup.stance
      reader.yaw = -.pi/2
      reader.facing = reader.yaw
      reader.scene.player.heading = reader.yaw
      var keys = controls()
      let view = QuarterViewpoint(eye:[46.40,1.52,-6.14],target:[45.33,0.77,-5.02])
      try frame(reader,"book-on-table",view:view)
      guard keys.prompts(in:reader).contains(where: { $0.key == BungalowKeyControls.bookKey && $0.label == "Pick up book" }),
            keys.press(BungalowKeyControls.bookKey,in:&reader) else { throw Failure.character("book pickup") }
      for _ in 0..<53 { reader.advance(StreetSimulation.fixedStep) }
      try frame(reader,"book-pickup-before-contact",view:view)
      for _ in 0..<3 { reader.advance(StreetSimulation.fixedStep) }
      guard reader.bungalowPickup.held else { throw Failure.character("book contact") }
      try frame(reader,"book-pickup-contact",view:view)
      for _ in 0..<65 { reader.advance(StreetSimulation.fixedStep) }
      try frame(reader,"book-held",view:view)
      guard keys.prompts(in:reader).contains(where: { $0.label == "Put book down" }),
            keys.press(BungalowKeyControls.bookKey,in:&reader) else { throw Failure.character("book placement") }
      for _ in 0..<56 { reader.advance(StreetSimulation.fixedStep) }
      guard !reader.bungalowPickup.held else { throw Failure.character("book placement contact") }
      try frame(reader,"book-putdown-contact",view:view)
    }
    var neighbor = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    let npc = neighbor.bungalowNeighbors.people[0]
    neighbor.scene.player.position = npc.position + [1,0]
    neighbor.yaw = -.pi/2
    neighbor.facing = -.pi/2
    let neighborView = QuarterViewpoint(eye:[npc.position.x+0.70,1.62,npc.position.y],
                                       target:[npc.position.x,1.58,npc.position.y])
    try frame(neighbor,"neighbor-neutral",view:neighborView)
    var crowded = neighbor
    crowded.scene.player.position = npc.position + [0.5,0]
    crowded.advance(StreetSimulation.fixedStep)
    crowded.scene.player.position = neighbor.scene.player.position
    guard crowded.bungalowNeighbors.people[0].expression == .concerned else { throw Failure.character("neighbor expression") }
    try frame(crowded,"neighbor-concerned",view:neighborView)
    neighbor.input.key(14,pressed:true)
    neighbor.advance(StreetSimulation.fixedStep)
    neighbor.input.key(14,pressed:false)
    guard neighbor.bungalowNeighbors.people[0].bond == 1 else { throw Failure.character("neighbor conversation") }
    for _ in 0..<30 { neighbor.advance(StreetSimulation.fixedStep) }
    try frame(neighbor,"neighbor-talking",view:neighborView)
    var evening = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    let elena = evening.bungalowNeighbors.people[1]
    evening.scene.player.position = elena.position + [0,-1]
    evening.yaw = .pi
    guard evening.bungalowConversation(with: 1, typed:"I like that green dress on you."),
          evening.bungalowNeighbors.history[.elena].dressMemory?.outfit == .elenaGreenDress else {
      throw Failure.character("green dress compliment")
    }
    try frame(evening,"elena-green-dress",
      view:.init(eye:[elena.position.x-2.0,1.24,elena.position.y+0.30],
                 target:[elena.position.x,0.90,elena.position.y]))
    evening.scene.player.position = [45.8,-9.3]
    evening.yaw = .pi
    guard evening.performBungalowEvening("solo.lamp"), evening.performBungalowEvening("solo.photo") else {
      throw Failure.visit("veranda activities")
    }
    try frame(evening,"veranda-repaired-lamp",view:.init(eye:[46.6,1.29,-11.2],target:[45,0.45,-9.55]))
    guard let request = evening.bungalowPhotoRequest else { throw Failure.visit("photo request") }
    try renderer.displayBungalowPhoto(renderer.takeBungalowPhoto(evening,subject:request))
    try frame(evening,"framed-garden-photo",view:.init(eye:[45.25,1.25,-3.5],target:BungalowPhotography.frameCentre))
    let idris = evening.bungalowNeighbors.people[0]
    evening.scene.player.position = idris.position + [0,-0.9]
    evening.yaw = .pi
    _ = evening.bungalowNeighbors.history.respond(to:.beFriends,from:.idris,visiting:true)
    guard evening.inviteBungalowNeighbor(0) else { throw Failure.visit("activity guest invitation") }
    evening.scene.player.position = [38,-12]
    for _ in 0..<5_000 where evening.bungalowNeighbors.people[0].visit != .visiting {
      evening.advance(StreetSimulation.fixedStep)
    }
    evening.scene.player.position = evening.bungalowNeighbors.people[0].position + [0,0.9]
    evening.yaw = 0
    guard evening.performBungalowEvening("couple.photo"),
          evening.bungalowPortraitTimer > 0, let portrait = evening.bungalowPhotoRequest else {
      throw Failure.visit("portrait agreement")
    }
    for _ in 0..<160 { evening.advance(StreetSimulation.fixedStep) }
    guard evening.bungalowPortraitTimer == 0 else { throw Failure.visit("portrait timer") }
    try renderer.displayBungalowPhoto(renderer.takeBungalowPhoto(evening,subject:portrait))
    try frame(evening,"framed-visit-portrait",view:.init(eye:[45.25,1.25,-3.5],target:BungalowPhotography.frameCentre))
    guard evening.performBungalowEvening("couple.carrom.plan"),
          evening.performBungalowEvening("couple.carrom.rule.standard"),
          evening.performBungalowEvening("couple.carrom.shot.1") else { throw Failure.visit("carrom turn") }
    try frame(evening,"carrom-board",view:.init(eye:[50.4,1.45,-3.7],target:[49.5,0.20,-5.25]))
    let budget = renderer.regionalBudget
    print("Bungalow: rendered \(renderedFrameCount) scripted offscreen views at \(width)×\(height) on \(renderer.device.name), including fixture actions; regional sectors resident: \(budget.sectors).")
  }
}
