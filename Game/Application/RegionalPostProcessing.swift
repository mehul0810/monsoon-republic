import AegisCore
import AegisMetal
import Foundation
import Metal

/// Game-owned policy for the engine's optional scene-linear highlight bloom.
/// Keep full-quality cinematic rendering bounded by drawable size, adaptive
/// quality, and the current device allocation. Never allocate per frame.
final class RegionalPostProcessing {
  private struct Targets {
    let a: any MTLTexture
    let b: any MTLTexture
    let output: any MTLTexture
  }
  static let maximumPixels = 3840 * 2160
  static let settings = HDRBloomPass.Settings(threshold:1.38, knee:0.42,
                                               intensity:0.38, compositeStrength:0.26)!
  private let device: any MTLDevice
  private let pass: HDRBloomPass
  private var targets: Targets?
  private(set) var applied = false

  init(device: any MTLDevice) throws {
    self.device = device
    self.pass = try HDRBloomPass(device:device)
  }

  static func eligible(width:Int,height:Int,detail:AdaptiveDetail.Tier) -> Bool {
    guard (1...3840).contains(width), (1...3840).contains(height),
          width <= maximumPixels / height else { return false }
    return detail == .full
  }

  private func makeTargets(width:Int,height:Int) -> Targets? {
    if let targets,targets.output.width == width,targets.output.height == height { return targets }
    let hw = max(1,width/2), hh = max(1,height/2)
    let bytes = UInt64((width*height + hw*hh*2)*8)
    let budget = UInt64(device.recommendedMaxWorkingSetSize)
    let allocated = UInt64(device.currentAllocatedSize)
    // Allow the driver's working-set guidance to override art quality.
    guard allocated <= budget, bytes+64*1024*1024 <= budget-allocated else { return nil }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:ToneMapPass.sceneFormat,
      width:hw,height:hh,mipmapped:false)
    descriptor.storageMode = .private
    descriptor.usage = [.shaderRead,.shaderWrite]
    guard let a=device.makeTexture(descriptor:descriptor),let b=device.makeTexture(descriptor:descriptor) else { return nil }
    descriptor.width=width;descriptor.height=height
    guard let output=device.makeTexture(descriptor:descriptor) else {return nil}
    let result=Targets(a:a,b:b,output:output)
    targets=result
    return result
  }

  /// Serial final-command queue ordering protects reuse; old resources remain
  /// retained by submitted commands if resolution changes. Bloom is optional:
  /// its rejection can never discard an otherwise valid rendered frame.
  func apply(_ source:any MTLTexture,detail:AdaptiveDetail.Tier,
             command:any MTLCommandBuffer) -> any MTLTexture {
    applied=false
    guard source.device === device,command.device === device,
          source.pixelFormat == ToneMapPass.sceneFormat,
          source.usage.contains(.shaderRead),source.sampleCount == 1,
          Self.eligible(width:source.width,height:source.height,detail:detail),
          let target=makeTargets(width:source.width,height:source.height),
          pass.encode(sceneHDR:source,scratchHalfA:target.a,scratchHalfB:target.b,
                      outputHDR:target.output,settings:Self.settings,command:command)
    else {return source}
    applied=true
    return target.output
  }
}

/// Author-controlled room/daylight luminance anchors, integrated by AEGIS's
/// rate-limited exposure state. This is deterministic scene-based adaptation,
/// not a measured framebuffer luminance claim.
struct RegionalExposure {
  private var adaptation = ExposureAdaptation(initialStops:-0.12,
     brightenStopsPerSecond:0.85,darkenStopsPerSecond:2.4)!
  var stops:Float { adaptation.stops }

  mutating func update(enclosed:Bool,cloud:Float,dusk:Float,dt:Float) {
    guard cloud.isFinite,dusk.isFinite else {return}
    let daylightCompensation = 0.16*min(1,max(0,cloud)) + 0.22*min(1,max(0,dusk))
    let target = Float(-0.12) + (enclosed ? 0.83 : 0) + daylightCompensation
    // ExposureAdaptation takes scene-linear reference luminance.
    let estimatedLuminance = 0.18*exp2f(-target)
    adaptation.update(luminance:estimatedLuminance,elapsedSeconds:dt)
  }
}

/// Bloom is the first optional effect to leave the frame when timing is tight.
/// Require a sustained headroom streak; one over-budget sample immediately
/// removes it and starts a cooldown so it cannot fight AEGIS's scaler policy.
struct RegionalBloomBudget {
  private var goodFrames=0
  private var cooldown=0
  private(set) var enabled=false

  mutating func update(gpuMS:Double?,targetFPS:Int,detail:AdaptiveDetail.Tier,
                       nominal:Bool,spatial:Bool = false) {
    guard detail == .full,nominal,let ms=gpuMS,ms.isFinite,ms>0,targetFPS>0 else {
      enabled=false;goodFrames=0
      return
    }
    let budget=1000/Double(targetFPS)
    // A reconstructed HD scene can take 2.4x its steady GPU time on the
    // first bloom frame. Reserve that transient plus completion headroom
    // before starting. Keep the existing release threshold once active.
    let admission = spatial && targetFPS == 60 ? 0.35 : 0.65
    if ms>budget*0.88 {
      enabled=false;goodFrames=0;cooldown=90
    } else if cooldown>0 {
      cooldown-=1;goodFrames=0;enabled=false
    } else if ms<=budget*admission {
      goodFrames=min(24,goodFrames+1)
      if goodFrames==24 {enabled=true}
    } else {goodFrames=0}
  }
}
