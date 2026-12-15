import Foundation
import Metal
import simd

/// Two raw samples only. A different camera, missed completion or time jump
/// starts from a centered sample. No history is assumed for moving cameras.
final class TeaHistory {
  static let requested = TeaStudy.enabled &&
    ProcessInfo.processInfo.environment["MR_TEA_TEMPORAL"] == "1"
  private let pipeline: any MTLComputePipelineState
  private var prior: (any MTLTexture)?
  private var filtered: (any MTLTexture)?
  private var last: (any MTLCommandBuffer)?
  private var camera = matrix_identity_float4x4
  private var stamp: Float = 0
  private var phase: Float = 0
  private(set) var paired = false

  init?(_ library: any MTLLibrary) {
    guard let kernel = library.makeFunction(name: "teaStationaryResolve"),
          let state = try? library.device.makeComputePipelineState(function:kernel) else { return nil }
    pipeline = state
  }

  func reset() {
    last = nil
    paired = false
    phase = 0
  }

  func prepare(camera vp: simd_float4x4, time: Float, width: Int, height: Int,
               command: any MTLCommandBuffer) -> simd_float4x4 {
    guard (1...1920).contains(width), (1...1080).contains(height), time.isFinite else {
      reset()
      return vp
    }
    if prior?.width != width || prior?.height != height {
      reset()
      prior = nil
      filtered = nil
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat:.rgba16Float,width:width,height:height,mipmapped:false)
      descriptor.usage = [.shaderRead,.shaderWrite]
      descriptor.storageMode = .private
      guard let raw = pipeline.device.makeTexture(descriptor:descriptor),
            let out = pipeline.device.makeTexture(descriptor:descriptor) else { return vp }
      prior = raw
      filtered = out
    }
    paired = last?.status == .completed && last?.commandQueue === command.commandQueue
      && camera == vp && time >= stamp && time-stamp <= 0.1
    phase = paired ? (phase > 0 ? -1 : 1) : 0
    last = nil
    camera = vp
    stamp = time
    var jitter = matrix_identity_float4x4
    jitter.columns.3.x = phase * 0.5 / Float(width)
    jitter.columns.3.y = phase * 0.5 / Float(height)
    return paired ? jitter * vp : vp
  }

  func resolve(_ source: any MTLTexture, command: any MTLCommandBuffer) -> any MTLTexture {
    guard let prior, let filtered, source.width == prior.width, source.height == prior.height,
          source.pixelFormat == .rgba16Float else { reset(); return source }
    if paired {
      guard let compute = command.makeComputeCommandEncoder() else { reset(); return source }
      compute.setComputePipelineState(pipeline)
      compute.setTexture(source,index:0)
      compute.setTexture(prior,index:1)
      compute.setTexture(filtered,index:2)
      compute.dispatchThreads(MTLSize(width:source.width,height:source.height,depth:1),
                              threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
      compute.endEncoding()
    }
    guard let copy = command.makeBlitCommandEncoder() else { reset(); return source }
    copy.copy(from:source,to:prior)
    copy.endEncoding()
    last = command
    return paired ? filtered : source
  }
}
