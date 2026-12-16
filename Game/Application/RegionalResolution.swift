import AegisCore
import AegisMetal
import Foundation
import Metal
import MetalFX

/// Called only on the serial survey or after the previous window submission completes.
final class RegionalResolution {
  static let enabled = ProcessInfo.processInfo.environment["MR_ADAPTIVE_RENDERING"] == "1"
  private var feedback = AdaptiveResolution(budgetMilliseconds: 1000.0 / 30)!
  private var previous: (any MTLCommandBuffer)?
  private var pass: HDRSpatialUpscalePass?
  private let supported: Bool

  init(device: any MTLDevice) {
    supported = MTLFXSpatialScalerDescriptor.supportsDevice(device)
    print("Regional adaptive rendering · spatial support \(supported) · starting native")
  }

  func submitted(_ command: any MTLCommandBuffer) { previous = command }

  func abandon() {
    pass = nil
    previous = nil
    feedback.rejectScaler()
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
    let info = ProcessInfo.processInfo
    let increase = !info.isLowPowerModeEnabled && info.thermalState == .nominal
    guard let input = feedback.input(width:w, height:h, spatialAvailable:supported,
                                    previousGPUTimeMS:ms, allowIncrease:increase) else {
      if pass != nil { print("Regional adaptive rendering · native \(w)x\(h)") }
      pass = nil
      return nil
    }
    if let pass, pass.inputWidth == input.x, pass.inputHeight == input.y { return pass }
    pass = nil
    // Leave room for HDR output, smaller scene targets and transient work.
    // This is a headroom check, not an upper bound on driver allocations.
    let limit = device.recommendedMaxWorkingSetSize
    let used = UInt64(device.currentAllocatedSize)
    guard used < limit, limit - used >= UInt64(w * h * 32) else {
      abandon()
      return nil
    }
    do {
      pass = try HDRSpatialUpscalePass(device:device, inputWidth:input.x, inputHeight:input.y,
                                      outputWidth:w, outputHeight:h, maximumOutputBytes:64 << 20)
      print("Regional adaptive rendering · MetalFX spatial \(input.x)x\(input.y) to \(w)x\(h)")
    } catch {
      print("Regional scaler creation failed · \(error)")
      abandon()
    }
    return pass
  }
}
