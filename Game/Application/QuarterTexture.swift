import AegisCore
import Foundation
import Metal

func quarterTexture<Bytes: ContiguousBytes>(_ w: Int, _ h: Int, _ bytes: Bytes, _ srgb: Bool,
  device: any MTLDevice, queue: any MTLCommandQueue) throws -> any MTLTexture {
  guard (1...SceneMesh.BaseColor.maximumDimension).contains(w),
        (1...SceneMesh.BaseColor.maximumDimension).contains(h),
        bytes.withUnsafeBytes({ $0.count }) == w * h * 4 else { throw QuarterDrawError.resource }
  let d = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: max(w, h) > 1)
  d.usage = .shaderRead
  d.storageMode = .shared
  guard let tex = device.makeTexture(descriptor: d) else { throw QuarterDrawError.allocation }
  bytes.withUnsafeBytes {
    tex.replace(
      region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!,
      bytesPerRow: w * 4)
  }
  if tex.mipmapLevelCount > 1 {
    guard let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() else {
      throw QuarterDrawError.command
    }
    blit.generateMipmaps(for: tex)
    blit.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    guard cmd.status == .completed else { throw QuarterDrawError.command }
  }
  return tex
}
