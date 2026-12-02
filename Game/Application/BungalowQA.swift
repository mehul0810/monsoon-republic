import AegisCore
import Metal
import MonsoonWorld
import simd

/// Offscreen same-build inspection views; these do not replace a native playtest.
enum BungalowQA {
  enum Failure: Error { case gpu, blank }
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
    for (name, position, yaw) in shots {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = position
      session.scene.player.heading = yaw
      session.yaw = yaw
      session.facing = yaw
      if name.hasSuffix("-rain") { session.weather.advance(50) }
      session.advance(StreetSimulation.fixedStep)
      guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
      try renderer.encode(session,into:target,command:command)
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
    let budget = renderer.regionalBudget
    print("Bungalow: rendered eleven scripted offscreen views at \(width)×\(height) on \(renderer.device.name), including rain; regional sectors resident: \(budget.sectors). Interactive visibility remains unverified.")
  }
}
