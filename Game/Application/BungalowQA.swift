import AegisCore
import Metal
import MonsoonWorld
import simd

/// Offscreen same-build inspection views; these do not replace a native playtest.
enum BungalowQA {
  enum Failure: Error { case gpu, blank, fixture(BungalowActivities.Fixture) }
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
    .init(fixture:.bed,name:"bed",approach:[45.0,4.65],
          view:.init(eye:[45.25,1.76,5.27],target:[43.05,0.66,4.28])),
    .init(fixture:.wardrobe,name:"wardrobe-panel",approach:[46.3,6.25],
          view:.init(eye:[46.30,1.65,4.42],target:[46.30,1.21,7.20])),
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
      ("front",[50,-14],.pi), ("living",[46,-4.4],-.pi/2),
      ("kitchen",[53,-4.4],.pi/2), ("bedroom",[46,3],-.pi/2),
      ("wardrobe",[46.3,6.1],.pi), ("bathroom",[54,3],.pi/2),
      ("backyard",[50,10],.pi/2), ("veranda-rain",[50,-9.1],.pi),
      ("house-rain",[50,-5],.pi),
      ("wardrobe-far",[50,0],-2.664), ("wardrobe-near",[49.9,0.2],-2.656),
    ]
    func frame(_ session: QuarterSession, _ name: String, view: QuarterViewpoint? = nil) throws {
      guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
      try renderer.encode(session,into:target,command:command,observation:view)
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
      guard samples.count > 64 else { throw Failure.blank }
      try export.write(pixels,width:width,height:height,name:name+".png")
    }
    for (name, position, yaw) in shots {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = position
      session.scene.player.heading = yaw
      session.yaw = yaw
      session.facing = yaw
      if name.hasSuffix("-rain") { session.weather.advance(50) }
      session.advance(StreetSimulation.fixedStep)
      try frame(session,name)
    }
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
      try frame(session,shot.name+"-after",view:shot.view)
    }
    let budget = renderer.regionalBudget
    print("Bungalow: rendered \(shots.count+2*fixtureViews.count) scripted offscreen views at \(width)×\(height) on \(renderer.device.name), including fixture actions; regional sectors resident: \(budget.sectors).")
  }
}
