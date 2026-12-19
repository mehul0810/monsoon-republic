import AegisCore
import AegisMetal
import AegisPlatform
import Foundation
import Metal

/// Called only on the serial survey or after the previous window submission completes.
final class RegionalResolution {
  static let engineRevision = "886122ea78449ddb47c6f5d8c1b344eff8e0a054"
  static let enabled = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] == "1"
  private var feedback = AdaptiveResolution(budgetMilliseconds: 1000.0 / 30)!
  private var previous: (any MTLCommandBuffer)?
  private var pass: HDRSpatialUpscalePass?
  private let supported: Bool
  private var extent = SIMD2<Int>.zero
  private var detail = AdaptiveDetail()
  var tier: AdaptiveDetail.Tier { detail.tier }
  private var rejected = false

  init(device: any MTLDevice) {
    // No portable qualification receipt is bundled. Only the opt-in serial
    // spatial experiment can respond to overload on the baseline queue.
    let environment = NativeHardwareReport.graphicsEnvironment(
      device:device,engineRevision:Self.engineRevision,workloadID:"regional-play")
    let selection = GraphicsRoute.select(environment:environment,available:[.spatial])
    supported = GraphicsRoute.spatial.supported(in:environment)
    let family = environment.deviceSupport["metal4.family"] == .supported
    let temporal = GraphicsRoute.temporal.supported(in:environment)
    print("Regional startup · \(selection.route.rawValue) · Metal 4 family \(family), queue untested")
    print("Regional MetalFX · spatial \(supported) · temporal \(temporal), motion inputs unavailable")
  }

  func submitted(_ command: any MTLCommandBuffer) { previous = command }

  func abandon(underPressure: Bool = false) {
    pass = nil
    previous = nil
    feedback.rejectScaler()
    rejected = true
    detail = AdaptiveDetail()
    if underPressure {
      detail.observe(gpuMS:nil,budgetMS:feedback.budgetMilliseconds,atResolutionFloor:true,
                     underPressure:true,allowRecovery:false)
    }
    print("Regional adaptive rendering · scaler rejected, native until resize")
  }

  func select(_ texture: any MTLTexture) -> HDRSpatialUpscalePass? {
    let w = texture.width, h = texture.height
    let device = texture.device
    var ms: Double?
    if let previous {
      if previous.status == .completed {
        ms = (previous.gpuEndTime - previous.gpuStartTime) * 1000
      } else if pass != nil {
        abandon()
      }
    }
    previous = nil
    if extent != SIMD2(w,h) {
      extent = SIMD2(w,h)
      ms = nil
      rejected = false
      detail = AdaptiveDetail()
      pass = nil
    }
    let info = ProcessInfo.processInfo
    let increase = !info.isLowPowerModeEnabled && info.thermalState == .nominal
    let limit = device.recommendedMaxWorkingSetSize
    let used = UInt64(device.currentAllocatedSize)
    let tight = limit > 0 && used >= limit - limit / 10
    let severe = info.thermalState == .serious || info.thermalState == .critical
    let scalable = supported && !rejected && w.isMultiple(of:2) && h.isMultiple(of:2)
      && w <= 4096 && h <= 4096 && w * h <= 8_388_608
    if !rejected || severe || tight || tier != .full {
      detail.observe(gpuMS:ms,budgetMS:feedback.budgetMilliseconds,
                     atResolutionFloor:!scalable || pass?.inputWidth == w / 2,
                     underPressure:severe || tight,allowRecovery:increase)
    }
    guard let input = feedback.input(width:w, height:h, spatialAvailable:supported,
                                    previousGPUTimeMS:ms, allowIncrease:increase && tier == .full) else {
      if pass != nil { print("Regional adaptive rendering · native \(w)x\(h)") }
      pass = nil
      return nil
    }
    if let pass, pass.inputWidth == input.x, pass.inputHeight == input.y { return pass }
    pass = nil
    // Leave room for HDR output, smaller scene targets and transient work.
    // This is a headroom check, not an upper bound on driver allocations.
    guard used < limit, limit - used >= UInt64(w * h * 32) else {
      abandon(underPressure:true)
      return nil
    }
    do {
      pass = try HDRSpatialUpscalePass(device:device, inputWidth:input.x, inputHeight:input.y,
                                      outputWidth:w, outputHeight:h, maximumOutputBytes:64 << 20)
      print("Regional adaptive rendering · MetalFX spatial \(input.x)x\(input.y) to \(w)x\(h)")
    } catch {
      print("Regional scaler creation failed · \(error)")
      abandon(underPressure:severe || tight)
    }
    return pass
  }
}
