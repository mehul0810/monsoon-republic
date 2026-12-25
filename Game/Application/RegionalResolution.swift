import AegisCore
import AegisMetal
import AegisPlatform
import Foundation
import Metal

/// Thin game-owned binding for the engine's opt-in serial rendering policy.
/// The renderer remains responsible for its targets and maps detail tiers to
/// game-authored work; the native AEGIS session owns MetalFX and feedback.
final class RegionalResolution {
  static let engineRevision = "4cacd45a5dad09611c8b0e1c5057066ae3868bce"
  static let enabled = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] == "1"
  /// The tested native-first policy is standard for normal regional play;
  /// diagnostic replays remain explicitly opt-in for comparable measurements.
  static let enabledForPlay = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] != "0"
  private let session: NativeAdaptiveRenderSession?
  var tier: AdaptiveDetail.Tier { session?.tier ?? .full }
  var lastDecision: AdaptiveRenderingPolicy.Decision? { session?.decision }

  init(device: any MTLDevice) {
    // A spatial trial is explicitly enabled for this consumer's adaptive mode.
    // Hardware-specific presented-frame qualification is still pending.
    session = NativeAdaptiveRenderSession(device: device, engineRevision: Self.engineRevision,
      workloadID: "regional-play", targetFPS: 30, allowSpatialTrial: true)
    print("Regional adaptive rendering · AEGIS serial policy · 30 FPS target")
  }

  func submitted(_ command: any MTLCommandBuffer) { _ = session?.submitted(command) }
  func abandon(underPressure: Bool = false) { session?.abandon(underPressure: underPressure) }

  func select(_ texture: any MTLTexture) -> HDRSpatialUpscalePass? {
    let before = session?.decision
    guard let selected = session?.select(output: texture) else { return nil }
    let decision = selected.decision
    if before?.generation != decision.generation {
      print("Regional adaptive rendering · \(decision.route.rawValue) · \(decision.internalSize.x)x\(decision.internalSize.y) to \(decision.output.x)x\(decision.output.y) · detail \(decision.detail)")
    }
    return selected.scaler
  }
}
