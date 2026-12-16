import AegisMetal
import Foundation
import Metal
import simd

/// Single-flight reconstruction. The driving experiment tracks the hatchback only.
final class RegionalReconstruction {
  let width: Int
  let height: Int
  let inputUsage: MTLTextureUsage
  let temporal: HDRTemporalUpscalePass?
  let metal4: (((any MTLTexture), Metal4Frame?) throws -> any MTLTexture)?
  var reset = true
  var vehicleMotion = false
  var previousVehicle = [simd_float4x4]()
  private var previousEye: V3?
  private var previousDirection: V3?
  private var frame = 0

  func prepareDrive(eye: V3, target: V3) {
    let direction = simd_normalize(target-eye)
    reset = previousEye.map { simd_distance($0,eye) > 3 } ?? true
    if let previousDirection, simd_dot(direction,previousDirection) < 0.85 { reset = true }
    if reset { frame = 0 }
    jitter = [SIMD2<Float>(0,0),[-0.25,0.25],[0.25,-0.25],[0.125,0.375]][frame]
    frame = (frame+1) % 4
    previousEye = eye
    previousDirection = direction
  }
  var jitter = SIMD2<Float>.zero

  init(device: any MTLDevice, width: Int, height: Int, useTemporal: Bool) throws {
    guard (2...4096).contains(width), (2...4096).contains(height),
          width.isMultiple(of:2), height.isMultiple(of:2), width * height <= 8_388_608
    else { throw QuarterDrawError.allocation }
    self.width = width
    self.height = height
    if useTemporal {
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
      metal4 = { try pass.resolve(source:$0,frame:$1) }
    } else { throw QuarterDrawError.allocation }
  }
}
