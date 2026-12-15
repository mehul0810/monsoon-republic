import AegisAssets
import AegisCore
import Foundation
import Metal

func quarterTexture<Bytes: ContiguousBytes>(_ w: Int, _ h: Int, _ bytes: Bytes, _ srgb: Bool,
  device: any MTLDevice, queue: any MTLCommandQueue,
  external: MipmappedRGBA8Source? = nil) throws -> any MTLTexture {
  let limit = external?.edge ?? SceneMesh.BaseColor.maximumDimension
  guard (1...limit).contains(w), (1...limit).contains(h),
        external == nil || (w == limit && h == limit),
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

/// Two linear textures carry six incident-light coefficients at each probe.
struct TeaDaylightTextures {
  let xy, z: any MTLTexture
  let minimum, maximum: SIMD4<Float>

  init(field: VarshaTeaDaylight?, device: any MTLDevice) throws {
    let size = field?.dimensions ?? SIMD3<Int>(repeating: 1)
    guard (1...32).contains(size.x), (1...32).contains(size.y), (1...32).contains(size.z) else {
      throw QuarterDrawError.resource
    }
    let descriptor = MTLTextureDescriptor()
    descriptor.textureType = .type3D
    descriptor.pixelFormat = .rgba8Unorm
    descriptor.width = size.x
    descriptor.height = size.y
    descriptor.depth = size.z
    descriptor.storageMode = .shared
    descriptor.usage = .shaderRead
    func upload(_ bytes: [UInt8]) throws -> any MTLTexture {
      guard bytes.count == size.x * size.y * size.z * 4 else { throw QuarterDrawError.resource }
      guard let texture = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
      bytes.withUnsafeBytes {
        texture.replace(region: MTLRegionMake3D(0, 0, 0, size.x, size.y, size.z), mipmapLevel: 0, slice: 0,
                        withBytes: $0.baseAddress!, bytesPerRow: size.x * 4, bytesPerImage: size.x * size.y * 4)
      }
      return texture
    }
    if let field {
      xy = try upload(field.xy)
      z = try upload(field.z)
      minimum = SIMD4(field.minimum, StreetInterior.wallThickness)
      maximum = SIMD4(field.maximum, 1)
    } else {
      let blank = try upload([0, 0, 0, 0])
      xy = blank
      z = blank
      minimum = .zero
      maximum = .zero
    }
  }
}
