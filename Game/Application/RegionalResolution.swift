import AegisCore
import AegisMetal
import AegisPlatform
import Foundation
import Metal

/// Thin game-owned binding for the engine's opt-in serial rendering policy.
/// The renderer remains responsible for its targets and maps detail tiers to
/// game-authored work; the native AEGIS session owns MetalFX and feedback.
final class RegionalResolution {
  static let engineRevision = "765f1f82667574569521a9291ff3dc3f4a130ad6"
  static let enabled = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] == "1"
  /// The tested native-first policy is standard for normal regional play;
  /// diagnostic replays remain explicitly opt-in for comparable measurements.
  static let enabledForPlay = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] != "0"
  private let device:any MTLDevice
  private var session: NativeAdaptiveRenderSession?
  private var targetFPS=0
  private var bloomBudget=RegionalBloomBudget()
  var allowsBloom:Bool { bloomBudget.enabled }
  var tier: AdaptiveDetail.Tier { session?.tier ?? .full }
  var lastDecision: AdaptiveRenderingPolicy.Decision? { session?.decision }

  init(device: any MTLDevice) {
    self.device=device
  }

  static func preferredFPS(width:Int,height:Int)->Int {
    guard width>0,height>0,height<=8192,width<=8192 else {return 30}
    // At HD output aim for 60; larger drawables retain the conservative
    // 30-FPS floor. AEGIS decides native versus reconstruction from measured
    // timing and capabilities, not a model-name allowlist.
    return width*height<=1920*1080 ? 60 : 30
  }

  @discardableResult
  func submitted(_ command: any MTLCommandBuffer) -> Bool {
    session?.submitted(command) == true
  }
  func abandon(underPressure: Bool = false) { session?.abandon(underPressure: underPressure) }

  func select(_ texture: any MTLTexture) -> HDRSpatialUpscalePass? {
    let preferred=Self.preferredFPS(width:texture.width,height:texture.height)
    if targetFPS != preferred {
      targetFPS=preferred
      bloomBudget=RegionalBloomBudget()
      session=NativeAdaptiveRenderSession(device:device,engineRevision:Self.engineRevision,
        workloadID:"regional-play",targetFPS:preferred,allowSpatialTrial:true)
      print("Regional adaptive rendering · AEGIS serial policy · \(preferred) FPS target")
    }
    let before = session?.decision
    guard let selected = session?.select(output: texture) else {
      bloomBudget.update(gpuMS:nil,targetFPS:targetFPS,detail:.constrained,nominal:false)
      return nil
    }
    let decision = selected.decision
    let stableGeneration = before?.generation == decision.generation
    if !stableGeneration { bloomBudget=RegionalBloomBudget() }
    let info=ProcessInfo.processInfo
    bloomBudget.update(gpuMS:stableGeneration ? session?.lastGPUTimeMS : nil,targetFPS:targetFPS,
      detail:decision.detail,nominal:info.thermalState == .nominal && !info.isLowPowerModeEnabled,
      spatial:decision.route == .spatial)
    if before?.generation != decision.generation {
      print("Regional adaptive rendering · \(decision.route.rawValue) · \(decision.internalSize.x)x\(decision.internalSize.y) to \(decision.output.x)x\(decision.output.y) · detail \(decision.detail)")
    }
    return selected.scaler
  }
}
