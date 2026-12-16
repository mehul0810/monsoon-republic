import AegisMetal
import Foundation
import Metal
import simd

/// Single-flight experiments. Temporal is limited to the frozen survey,
/// where the camera is the only moving object.
final class RegionalReconstruction {
  let width: Int
  let height: Int
  let inputUsage: MTLTextureUsage
  let temporal: HDRTemporalUpscalePass?
  let metal4: (((any MTLTexture)) throws -> any MTLTexture)?
  var reset = true
  var jitter = SIMD2<Float>.zero

  init(device: any MTLDevice, width: Int, height: Int, cameraOnly: Bool) throws {
    guard (2...4096).contains(width), (2...4096).contains(height),
          width.isMultiple(of:2), height.isMultiple(of:2), width * height <= 8_388_608
    else { throw QuarterDrawError.allocation }
    self.width = width
    self.height = height
    if cameraOnly {
      let pass = try HDRTemporalUpscalePass(device:device,inputWidth:width/2,inputHeight:height/2,
        outputWidth:width,outputHeight:height,maximumTextureBytes:96 << 20)
      temporal = pass
      inputUsage = pass.requiredInputUsage
      metal4 = nil
    } else if #available(macOS 26.0, *) {
      let pass = try SerialMetal4SpatialPass(device:device,inputWidth:width/2,inputHeight:height/2,
        outputWidth:width,outputHeight:height,maximumOutputBytes:64 << 20)
      temporal = nil
      inputUsage = pass.requiredInputUsage
      metal4 = { try pass.resolve(source:$0) }
    } else { throw QuarterDrawError.allocation }
  }
}
